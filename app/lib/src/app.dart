import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import 'account/preferences_controller.dart';
import 'api/generated/cesta_api.dart';
import 'auth/auth_gateway.dart';
import 'db/app_database.dart';
import 'items/item_limit_sheet.dart';
import 'items/items_store.dart';
import 'lists/lists_controller.dart';
import 'members/members.dart';
import 'pending_link.dart';
import 'router.dart';
import 'routes.dart';
import 'session/session_controller.dart';
import 'sharing/sharing.dart';
import 'sync/network_status.dart';
import 'sync/outbox.dart';
import 'sync/sync_engine.dart';
import 'ui/components.dart';
import 'ui/theme.dart';

/// The Cesta app. Its dependencies are passed in so tests can supply an
/// in-memory database, a fake API client and a fake identity provider.
class CestaApp extends StatefulWidget {
  const CestaApp({
    super.key,
    required this.api,
    required this.auth,
    required this.database,
    required this.network,
    this.preferences,
    this.locale,
    this.themeMode,
    this.initialLocation,
  });

  final ApiClient api;
  final AuthGateway auth;
  final AppDatabase database;
  final NetworkStatus network;

  /// Pre-loaded device preferences, so the first frame builds with the saved
  /// Language and Theme without a flash.
  final PreferencesController? preferences;

  /// Forces a locale when non-null; otherwise [preferences] decides.
  final Locale? locale;

  /// Forces a theme mode when non-null; otherwise [preferences] decides.
  final ThemeMode? themeMode;

  /// The route to open first (tests); the session may redirect it.
  final String? initialLocation;

  @override
  State<CestaApp> createState() => _CestaAppState();
}

