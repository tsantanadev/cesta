import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:cesta/src/api/generated/cesta_api.dart';
import 'package:cesta/src/sync/network_status.dart';
import 'package:dio/dio.dart';

import 'fake_auth_gateway.dart';

/// The API contract's longest display name, as the server enforces it.
const _maxDisplayNameLength = 50;

/// Seam 2 fake: stands in for the generated [ApiClient].
///
/// It answers from in-memory state and can be switched [offline], in which
/// case every call fails the way Dio does when the network is unreachable,
/// and its [network] reports the phone's connection gone.
/// It acts on behalf of whoever is signed in to [auth], as the real client
/// does by sending that User's ID token.
class FakeApiClient implements ApiClient {
  FakeApiClient({required this.auth, this.health = const Health(status: HealthStatus.ok, database: HealthDatabase.up)});

  final FakeAuthGateway auth;

  /// When true, display name updates are rejected as invalid (400).
  bool rejectDisplayNames = false;

  /// When true, display name updates are rate limited (429).
  bool rateLimited = false;

  /// Users the fake backend knows, by identity provider uid.
  final _users = <String, User>{};

  /// Identity provider uids whose accounts were deleted; their cached tokens
  /// are rejected with 401 and can never auto-recreate a User.
  final _deletedUids = <String>{};

  /// Hard-deleted Lists (from an Owner deleting their account), by surviving
  /// Editor uid -> (listId -> change seq).
  final _deletedListTombstones = <String, Map<String, int>>{};

  /// When set (401, 429, or 500), [deleteMe] answers with this status.
  int? deleteMeStatus;

  /// When set, [deleteMe] waits for this completer before answering.
  Completer<void>? slowDeleteMe;

  /// How many times [deleteMe] has been called.
  int deleteMeCalls = 0;

  /// The signed-in identity if valid and not deleted; null otherwise.
  FakeIdentity? get _caller {
    final identity = auth.current;
    return identity == null || _deletedUids.contains(identity.uid) ? null : identity;
  }

  /// The health the fake backend reports.
  Health health;

  /// When true, every call throws a connection error and [network] reports
  /// no connection.
  bool get offline => _offline;
  set offline(bool value) {
    if (value == _offline) return;
    _offline = value;
    _connectivity.add(!value);
  }

  bool _offline = false;
  final _connectivity = StreamController<bool>.broadcast();

  /// The phone's connection as the OS reports it, which follows [offline]: so
  /// tests switch one thing to take the phone off the network.
  late final NetworkStatus network = _FakeNetworkStatus(this);

  Future<void> close() => _connectivity.close();

  /// When set, every call throws this instead of answering, e.g. a parse
  /// failure on a malformed response.
  Object? failure;

  void goOffline() => offline = true;
  void goOnline() => offline = false;

  @override
  Future<GetHealthResult> getHealth({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
  }) async {
    _failIfOffline('/health');
    if (failure case final failure?) throw failure;
    return health.status == HealthStatus.ok ? GetHealth200(health) : GetHealth503(health);
  }

  /// The backend's User for [email], if it has one.
  User? userFor(String email) => _users.values.where((u) => u.email == email).firstOrNull;

  /// Stores a User for [identity], as if they had used the app before.
  void addUser(FakeIdentity identity, {required String displayName, bool confirmed = true}) =>
      _users[identity.uid] = User(
        id: 'user-${identity.uid}',
        email: identity.email,
        displayName: displayName,
        displayNameConfirmed: confirmed,
      );

  @override
  Future<GetMeResult> getMe({Map<String, Object?> extra = const {}, CancelToken? cancelToken, Options? options}) async {
    _failIfOffline('/api/me');
    final identity = _caller;
    if (identity == null) return const GetMe401(_unauthenticated);
    if (rateLimited) return const GetMe429(ApiError(code: ApiErrorCode.rateLimited, message: 'too many requests'));
    // Like the server: create the User on first sight with a suggested name.
    if (!_users.containsKey(identity.uid)) {
      addUser(identity, displayName: identity.name ?? identity.email.split('@').first, confirmed: false);
    }
    return GetMe200(_users[identity.uid]!);
  }

  @override
  Future<DeleteMeResult> deleteMe({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
  }) async {
    deleteMeCalls++;
    if (slowDeleteMe case final gate?) await gate.future;
    _failIfOffline('/api/me');
    if (failure case final failure?) throw failure;
    final identity = _caller;
    if (identity == null || deleteMeStatus == 401) return const DeleteMe401(_unauthenticated);
    if (rateLimited || deleteMeStatus == 429) return DeleteMe429(_error(ApiErrorCode.rateLimited));
    if (deleteMeStatus == 500) return DeleteMe500(_error(ApiErrorCode.internal));
    _deleteUser(identity.uid);
    return const DeleteMe204();
  }

  /// Deletes [identity]'s account behind the app's back, mirroring
  /// `DELETE /api/me`: hard-deletes owned Lists (recording `deletedByOwner`
  /// tombstones for active Editors of live Lists and preserving existing
  /// tombstones for already soft-deleted owned Lists), removes memberships on
  /// other Lists and renumbers mentions so surviving Members pull
  /// `formerMember: true`, removes the User, and revokes their identity.
  void deleteUserNow(FakeIdentity identity) => _deleteUser(identity.uid);

  void _deleteUser(String uid) {
    final owned = [
      for (final l in _lists.values)
        if (l.ownerUid == uid) l,
    ];
    for (final l in owned) {
      final seq = l.deletedAt == null ? ++_changeSeq : (l.deletedSeq ?? 0);
      for (final memberUid in l.members.keys) {
        if (memberUid == uid) continue;
        (_deletedListTombstones[memberUid] ??= {})[l.id] = seq;
      }
      _items.removeWhere((_, item) => item.listId == l.id);
      _history.removeWhere((h) => h.listId == l.id);
      _shareLinks.removeWhere((s) => s.listId == l.id);
      _lists.remove(l.id);
    }
    for (final l in _lists.values) {
      if (l.members.remove(uid) != null) _renumberMentions(l.id, uid);
      l.endedMembers.remove(uid);
      l.memberJoinedSeq.remove(uid);
    }
    _users.remove(uid);
    _deletedUids.add(uid);
    _deletedListTombstones.remove(uid);
    auth.removeIdentity(uid);
  }

