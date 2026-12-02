import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

import '../api/generated/cesta_api.dart';
import '../api/network.dart';
import '../auth/auth_gateway.dart';
import '../db/app_database.dart';
import '../sync/outbox.dart';

enum SessionStatus {
  /// Waiting for the identity provider to report the stored session.
  starting,
  signedOut,
  signedIn,
}

/// Result of [SessionController.setDisplayName].
enum DisplayNameOutcome { saved, invalid, rateLimited, offline, failed }

/// Why the signed-in User couldn't be loaded when nothing was cached.
enum UserLoadFailure {
  offline,
  rateLimited,

  /// The server rejected the session even after a fresh token: only signing
  /// in again can help.
  rejected,
  failed,
}

/// Why deleting the signed-in User's account didn't go through.
/// [SessionController.deleteAccount] returns null when it did.
enum DeleteAccountFailure { offline, rateLimited, unauthenticated, failed }

/// The identity provider's session and the signed-in User, which the router
/// follows.
///
/// The User (display name and so on) comes from the API and is cached on the
/// device, so a signed-in User reopening the app offline still sees it.
class SessionController extends ChangeNotifier {
  SessionController({required this._auth, required this._api, required this._db});

  final AuthGateway _auth;
  final ApiClient _api;
  final AppDatabase _db;
  StreamSubscription<AuthSession?>? _sessions;
  final _routing = _RoutingNotifier();

  /// Fires only when session state relevant to routing changes (status, signed-in
  /// User identity, or display-name confirmation), so display-name edits on the
  /// signed-in User don't reset imperative navigation stacks.
  Listenable get routing => _routing;

  SessionStatus get status => _status;
  SessionStatus _status = SessionStatus.starting;

  /// The signed-in User, from the server or the device cache; null until known.
  User? get user => _user;
  User? _user;

  /// The signed-in User as who makes a change; null until known.
  Actor? get me => switch (_user) {
    final user? => (id: user.id, displayName: user.displayName),
    null => null,
  };

  /// Runs [change] as the signed-in User ([me]); does nothing while no User
  /// is known.
  void asMe(void Function(Actor me) change) {
    if (me case final me?) change(me);
  }

  /// True while the first load of the User for a session with nothing cached is in flight.
  bool get loadingUser => _loadingUser;
  bool _loadingUser = false;

  /// Why that first load failed; null while it hasn't, or once a User is known.
  /// Without a User the app can't go on, so it offers [retryUserLoad] and sign-out.
  UserLoadFailure? get userLoadFailure => _userLoadFailure;
  UserLoadFailure? _userLoadFailure;

  AuthSession? _session;

  /// Starts following the identity provider's session.
  void start() {
    _sessions ??= _auth.sessionChanges().listen((s) => unawaited(_onSession(s)));
  }

  Future<void> _onSession(AuthSession? session) async {
    if (session?.uid == _session?.uid && _status != SessionStatus.starting) return;
    _session = session;
    _userLoadFailure = null;
    if (session == null) {
      _user = null;
      _loadingUser = false;
      _status = SessionStatus.signedOut;
      notifyListeners();
      await _db.clearSignedInUser();
      await _db.clearKnownLists();
      await _db.clearSyncedData();
      return;
    }

    final cached = await _db.readSignedInUser();
    if (_session?.uid != session.uid) return; // the session changed meanwhile
    if (cached != null && cached.authUid == session.uid) {
      _user = cached.user;
    } else {
      _user = null;
      if (cached != null) {
        await _db.clearSignedInUser();
        await _db.clearKnownLists(); // another User's Lists
        await _db.clearSyncedData(); // and their Items and unsynced changes
      }
    }
    _loadingUser = _user == null;
    _status = SessionStatus.signedIn;
    notifyListeners();
    await refreshUser();
  }

  /// Reloads the User from the server. If that fails the cached User stays;
  /// with none cached, [userLoadFailure] says why.
  Future<void> refreshUser() async {
    final session = _session;
    if (session == null) return;
    UserLoadFailure? failure;
    try {
      switch (await _api.getMe()) {
        case GetMe200(:final value):
          await _keep(session, value);
        case GetMe429():
          failure = UserLoadFailure.rateLimited;
        case GetMe401():
          failure = UserLoadFailure.rejected;
      }
    } on DioException catch (e) {
      failure = isOffline(e) ? UserLoadFailure.offline : UserLoadFailure.failed;
    } catch (_) {
      // E.g. the device database failed: still leave the splash with a way out.
      failure = UserLoadFailure.failed;
    }
    if (_session?.uid != session.uid) return;
    final unavailable = _user == null ? failure : null;
    if (_loadingUser || unavailable != _userLoadFailure) {
      _loadingUser = false;
      _userLoadFailure = unavailable;
      notifyListeners();
    }
  }