class _CestaAppState extends State<CestaApp> {
  late final PreferencesController _preferences;
  late final bool _ownsPreferences;
  late final SessionController _session;
  late final ListsController _lists;
  late final ChangeOutbox _outbox;
  late final ItemsStore _items;
  late final SyncEngine _sync;
  late final Members _members;
  late final PendingLink _pending;
  late final GoRouter _router;
  late final StreamSubscription<RejectedChange> _rejections;
  late final StreamSubscription<ListsChanged> _listsChanged;
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    _ownsPreferences = widget.preferences == null;
    if (widget.preferences case final provided?) {
      _preferences = provided;
    } else {
      _preferences = PreferencesController(widget.database);
      unawaited(_preferences.restore());
    }
    _session = SessionController(auth: widget.auth, api: widget.api, db: widget.database)..start();
    _lists = ListsController(api: widget.api, db: widget.database, session: _session);
    _outbox = ChangeOutbox(widget.database);
    _items = ItemsStore(widget.database, _outbox);
    _sync = SyncEngine(api: widget.api, db: widget.database, items: _items, outbox: _outbox, network: widget.network);
    _members = Members(api: widget.api, db: widget.database, outbox: _outbox, lists: _lists);
    _pending = PendingLink(widget.database);
    unawaited(_pending.restore());
    _session
      ..beforeSignOut = _beforeSignOut
      ..beforeDeleteAccount = _beforeDeleteAccount
      ..onDeleteAccountFailed = _onDeleteAccountFailed
      ..onAccountDeleted = _pending.clear
      ..addListener(_followSession);
    _rejections = _sync.rejections.listen(_tellRejected);
    _listsChanged = _sync.listsChanged.listen(_onListsChanged);
    _router = buildRouter(
      session: _session,
      lists: _lists,
      items: _items,
      sync: _sync,
      auth: widget.auth,
      api: widget.api,
      database: widget.database,
      pending: _pending,
      sharing: Sharing(api: widget.api, db: widget.database),
      members: _members,
      preferences: _preferences,
      initialLocation: widget.initialLocation,
    );
  }

  /// Syncs while a User is signed in; signing out takes away any Toast.
  void _followSession() {
    if (_session.status == SessionStatus.signedIn && _session.user != null) {
      _sync.start();
    } else {
      unawaited(_sync.stop());
      // An Undo belongs to the session that made the change.
      _messenger.currentState?.removeCurrentSnackBar();
    }
  }

  /// Takes away the Undo and pushes what's left to sync, so a removal held
  /// for Undo isn't lost with the session's data.
  Future<void> _beforeSignOut() async {
    _messenger.currentState?.removeCurrentSnackBar();
    await _sync.flush();
  }

  /// Stops syncing without flushing pending changes and takes away any Toast,
  /// so no in-flight sync or closing Undo window can push or write back to the
  /// device during account deletion.
  Future<void> _beforeDeleteAccount() async {
    await _sync.stop();
    _messenger.currentState?.removeCurrentSnackBar();
  }

  /// Resumes syncing when account deletion failed and the User is still
  /// signed in.
  void _onDeleteAccountFailed() {
    if (_session.status == SessionStatus.signedIn && _session.user != null) {
      _sync.start();
    }
  }

  /// The context of the router's navigator, once it is built.
  BuildContext? get _routerContext => _router.routerDelegate.navigatorKey.currentContext;

  /// Updates the Lists screen, leaves any open screen of a gone List, and
  /// announces removals (Figma "19 Removed from list") and Owner deletions
  /// (Figma "22 List deleted by owner").
  void _onListsChanged(ListsChanged change) {
    _lists.changed(gone: change.goneIds, toBuy: change.toBuy);
    if (change.gone.isEmpty) return;
    _leaveGoneList(change.goneIds);
    for (final g in change.gone) {
      switch (g.reason) {
        case TombstoneReason.removed || TombstoneReason.deletedByOwner:
          _toastListGone(g.reason, g.name);
        case TombstoneReason.deleted || TombstoneReason.left:
          break;
      }
    }
  }

  /// Navigates back to the Lists screen if the User is currently viewing one
  /// of [gone] or any child route under it.
  void _leaveGoneList(Set<String> gone) {
    final matches = _router.routerDelegate.currentConfiguration.matches;
    final viewingGone = matches.any(
      (m) =>
          gone.any((id) => m.matchedLocation == Routes.list(id) || m.matchedLocation.startsWith('${Routes.list(id)}/')),
    );
    if (!viewingGone) return;
    if (_routerContext case final context? when context.mounted) {
      Navigator.of(context, rootNavigator: true).popUntil((route) => route is PageRoute);
    }
    _router.go(Routes.home);
  }

  void _toastListGone(TombstoneReason reason, String? listName) {
    final messenger = _messenger.currentState;
    if (messenger == null) return;
    final l10n = AppLocalizations.of(messenger.context);
    final message = switch (reason) {
      TombstoneReason.removed => listName != null ? l10n.listRemovedFrom(listName) : l10n.listRemovedFromGeneric,
      TombstoneReason.deletedByOwner =>
        listName != null ? l10n.listDeletedByOwner(listName) : l10n.listDeletedByOwnerGeneric,
      TombstoneReason.deleted || TombstoneReason.left => null,
    };
    if (message != null) showCesToastOn(messenger, message: message);
  }

  /// Clears the Checked Items of List [listId] as the signed-in User.
  void _clearChecked(String listId) => _session.asMe((me) => unawaited(_items.clearChecked(listId: listId, by: me)));

  /// Says that a change was rolled back (Figma "13b Change not saved"
  /// 38:2815). A create refused because the List is full opens the Item limit
  /// sheet instead (Figma "14 Item limit").
  void _tellRejected(RejectedChange change) {
    if (change.reason == ApiErrorCode.limitExceeded && _routerContext != null) {
      unawaited(_showItemLimit(change));
      return;
    }
    _toastRejected(change);
  }

  /// Opens the Item limit sheet for the List [change] was refused on,
  /// offering Clear checked when it has Checked Items.
  Future<void> _showItemLimit(RejectedChange change) async {
    final items = await _items.readList(change.listId);
    if (_routerContext case final context? when context.mounted) {
      await showItemLimitSheet(
        context,
        limit: change.limit ?? _sync.itemLimit.value,
        items: items,
        onClearChecked: () => _clearChecked(change.listId),
      );
    } else {
      _toastRejected(change);
    }
  }

  void _toastRejected(RejectedChange change) {
    final messenger = _messenger.currentState;
    if (messenger == null) return;
    final l10n = AppLocalizations.of(messenger.context);
    final name = change.itemName;
    showCesToastOn(
      messenger,
      message: switch (change.reason) {
        ApiErrorCode.itemDeleted || ApiErrorCode.itemNotFound => l10n.itemRejectedRemoved(name),
        ApiErrorCode.listDeleted || ApiErrorCode.listNotFound => l10n.itemRejectedListGone(name),
        ApiErrorCode.itemNotChecked => l10n.itemRejectedNotChecked(name),
        _ => l10n.itemRejected(name),
      },
    );
  }

  @override
  void dispose() {
    unawaited(_rejections.cancel());
    unawaited(_listsChanged.cancel());
    _session.removeListener(_followSession);
    unawaited(_sync.dispose());
    _outbox.dispose();
    _members.dispose();
    _router.dispose();
    _lists.dispose();
    _session.dispose();
    if (_ownsPreferences) _preferences.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _preferences,
    builder: (context, _) => MaterialApp.router(
      routerConfig: _router,
      scaffoldMessengerKey: _messenger,
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      theme: CestaTheme.light(),
      darkTheme: CestaTheme.dark(),
      themeMode: widget.themeMode ?? _preferences.themeMode,
      locale: widget.locale ?? _preferences.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
    ),
  );
}