  @override
  Future<UpdateMeResult> updateMe({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
    required UserUpdate body,
  }) async {
    _failIfOffline('/api/me');
    final identity = _caller;
    final user = identity == null ? null : _users[identity.uid];
    if (identity == null || user == null) return const UpdateMe401(_unauthenticated);
    if (rateLimited) {
      return const UpdateMe429(ApiError(code: ApiErrorCode.rateLimited, message: 'too many requests'));
    }
    final name = body.displayName.trim();
    if (rejectDisplayNames || name.isEmpty || name.runes.length > _maxDisplayNameLength) {
      return const UpdateMe400(ApiError(code: ApiErrorCode.invalidDisplayName, message: 'invalid display name'));
    }
    final updated = User(id: user.id, email: user.email, displayName: name, displayNameConfirmed: true);
    _users[identity.uid] = updated;
    return UpdateMe200(updated);
  }

  // ---- Lists -------------------------------------------------------------

  /// How many Lists a User may own (not deleted), like the server's 100.
  int listLimit = 100;

  /// When true, the next List create is applied but its response is lost, as
  /// when the connection drops before the answer arrives.
  bool loseNextCreateResponse = false;

  /// When set (401 or 429), loading the User's Lists answers with this status.
  int? listListsStatus;

  /// When true, loading a List's Members answers 429, whatever else works.
  bool listMembersRateLimited = false;

  /// Every List the fake backend knows, deleted or not, in creation order.
  final _lists = <String, _FakeList>{};
  int _nextListId = 1;

  /// Names of the Lists [identity] is a Member of and that aren't deleted.
  List<String> listNamesOf(FakeIdentity identity) => [
    for (final l in _lists.values)
      if (l.deletedAt == null && l.isMember(identity.uid)) l.name,
  ];

  /// Stores a List owned by [owner], as if created earlier. [sharedWith] adds
  /// Editors; [otherMembers] adds Members who aren't Users of this test.
  String addList(
    FakeIdentity owner, {
    required String name,
    int uncheckedItemCount = 0,
    List<FakeIdentity> sharedWith = const [],
    int otherMembers = 0,
    Duration? deletedAgo,
  }) {
    final id = '00000000-0000-4000-8000-${(_nextListId++).toString().padLeft(12, '0')}';
    final createdAt = DateTime.now().toUtc();
    final members = <String, DateTime>{owner.uid: createdAt};
    var order = 1;
    for (final e in sharedWith) {
      members.putIfAbsent(e.uid, () => createdAt.add(Duration(seconds: order++)));
    }
    for (var i = 0; i < otherMembers; i++) {
      members['other-$id-$i'] = createdAt.add(Duration(seconds: order++));
    }
    _lists[id] = _FakeList(
      id: id,
      ownerUid: owner.uid,
      name: name,
      createdAt: createdAt,
      members: members,
      uncheckedItemCount: uncheckedItemCount,
      deletedAt: deletedAgo == null ? null : DateTime.now().toUtc().subtract(deletedAgo),
    );
    return id;
  }

  /// Stores a List owned by someone else and shared with [editor].
  String addListSharedWith(FakeIdentity editor, {required String name, int uncheckedItemCount = 0}) => addList(
    FakeIdentity(uid: 'owner-of-$name', email: 'owner@example.com'),
    name: name,
    sharedWith: [editor],
    uncheckedItemCount: uncheckedItemCount,
  );

  /// Removes List [id] for good behind the app's back, as the purge does.
  void purgeListNow(String id) => _lists.remove(id);

  /// Deletes List [id] behind the app's back, e.g. from another device.
  void deleteListNow(String id) => _lists[id]!
    ..deletedAt = DateTime.now().toUtc()
    ..deletedSeq = ++_changeSeq;

  /// The Owner removes [member] from List [listId] behind the app's back.
  void removeMemberNow(String listId, FakeIdentity member) {
    final l = _lists[listId]!;
    if (l.members.containsKey(member.uid)) _endMembership(l, member.uid, TombstoneReason.removed);
  }

  /// [member] joins List [listId] as an Editor behind the app's back, as
  /// through a Share link on their phone.
  void joinListNow(String listId, FakeIdentity member) {
    final l = _lists[listId]!;
    if (l.isMember(member.uid)) return;
    l.endedMembers.remove(member.uid);
    l.members[member.uid] = DateTime.now().toUtc();
    l.memberJoinedSeq[member.uid] = ++_changeSeq;
    _renumberMentions(l.id, member.uid);
  }

  /// [member] leaves List [listId] behind the app's back (e.g. from another phone).
  void leaveListNow(String listId, FakeIdentity member) {
    final l = _lists[listId]!;
    if (l.members.containsKey(member.uid)) _endMembership(l, member.uid, TombstoneReason.left);
  }

  /// Ends [uid]'s membership of [l] for [reason], as the backend does.
  void _endMembership(_FakeList l, String uid, TombstoneReason reason) {
    l.members.remove(uid);
    l.endedMembers[uid] = (reason: reason, seq: ++_changeSeq);
    _renumberMentions(l.id, uid);
  }

  /// Gives the Items of List [listId] that [uid] added or checked, and the
  /// history entries they cleared, a new change number, as the backend does
  /// when their membership ends or starts again.
  void _renumberMentions(String listId, String uid) {
    final seq = ++_changeSeq;
    for (final i in _items.values) {
      if (i.listId == listId && !i.deleted && (i.addedByUid == uid || i.checkedByUid == uid)) i.seq = seq;
    }
    for (final h in _history) {
      if (h.listId == listId && h.clearedByUid == uid) h.seq = seq;
    }
  }

  static const _restoreWindow = Duration(days: 30);

  List<MemberSummary> _membersOf(_FakeList l) {
    final entries = l.members.entries.toList()
      ..sort((a, b) {
        if (a.key == l.ownerUid) return -1;
        if (b.key == l.ownerUid) return 1;
        final byJoin = a.value.compareTo(b.value);
        return byJoin != 0 ? byJoin : a.key.compareTo(b.key);
      });
    return [
      for (final e in entries)
        MemberSummary(
          id: _userIdOf(e.key),
          displayName: _displayNameOf(e.key),
          role: e.key == l.ownerUid ? Role.owner : Role.editor,
          joinedAt: e.value,
        ),
    ];
  }