  /// Tries loading the User again after [userLoadFailure].
  Future<void> retryUserLoad() async {
    if (_session == null) return;
    _loadingUser = true;
    _userLoadFailure = null;
    notifyListeners();
    await refreshUser();
  }

  /// Sets and confirms the display name. [name] should already be validated.
  Future<DisplayNameOutcome> setDisplayName(String name) async {
    final session = _session;
    if (session == null) return DisplayNameOutcome.failed;
    try {
      return switch (await _api.updateMe(body: UserUpdate(displayName: name))) {
        UpdateMe200(:final value) => await _keep(session, value).then((_) => DisplayNameOutcome.saved),
        UpdateMe400() => DisplayNameOutcome.invalid,
        UpdateMe429() => DisplayNameOutcome.rateLimited,
        UpdateMe401() => DisplayNameOutcome.failed,
      };
    } on DioException catch (e) {
      return isOffline(e) ? DisplayNameOutcome.offline : DisplayNameOutcome.failed;
    }
  }

  /// Runs while the User is still signed in, just before [signOut] ends the
  /// session (e.g. to push changes not yet synced).
  Future<void> Function()? beforeSignOut;

  /// Runs while the User is still signed in, just before [deleteAccount] asks
  /// the server to delete the User (e.g. to stop syncing without flushing the
  /// outbox).
  Future<void> Function()? beforeDeleteAccount;

  /// Runs when [deleteAccount] fails while the User is still signed in, so
  /// anything paused by [beforeDeleteAccount] (such as syncing) can resume.
  void Function()? onDeleteAccountFailed;

  /// Runs after [deleteAccount] succeeds and wipes local data, before signing
  /// out (e.g. to clear in-memory state such as a kept deep link).
  void Function()? onAccountDeleted;

  Future<void> signOut() async {
    try {
      await beforeSignOut?.call();
    } catch (_) {
      // Best effort: signing out goes on.
    }
    await _auth.signOut();
  }

  /// Permanently deletes the signed-in User on the server, wipes all local
  /// user data, and signs out. Returns null on success, or why it failed with
  /// the session and local data kept intact.
  Future<DeleteAccountFailure?> deleteAccount() async {
    final session = _session;
    if (session == null) return DeleteAccountFailure.unauthenticated;
    try {
      await beforeDeleteAccount?.call();
    } catch (_) {
      // Best effort: proceed to request deletion.
    }
    DeleteAccountFailure? failure;
    try {
      switch (await _api.deleteMe()) {
        case DeleteMe204():
          failure = null;
        case DeleteMe401():
          failure = DeleteAccountFailure.unauthenticated;
        case DeleteMe429():
          failure = DeleteAccountFailure.rateLimited;
        case DeleteMe500():
          failure = DeleteAccountFailure.failed;
      }
    } on DioException catch (e) {
      failure = isOffline(e) ? DeleteAccountFailure.offline : DeleteAccountFailure.failed;
    } catch (_) {
      failure = DeleteAccountFailure.failed;
    }
    if (failure != null) {
      if (_session?.uid == session.uid) onDeleteAccountFailed?.call();
      return failure;
    }
    await _db.clearAllUserData();
    onAccountDeleted?.call();
    try {
      await _auth.signOut();
    } catch (_) {
      // The server already deleted the User; finish signing out locally even
      // if the identity provider throws.
    }
    if (_status != SessionStatus.signedOut || _session != null || _user != null) {
      _session = null;
      _user = null;
      _loadingUser = false;
      _userLoadFailure = null;
      _status = SessionStatus.signedOut;
      notifyListeners();
    }
    return null;
  }

  Future<void> _keep(AuthSession session, User user) async {
    if (_session?.uid != session.uid) return;
    await _db.saveSignedInUser(CachedUser(authUid: session.uid, user: user));
    _user = user;
    notifyListeners();
  }

  @override
  void notifyListeners() {
    _routing.update((_status, _user?.id, _user?.displayNameConfirmed));
    super.notifyListeners();
  }

  @override
  void dispose() {
    unawaited(_sessions?.cancel());
    _routing.dispose();
    super.dispose();
  }
}

class _RoutingNotifier extends ChangeNotifier {
  (SessionStatus, String?, bool?) _snapshot = (SessionStatus.starting, null, null);

  void update((SessionStatus, String?, bool?) next) {
    if (next == _snapshot) return;
    _snapshot = next;
    notifyListeners();
  }
}