  ListSummary _summary(_FakeList l, String uid) => ListSummary(
    id: l.id,
    name: l.name,
    role: l.ownerUid == uid ? Role.owner : Role.editor,
    // Counted from its Items once it has any, as the server does.
    uncheckedItemCount: _items.values.any((i) => i.listId == l.id)
        ? _liveItems.where((i) => i.listId == l.id && i.checkedAt == null).length
        : l.uncheckedItemCount,
    memberCount: l.members.length,
    members: _membersOf(l),
    createdAt: l.createdAt,
  );

  DeletedList _deleted(_FakeList l) =>
      DeletedList(id: l.id, name: l.name, deletedAt: l.deletedAt!, purgeAt: l.deletedAt!.add(_restoreWindow));

  bool _restorable(_FakeList l) => DateTime.now().toUtc().isBefore(l.deletedAt!.add(_restoreWindow));

  int _ownedLive(String uid) => _lists.values.where((l) => l.ownerUid == uid && l.deletedAt == null).length;

  /// The List [listId] as [uid] may see it: null when they aren't a Member or
  /// it is gone for good.
  _FakeList? _visible(String listId, String uid) {
    final l = _lists[listId];
    if (l == null || !l.isMember(uid)) return null;
    if (l.deletedAt != null && !_restorable(l)) return null;
    return l;
  }

  static ApiError _error(ApiErrorCode code, {int? limit}) => ApiError(code: code, message: code.toJson(), limit: limit);

  static String? _validName(String raw) {
    final name = raw.trim();
    if (name.isEmpty || name.runes.length > 60 || name.runes.any((r) => r < 0x20 || r == 0x7f)) return null;
    return name;
  }

  @override
  Future<ListListsResult> listLists({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
  }) async {
    _failIfOffline('/api/lists');
    final identity = _caller;
    if (identity == null || listListsStatus == 401) return const ListLists401(_unauthenticated);
    if (listListsStatus == 429) return ListLists429(_error(ApiErrorCode.rateLimited));
    final mine = _lists.values.where((l) => l.deletedAt == null && l.isMember(identity.uid)).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return ListLists200(ListSummaries(lists: [for (final l in mine) _summary(l, identity.uid)]));
  }

  @override
  Future<CreateListResult> createList({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
    required ListCreate body,
  }) async {
    _failIfOffline('/api/lists');
    final identity = auth.current;
    if (identity == null) return const CreateList401(_unauthenticated);
    if (rateLimited) return CreateList429(_error(ApiErrorCode.rateLimited));
    final result = _createList(identity, body);
    if (loseNextCreateResponse) {
      loseNextCreateResponse = false;
      throw DioException.receiveTimeout(
        timeout: const Duration(seconds: 30),
        requestOptions: RequestOptions(path: '/api/lists'),
      );
    }
    return result;
  }

  CreateListResult _createList(FakeIdentity identity, ListCreate body) {
    final existing = _lists[body.id];
    if (existing != null) {
      if (existing.ownerUid != identity.uid) return CreateList409(_error(ApiErrorCode.listIdTaken));
      if (existing.deletedAt != null) return CreateList409(_error(ApiErrorCode.listDeleted));
      return CreateList200(_summary(existing, identity.uid));
    }
    final name = _validName(body.name.value);
    if (name == null) return CreateList400(_error(ApiErrorCode.invalidListName));
    if (_ownedLive(identity.uid) >= listLimit) {
      return CreateList409(_error(ApiErrorCode.limitExceeded, limit: listLimit));
    }
    final now = DateTime.now().toUtc();
    final created = _FakeList(
      id: body.id,
      ownerUid: identity.uid,
      name: name,
      createdAt: now,
      members: {identity.uid: now},
    );
    _lists[body.id] = created;
    return CreateList201(_summary(created, identity.uid));
  }

  @override
  Future<RenameListResult> renameList({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
    required String listId,
    required ListRename body,
  }) async {
    _failIfOffline('/api/lists/$listId');
    final identity = auth.current;
    if (identity == null) return const RenameList401(_unauthenticated);
    final l = _visible(listId, identity.uid);
    if (l == null) return RenameList404(_error(ApiErrorCode.listNotFound));
    if (l.ownerUid != identity.uid) return RenameList403(_error(ApiErrorCode.notListOwner));
    if (l.deletedAt != null) return RenameList409(_error(ApiErrorCode.listDeleted));
    final name = _validName(body.name.value);
    if (name == null) return RenameList400(_error(ApiErrorCode.invalidListName));
    l.name = name;
    return RenameList200(_summary(l, identity.uid));
  }

  @override
  Future<DeleteListResult> deleteList({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
    required String listId,
  }) async {
    _failIfOffline('/api/lists/$listId');
    final identity = _caller;
    if (identity == null) return const DeleteList401(_unauthenticated);
    final l = _visible(listId, identity.uid);
    if (l == null) return DeleteList404(_error(ApiErrorCode.listNotFound));
    if (l.ownerUid != identity.uid) return DeleteList403(_error(ApiErrorCode.notListOwner));
    if (l.deletedAt == null) {
      l.deletedAt = DateTime.now().toUtc();
      l.deletedSeq = ++_changeSeq;
    }
    return DeleteList200(_deleted(l));
  }

  @override
  Future<RestoreListResult> restoreList({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
    required String listId,
  }) async {
    _failIfOffline('/api/lists/$listId/restore');
    final identity = auth.current;
    if (identity == null) return const RestoreList401(_unauthenticated);
    final l = _visible(listId, identity.uid);
    if (l == null) return RestoreList404(_error(ApiErrorCode.listNotFound));
    if (l.ownerUid != identity.uid) return RestoreList403(_error(ApiErrorCode.notListOwner));
    if (l.deletedAt != null && _ownedLive(identity.uid) >= listLimit) {
      return RestoreList409(_error(ApiErrorCode.limitExceeded, limit: listLimit));
    }
    l.deletedAt = null;
    return RestoreList200(_summary(l, identity.uid));
  }

  @override
  Future<ListDeletedListsResult> listDeletedLists({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
  }) async {
    _failIfOffline('/api/deleted-lists');
    final identity = auth.current;
    if (identity == null) return const ListDeletedLists401(_unauthenticated);
    final deleted =
        _lists.values.where((l) => l.ownerUid == identity.uid && l.deletedAt != null && _restorable(l)).toList()
          ..sort((a, b) => b.deletedAt!.compareTo(a.deletedAt!));
    return ListDeletedLists200(DeletedLists(lists: [for (final l in deleted) _deleted(l)]));
  }

  // ---- Items and sync ---------------------------------------------------

  /// How many Items a List may hold, like the server's 500.
  int itemLimit = 500;

  /// While set, sync answers reach the app only once it completes, as over a
  /// slow network: the server has already answered by then.
  Completer<void>? slowSync;

  /// When set, the server refuses every push as a whole with this HTTP
  /// status (e.g. 400, 403, 503) instead of answering it.
  int? refusePushes;

  /// When set, every pushed mutation is rejected with this code, as when the
  /// User was removed from the List meanwhile.
  ApiErrorCode? rejectMutations;

  /// When set, only mutations of these types are rejected by
  /// [rejectMutations]; the others are applied as usual.
  Set<MutationType>? rejectOnly;

  /// Every Item the fake backend knows, removed or not, in creation order.
  final _items = <String, _FakeItem>{};
  final _mutationResults = <String, MutationResult>{};
  int _changeSeq = 0;
  int _nextItemId = 1;

  /// Stores an Item on List [listId], as if added earlier by [addedBy].
  /// [checkedBy] checks it.
  String addItem(
    String listId, {
    required String name,
    required FakeIdentity addedBy,
    String? quantity,
    ItemUnit? unit,
    String? note,
    FakeIdentity? checkedBy,
  }) {
    final id = '00000000-0000-4000-9000-${(_nextItemId++).toString().padLeft(12, '0')}';
    final now = DateTime.now().toUtc();
    _items[id] = _FakeItem(
      id: id,
      listId: listId,
      name: name,
      quantity: quantity,
      unit: unit?.toJson(),
      note: note,
      addedByUid: addedBy.uid,
      addedAt: now.add(Duration(milliseconds: _nextItemId)),
      checkedByUid: checkedBy?.uid,
      checkedAt: checkedBy == null ? null : now,
      seq: ++_changeSeq,
    );
    return id;
  }

  /// [by] checks the Item named [name] behind the app's back, e.g. on another phone.
  void checkItemNow(String name, {required FakeIdentity by}) => _liveItems.firstWhere((i) => i.name == name)
    ..checkedByUid = by.uid
    ..checkedAt = DateTime.now().toUtc()
    ..seq = ++_changeSeq;

  /// [by] puts the Item named [name] back to buy behind the app's back.
  void uncheckItemNow(String name, {required FakeIdentity by}) => _liveItems.firstWhere((i) => i.name == name)
    ..checkedByUid = null
    ..checkedAt = null
    ..seq = ++_changeSeq;

  /// Someone removes the Item named [name] behind the app's back.
  void removeItemNow(String name) => _liveItems.firstWhere((i) => i.name == name)
    ..deleted = true
    ..seq = ++_changeSeq;

  /// [by] clears the Checked Items of List [listId] behind the app's back,
  /// e.g. on another phone.
  void clearCheckedNow(String listId, {required FakeIdentity by}) {
    for (final i in _liveItems.where((i) => i.listId == listId && i.checkedAt != null).toList()) {
      _clear(i, by: by.uid);
    }
  }

  /// Tombstones [item] and records it in its List's Item history, each with
  /// its own change number, as the server does.
  void _clear(_FakeItem item, {required String by}) {
    item
      ..deleted = true
      ..cleared = true
      ..seq = ++_changeSeq;
    _history.add(
      _FakeHistoryEntry(
        itemId: item.id,
        listId: item.listId,
        name: item.name,
        quantity: item.quantity,
        unit: item.unit,
        note: item.note,
        clearedAt: _clearedAt(),
        clearedByUid: by,
        seq: ++_changeSeq,
      ),
    );
  }

  /// The Item history of every List, in the order the Items were cleared.
  final _history = <_FakeHistoryEntry>[];

  /// Now, but after every clear before it, so history order is clear-cut.
  DateTime _clearedAt() {
    final now = DateTime.now().toUtc();
    final last = _history.lastOrNull?.clearedAt;
    return last == null || now.isAfter(last) ? now : last.add(const Duration(microseconds: 1));
  }

  Iterable<_FakeItem> get _liveItems => _items.values.where((i) => !i.deleted);

  /// Names of the Items on List [listId] still to buy, in insertion order.
  List<String> itemsToBuy(String listId) => [
    for (final i in _liveItems)
      if (i.listId == listId && i.checkedAt == null) i.name,
  ];

  /// Names of the Checked Items on List [listId].
  List<String> itemsInBasket(String listId) => [
    for (final i in _liveItems)
      if (i.listId == listId && i.checkedAt != null) i.name,
  ];

  /// The Item named [name], as the server stores it.
  Item serverItem(String name) => _toItem(_liveItems.firstWhere((i) => i.name == name));

  String _displayNameOf(String uid) => _users[uid]?.displayName ?? uid;

  String _userIdOf(String uid) => _users[uid]?.id ?? 'user-$uid';

  UserRef _userRef(String listId, String uid) {
    final active = _lists[listId]?.isMember(uid) ?? false;
    return active
        ? UserRef(id: _userIdOf(uid), displayName: _displayNameOf(uid))
        : UserRef(id: _userIdOf(uid), displayName: '', formerMember: true);
  }

  ItemCheckedBy _checkedByRef(String listId, String uid) {
    final active = _lists[listId]?.isMember(uid) ?? false;
    return active
        ? ItemCheckedBy(id: _userIdOf(uid), displayName: _displayNameOf(uid))
        : ItemCheckedBy(id: _userIdOf(uid), displayName: '', formerMember: true);
  }

  HistoryEntry _toHistoryEntry(_FakeHistoryEntry h) => HistoryEntry(
    itemId: h.itemId,
    listId: h.listId,
    name: h.name,
    quantity: h.quantity,
    unit: h.unit == null ? null : HistoryEntryUnit.fromJson(h.unit),
    note: h.note,
    clearedAt: h.clearedAt,
    clearedBy: _userRef(h.listId, h.clearedByUid),
  );

  Item _toItem(_FakeItem i) => Item(
    id: i.id,
    listId: i.listId,
    name: i.name,
    // Like the server, every optional field is sent, as null when empty.
    quantity: (value: i.quantity),
    unit: (value: i.unit == null ? null : ItemUnit.fromJson(i.unit)),
    note: (value: i.note),
    addedBy: _userRef(i.listId, i.addedByUid),
    addedAt: i.addedAt,
    checkedAt: (value: i.checkedAt),
    checkedBy: (value: i.checkedByUid == null ? null : _checkedByRef(i.listId, i.checkedByUid!)),
    updatedAt: i.addedAt,
  );

  /// How many times [pushMutations] was called.
  int pushAttempts = 0;

  @override
  Future<PushMutationsResult> pushMutations({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
    required PushRequest body,
  }) async {
    pushAttempts++;
    _failIfOffline('/api/sync/push');
    final identity = _caller;
    if (identity == null) return const PushMutations401(_unauthenticated);
    // Read the request as the server would: from the JSON on the wire.
    body = PushRequest.fromJson(_wire(body.toJson()));
    switch (refusePushes) {
      case null:
        break;
      case 400:
        return PushMutations400(_error(ApiErrorCode.invalidItem));
      case final status:
        final request = RequestOptions(path: '/api/sync/push');
        throw DioException.badResponse(
          statusCode: status,
          requestOptions: request,
          response: Response(requestOptions: request, statusCode: status),
        );
    }
    if (body.mutations.isEmpty || body.mutations.length > 100) {
      return PushMutations400(_error(ApiErrorCode.invalidItem));
    }
    return PushMutations200(
      PushResponse(results: [for (final m in body.mutations) _mutationResults[m.id] ??= _apply(identity, m)]),
    );
  }

  MutationResult _apply(FakeIdentity identity, Mutation m) {
    MutationResult rejected(ApiErrorCode code, {int? limit}) => MutationResult(
      mutationId: m.id,
      status: MutationResultStatus.rejected,
      reason: _error(code, limit: limit),
    );
    final applied = MutationResult(mutationId: m.id, status: MutationResultStatus.applied);
    if (rejectMutations case final code? when rejectOnly?.contains(m.type) ?? true) return rejected(code);
    final fields = m.fields ?? const ItemFields();
    bool hasDeletedListTombstone(String? listId) =>
        listId != null && (_deletedListTombstones[identity.uid]?.containsKey(listId) ?? false);
    switch (m.type) {
      case MutationType.itemCreate:
        final listId = m.listId;
        if (listId != null && (_lists[listId]?.isFormerMember(identity.uid) ?? false)) {
          return rejected(ApiErrorCode.notAMember);
        }
        if (hasDeletedListTombstone(listId)) return rejected(ApiErrorCode.listDeleted);
        final list = listId == null ? null : _visible(listId, identity.uid);
        if (listId == null || list == null) return rejected(ApiErrorCode.listNotFound);
        if (list.deletedAt != null) return rejected(ApiErrorCode.listDeleted);
        if (_items.containsKey(m.entityId)) return rejected(ApiErrorCode.invalidItem);
        final name = fields.name?.trim() ?? '';
        if (name.isEmpty || name.runes.length > 80) return rejected(ApiErrorCode.invalidItem);
        if (_liveItems.where((i) => i.listId == listId).length >= itemLimit) {
          return rejected(ApiErrorCode.limitExceeded, limit: itemLimit);
        }
        _items[m.entityId] = _FakeItem(
          id: m.entityId,
          listId: listId,
          name: name,
          quantity: fields.quantity?.value,
          unit: fields.unit?.value?.toJson(),
          note: fields.note?.value,
          addedByUid: identity.uid,
          addedAt: DateTime.now().toUtc(),
          seq: ++_changeSeq,
        );
        return applied;
      case MutationType.itemUpdate || MutationType.itemDelete:
        final item = _items[m.entityId];
        if (item != null && (_lists[item.listId]?.isFormerMember(identity.uid) ?? false)) {
          return rejected(ApiErrorCode.notAMember);
        }
        if (hasDeletedListTombstone(m.listId)) return rejected(ApiErrorCode.listDeleted);
        final list = item == null ? null : _visible(item.listId, identity.uid);
        if (item == null || list == null) return rejected(ApiErrorCode.itemNotFound);
        if (list.deletedAt != null) return rejected(ApiErrorCode.listDeleted);
        if (item.deleted) return rejected(ApiErrorCode.itemDeleted);
        if (m.type == MutationType.itemDelete) {
          item.deleted = true;
        } else {
          if (fields.name case final name?) item.name = name.trim();
          // A field present as null clears it.
          if (fields.quantity case final q?) item.quantity = q.value;
          if (fields.unit case final u?) item.unit = u.value?.toJson();
          if (fields.note case final n?) item.note = n.value;
          if (fields.checked case final checked?) {
            item.checkedAt = checked ? DateTime.now().toUtc() : null;
            item.checkedByUid = checked ? identity.uid : null;
          }
        }
        item.seq = ++_changeSeq;
        return applied;
      case MutationType.itemClear:
        final item = _items[m.entityId];
        if (item != null && (_lists[item.listId]?.isFormerMember(identity.uid) ?? false)) {
          return rejected(ApiErrorCode.notAMember);
        }
        if (hasDeletedListTombstone(m.listId)) return rejected(ApiErrorCode.listDeleted);
        final list = item == null ? null : _visible(item.listId, identity.uid);
        if (item == null || list == null) return rejected(ApiErrorCode.itemNotFound);
        if (list.deletedAt != null) return rejected(ApiErrorCode.listDeleted);
        if (item.cleared) return applied; // cleared already, e.g. on another phone: nothing more to record
        if (item.deleted) return rejected(ApiErrorCode.itemDeleted);
        if (item.checkedAt == null) return rejected(ApiErrorCode.itemNotChecked);
        _clear(item, by: identity.uid);
        return applied;
    }
  }

  @override
  Future<PullChangesResult> pullChanges({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
    String? cursor,
    int? limit,
  }) async {
    _failIfOffline('/api/sync/pull');
    final identity = _caller;
    if (identity == null) return const PullChanges401(_unauthenticated);
    final initial = cursor == null;
    final since = initial ? 0 : int.parse(cursor);
    bool visible(String listId) {
      final list = _lists[listId];
      return list != null && list.deletedAt == null && list.isMember(identity.uid);
    }

    int effectiveSeq(String listId, int seq) => math.max(seq, _lists[listId]?.memberJoinedSeq[identity.uid] ?? 0);

    // Items and history entries share one stream of change numbers.
    final changed = <({int seq, _FakeItem? item, _FakeHistoryEntry? entry})>[
      for (final i in _items.values)
        if (visible(i.listId) && effectiveSeq(i.listId, i.seq) > since)
          (seq: effectiveSeq(i.listId, i.seq), item: i, entry: null),
      for (final h in _history)
        if (visible(h.listId) && effectiveSeq(h.listId, h.seq) > since)
          (seq: effectiveSeq(h.listId, h.seq), item: null, entry: h),
    ]..sort((a, b) => a.seq.compareTo(b.seq));
    final page = changed.take(limit ?? 500).toList();
    final items = [for (final c in page) ?c.item];
    final lastPage = page.length == changed.length;
    // Lists deleted or whose membership ended since, sent with the last page.
    final deleted = !lastPage
        ? const <_FakeList>[]
        : _lists.values.where((l) => l.deletedAt != null && (l.deletedSeq ?? 0) > since && l.isMember(identity.uid));
    final ended = !lastPage
        ? const <({String listId, TombstoneReason reason, int seq})>[]
        : [
            for (final l in _lists.values)
              if (l.endedMembers[identity.uid] case final e? when e.seq > since)
                (listId: l.id, reason: e.reason, seq: e.seq),
          ];
    final ownerDeleted = !lastPage
        ? const <({String listId, int seq})>[]
        : [
            for (final e in (_deletedListTombstones[identity.uid] ?? const <String, int>{}).entries)
              if (e.value > since) (listId: e.key, seq: e.value),
          ];
    final last = [
      if (page.isNotEmpty) page.last.seq,
      for (final l in deleted) l.deletedSeq!,
      for (final e in ended) e.seq,
      for (final d in ownerDeleted) d.seq,
      since,
    ].reduce(math.max);
    final answer = PullChanges200(
      _pullResponse(
        items: [for (final i in items.where((i) => !i.deleted)) _toItem(i)],
        history: [
          for (final c in page)
            if (c.entry case final h?) _toHistoryEntry(h),
        ],
        tombstones: [
          for (final i in items.where((i) => i.deleted))
            Tombstone(type: TombstoneType.item, id: i.id, listId: i.listId),
          for (final l in deleted)
            Tombstone(
              type: TombstoneType.list,
              id: l.id,
              reason: l.ownerUid == identity.uid ? TombstoneReason.deleted : TombstoneReason.deletedByOwner,
            ),
          // Like the server, an initial pull (no cursor) omits past ended-membership
          // and Owner-deleted List tombstones.
          if (!initial) ...[
            for (final e in ended) Tombstone(type: TombstoneType.list, id: e.listId, reason: e.reason),
            for (final d in ownerDeleted)
              Tombstone(type: TombstoneType.list, id: d.listId, reason: TombstoneReason.deletedByOwner),
          ],
        ],
        cursor: '$last',
        hasMore: !lastPage,
      ),
    );
    await slowSync?.future;
    return answer;
  }

  static const _unauthenticated = ApiError(code: ApiErrorCode.unauthenticated, message: 'no valid token');

  /// [json] as it arrives after a trip over the wire.
  static Map<String, Object?> _wire(Map<String, Object?> json) => jsonDecode(jsonEncode(json)) as Map<String, Object?>;

  /// A pull response as the app's client decodes it from the wire.
  static PullResponse _pullResponse({
    required List<Item> items,
    required List<HistoryEntry> history,
    required List<Tombstone> tombstones,
    required String cursor,
    required bool hasMore,
  }) => PullResponse.fromJson(
    _wire(
      PullResponse(items: items, history: history, tombstones: tombstones, cursor: cursor, hasMore: hasMore).toJson(),
    ),
  );

  void _failIfOffline(String path) {
    if (offline) {
      throw DioException.connectionError(
        requestOptions: RequestOptions(path: path),
        reason: 'FakeApiClient is offline',
      );
    }
  }

  // ---- Members ------------------------------------------------------------

  @override
  Future<ListMembersResult> listMembers({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
    required String listId,
  }) async {
    _failIfOffline('/api/lists/$listId/members');
    final identity = auth.current;
    if (identity == null) return const ListMembers401(_unauthenticated);
    if (rateLimited || listMembersRateLimited) return ListMembers429(_error(ApiErrorCode.rateLimited));
    final l = _visible(listId, identity.uid);
    if (l == null) return ListMembers404(_error(ApiErrorCode.listNotFound));
    if (l.deletedAt != null) return ListMembers409(_error(ApiErrorCode.listDeleted));
    return ListMembers200(ListMembersResponse(members: _membersOf(l), maxMembers: maxMembersPerList));
  }

  @override
  Future<RemoveMemberResult> removeMember({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
    required String listId,
    required String userId,
  }) async {
    _failIfOffline('/api/lists/$listId/members/$userId');
    final identity = auth.current;
    if (identity == null) return const RemoveMember401(_unauthenticated);
    if (rateLimited) return RemoveMember429(_error(ApiErrorCode.rateLimited));
    final (l, status, error) = _ownerOfLive(listId, identity.uid);
    switch (status) {
      case 404:
        return RemoveMember404(error!);
      case 403:
        return RemoveMember403(error!);
      case 409:
        return RemoveMember409(error!);
    }
    if (_userIdOf(l!.ownerUid) == userId) {
      return RemoveMember409(_error(ApiErrorCode.cannotRemoveOwner));
    }
    final targetUid = l.members.keys.where((uid) => _userIdOf(uid) == userId).firstOrNull;
    if (targetUid == null) return RemoveMember404(_error(ApiErrorCode.memberNotFound));
    _endMembership(l, targetUid, TombstoneReason.removed);
    return const RemoveMember204();
  }

  @override
  Future<LeaveListResult> leaveList({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
    required String listId,
  }) async {
    _failIfOffline('/api/lists/$listId/leave');
    final identity = auth.current;
    if (identity == null) return const LeaveList401(_unauthenticated);
    if (rateLimited) return LeaveList429(_error(ApiErrorCode.rateLimited));
    final l = _visible(listId, identity.uid);
    if (l == null) return LeaveList404(_error(ApiErrorCode.listNotFound));
    if (l.deletedAt != null) return LeaveList409(_error(ApiErrorCode.listDeleted));
    if (l.ownerUid == identity.uid) return LeaveList409(_error(ApiErrorCode.ownerCannotLeave));
    _endMembership(l, identity.uid, TombstoneReason.left);
    return const LeaveList204();
  }

  // ---- Share links --------------------------------------------------------

  /// Every Share link the fake backend knows, in the order they were made.
  final _shareLinks = <_FakeShareLink>[];
  int _nextShareLinkToken = 1;

  /// How many Members a List can have, like the server's 20.
  int maxMembersPerList = 20;

  /// The deep link a Share link made by the fake backend carries.
  static String shareLinkUrl(String token) => 'https://cesta.tsantana.dev/join/$token';

  /// Makes a Share link to List [listId] behind the app's back (as if from
  /// the Owner's other phone), turning off the previous one; returns its token.
  String makeShareLink(String listId) => _makeShareLink(listId).token;

  /// The Share link with [token] stops working: [reason] is why.
  void stopShareLink(String token, ShareLinkStop reason) {
    final link = _shareLinks.firstWhere((l) => l.token == token);
    switch (reason) {
      case ShareLinkStop.expired:
        link.expiresAt = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
      case ShareLinkStop.turnedOff:
        link.stopped = ApiErrorCode.shareLinkRevoked;
      case ShareLinkStop.replaced:
        link.stopped = ApiErrorCode.shareLinkReplaced;
    }
  }

  /// Whether List [listId] has a Share link that works now.
  bool hasActiveShareLink(String listId) => _activeShareLink(listId) != null;

  _FakeShareLink? _activeShareLink(String listId) =>
      _shareLinks.where((l) => l.listId == listId && l.stopped == null && l.works).lastOrNull;

  _FakeShareLink _makeShareLink(String listId) {
    for (final l in _shareLinks.where((l) => l.listId == listId && l.stopped == null)) {
      l.stopped = ApiErrorCode.shareLinkReplaced;
    }
    final now = DateTime.now().toUtc();
    final link = _FakeShareLink(
      listId: listId,
      token: 'share-token-${_nextShareLinkToken++}',
      createdAt: now,
      expiresAt: now.add(const Duration(days: 7)),
    );
    _shareLinks.add(link);
    return link;
  }

  /// List [listId] when [uid] owns it and it isn't deleted; otherwise the
  /// error the server answers with, as (status, error).
  (_FakeList?, int, ApiError?) _ownerOfLive(String listId, String uid) {
    final l = _visible(listId, uid);
    if (l == null) return (null, 404, _error(ApiErrorCode.listNotFound));
    if (l.ownerUid != uid) return (null, 403, _error(ApiErrorCode.notListOwner));
    if (l.deletedAt != null) return (null, 409, _error(ApiErrorCode.listDeleted));
    return (l, 200, null);
  }

  @override
  Future<GetShareLinkResult> getShareLink({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
    required String listId,
  }) async {
    _failIfOffline('/api/lists/$listId/share-link');
    final identity = auth.current;
    if (identity == null) return const GetShareLink401(_unauthenticated);
    final (_, status, error) = _ownerOfLive(listId, identity.uid);
    switch (status) {
      case 404:
        return GetShareLink404(error!);
      case 403:
        return GetShareLink403(error!);
      case 409:
        return GetShareLink409(error!);
    }
    final active = _activeShareLink(listId);
    return GetShareLink200(ShareLinkState(active: active != null, expiresAt: active?.expiresAt));
  }

  @override
  Future<CreateShareLinkResult> createShareLink({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
    required String listId,
  }) async {
    _failIfOffline('/api/lists/$listId/share-link');
    final identity = auth.current;
    if (identity == null) return const CreateShareLink401(_unauthenticated);
    final (_, status, error) = _ownerOfLive(listId, identity.uid);
    switch (status) {
      case 404:
        return CreateShareLink404(error!);
      case 403:
        return CreateShareLink403(error!);
      case 409:
        return CreateShareLink409(error!);
    }
    final link = _makeShareLink(listId);
    return CreateShareLink201(
      ShareLink(url: shareLinkUrl(link.token), createdAt: link.createdAt, expiresAt: link.expiresAt),
    );
  }

  @override
  Future<RevokeShareLinkResult> revokeShareLink({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
    required String listId,
  }) async {
    _failIfOffline('/api/lists/$listId/share-link');
    final identity = auth.current;
    if (identity == null) return const RevokeShareLink401(_unauthenticated);
    final (_, status, error) = _ownerOfLive(listId, identity.uid);
    switch (status) {
      case 404:
        return RevokeShareLink404(error!);
      case 403:
        return RevokeShareLink403(error!);
      case 409:
        return RevokeShareLink409(error!);
    }
    for (final l in _shareLinks.where((l) => l.listId == listId && l.stopped == null)) {
      l.stopped = ApiErrorCode.shareLinkRevoked;
    }
    return const RevokeShareLink200(ShareLinkState(active: false));
  }

  /// The link with [token] and its List, or the error the server answers
  /// with, as (status, error).
  (_FakeShareLink?, _FakeList?, int, ApiError?) _openShareLink(String token) {
    final link = _shareLinks.where((l) => l.token == token).firstOrNull;
    final list = link == null ? null : _lists[link.listId];
    if (link == null || list == null) return (null, null, 404, _error(ApiErrorCode.shareLinkNotFound));
    if (list.deletedAt != null) {
      if (!_restorable(list)) return (null, null, 404, _error(ApiErrorCode.shareLinkNotFound));
      return (null, null, 409, _error(ApiErrorCode.listDeleted));
    }
    return (link, list, 200, null);
  }

  @override
  Future<LookupShareLinkResult> lookupShareLink({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
    required ShareLinkToken body,
  }) async {
    _failIfOffline('/api/share-links/lookup');
    final identity = auth.current;
    if (identity == null) return const LookupShareLink401(_unauthenticated);
    final (link, list, status, error) = _openShareLink(body.token);
    switch (status) {
      case 404:
        return LookupShareLink404(error!);
      case 409:
        return LookupShareLink409(error!);
    }
    return LookupShareLink200(
      ShareLinkPreview(
        listId: list!.id,
        listName: list.name,
        owner: UserRef(id: _userIdOf(list.ownerUid), displayName: _displayNameOf(list.ownerUid)),
        alreadyMember: list.isMember(identity.uid),
        state: link!.state,
      ),
    );
  }

  @override
  Future<JoinShareLinkResult> joinShareLink({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
    required ShareLinkToken body,
  }) async {
    _failIfOffline('/api/share-links/join');
    final identity = auth.current;
    if (identity == null) return const JoinShareLink401(_unauthenticated);
    final (link, list, status, error) = _openShareLink(body.token);
    switch (status) {
      case 404:
        return JoinShareLink404(error!);
      case 409:
        return JoinShareLink409(error!);
    }
    if (!list!.isMember(identity.uid)) {
      if (link!.stoppedCode case final code?) return JoinShareLink409(_error(code));
      if (list.members.length >= maxMembersPerList) {
        return JoinShareLink409(_error(ApiErrorCode.listFull, limit: maxMembersPerList));
      }
      list.endedMembers.remove(identity.uid);
      list.members[identity.uid] = DateTime.now().toUtc();
      list.memberJoinedSeq[identity.uid] = ++_changeSeq;
      _renumberMentions(list.id, identity.uid);
    }
    return JoinShareLink200(_summary(list, identity.uid));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeApiClient does not implement ${invocation.memberName} yet');
}

/// A List as the fake backend stores it.
class _FakeList {
  _FakeList({
    required this.id,
    required this.ownerUid,
    required this.name,
    required this.createdAt,
    required this.members,
    this.uncheckedItemCount = 0,
    this.deletedAt,
  });

  final String id;
  final String ownerUid;
  String name;
  final DateTime createdAt;

  /// Active Members of the List, by uid, mapped to when they joined.
  final Map<String, DateTime> members;

  /// Change sequence when a Member joined via Share link, so re-joining pulls
  /// the whole List again.
  final Map<String, int> memberJoinedSeq = {};

  /// Users whose membership ended (removed or left), by uid, for push/pull.
  final Map<String, ({TombstoneReason reason, int seq})> endedMembers = {};

  bool isMember(String uid) => members.containsKey(uid);
  bool isFormerMember(String uid) => !members.containsKey(uid) && endedMembers.containsKey(uid);

  /// The change number of its deletion behind the app's back, for pulls.
  int? deletedSeq;
  final int uncheckedItemCount;
  DateTime? deletedAt;
}

/// An Item as the fake backend stores it.
class _FakeItem {
  _FakeItem({
    required this.id,
    required this.listId,
    required this.name,
    required this.addedByUid,
    required this.addedAt,
    required this.seq,
    this.quantity,
    this.unit,
    this.note,
    this.checkedByUid,
    this.checkedAt,
  });

  final String id;
  final String listId;
  String name;
  String? quantity;
  String? unit;
  String? note;
  final String addedByUid;
  final DateTime addedAt;
  String? checkedByUid;
  DateTime? checkedAt;
  bool deleted = false;

  /// Removed by Clear checked, so it is in its List's Item history.
  bool cleared = false;

  /// The server's change sequence when this Item last changed: the pull cursor.
  int seq;
}

/// An Item history entry as the fake backend stores it.
class _FakeHistoryEntry {
  _FakeHistoryEntry({
    required this.itemId,
    required this.listId,
    required this.name,
    required this.clearedAt,
    required this.clearedByUid,
    required this.seq,
    this.quantity,
    this.unit,
    this.note,
  });

  final String itemId;
  final String listId;
  final String name;
  final String? quantity;
  final String? unit;
  final String? note;
  final DateTime clearedAt;
  final String clearedByUid;

  /// The server's change sequence when it was recorded, or when who cleared
  /// it left or rejoined the List: the pull cursor.
  int seq;
}

/// The OS's connectivity report, following [FakeApiClient.offline].
class _FakeNetworkStatus implements NetworkStatus {
  _FakeNetworkStatus(this._api);

  final FakeApiClient _api;

  @override
  Future<bool> isConnected() async => !_api.offline;

  @override
  Stream<bool> get changes => _api._connectivity.stream;
}

/// Why a Share link stopped working, for [FakeApiClient.stopShareLink].
enum ShareLinkStop { expired, turnedOff, replaced }

/// A Share link as the fake backend stores it. Unlike the server, it keeps the token.
class _FakeShareLink {
  _FakeShareLink({required this.listId, required this.token, required this.createdAt, required this.expiresAt});

  final String listId;
  final String token;
  final DateTime createdAt;
  DateTime expiresAt;

  /// Why the Owner stopped it (share_link_revoked or share_link_replaced), if they did.
  ApiErrorCode? stopped;

  bool get works => DateTime.now().toUtc().isBefore(expiresAt);

  ShareLinkPreviewState get state => switch (stopped) {
    ApiErrorCode.shareLinkRevoked => ShareLinkPreviewState.revoked,
    ApiErrorCode.shareLinkReplaced => ShareLinkPreviewState.replaced,
    _ when !works => ShareLinkPreviewState.expired,
    _ => ShareLinkPreviewState.works,
  };

  /// The error joining it answers with, or null while it works.
  ApiErrorCode? get stoppedCode => switch (state) {
    ShareLinkPreviewState.works => null,
    ShareLinkPreviewState.revoked => ApiErrorCode.shareLinkRevoked,
    ShareLinkPreviewState.replaced => ApiErrorCode.shareLinkReplaced,
    ShareLinkPreviewState.expired => ApiErrorCode.shareLinkExpired,
  };
}
