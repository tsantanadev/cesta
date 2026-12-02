import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../api/generated/cesta_api.dart';

part 'app_database.g.dart';

/// The last health result the app saw from the backend, stored as the API
/// reported it. Single row (id 1). Placeholder table for the walking
/// skeleton; Lists and Items arrive later.
class KnownHealth extends Table {
  IntColumn get id => integer()();
  TextColumn get status => text().map(const _HealthStatusConverter())();
  TextColumn get database => text().map(const _HealthDatabaseConverter())();

  @override
  Set<Column> get primaryKey => {id};
}

/// The signed-in User as the server last reported them, so the app
/// can show it offline. Single row (id 1); cleared on sign out.
class SignedInUser extends Table {
  IntColumn get id => integer()();

  /// The identity provider's user ID, to notice a different User signing in.
  TextColumn get authUid => text()();
  TextColumn get userId => text()();
  TextColumn get email => text()();
  TextColumn get displayName => text()();
  BoolColumn get displayNameConfirmed => boolean()();

  @override
  Set<Column> get primaryKey => {id};
}

/// The Lists the signed-in User is a Member of, as the server last reported
/// them, so the Lists screen works offline. Cleared on sign out.
class KnownLists extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get role => text().map(const _RoleConverter())();
  IntColumn get uncheckedItemCount => integer()();
  IntColumn get memberCount => integer()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// The active Members of each List the signed-in User belongs to, as the server
/// last reported them (from List summaries or List members), so screens work
/// offline and know who is a former Member. Cleared on sign out and dropped
/// with its List.
class KnownListMembers extends Table {
  TextColumn get listId => text()();
  TextColumn get userId => text()();
  TextColumn get displayName => text()();
  TextColumn get role => text().map(const _RoleConverter())();
  DateTimeColumn get joinedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {listId, userId};
}

/// Items as the server last reported them through sync pulls. What the app
/// shows is these with the [Outbox]'s changes on top (see `ItemsStore`), so
/// dropping a rejected change from the outbox rolls the display back.
/// Cleared on sign out.
class SyncedItems extends Table {
  TextColumn get id => text()();
  TextColumn get listId => text()();
  TextColumn get name => text()();
  TextColumn get quantity => text().nullable()();

  /// The [ItemUnit] wire value.
  TextColumn get unit => text().nullable()();
  TextColumn get note => text().nullable()();
  TextColumn get addedById => text()();
  TextColumn get addedByName => text()();
  BoolColumn get addedByFormerMember => boolean().withDefault(const Constant(false))();

  /// Microseconds since the epoch (UTC): Items show in this order, so it keeps
  /// more precision than Drift's DateTime columns.
  IntColumn get addedAtMicros => integer()();
  IntColumn get checkedAtMicros => integer().nullable()();
  TextColumn get checkedById => text().nullable()();
  TextColumn get checkedByName => text().nullable()();
  BoolColumn get checkedByFormerMember => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Each List's Item history as the server reported it through sync pulls:
/// the Items bought (checked, then cleared), so screens can search it
/// offline. One row per cleared Item; a row never changes. Dropped with its
/// List, and cleared on sign out.
class SyncedHistory extends Table {
  TextColumn get itemId => text()();
  TextColumn get listId => text()();
  TextColumn get name => text()();
  TextColumn get quantity => text().nullable()();

  /// The [ItemUnit] wire value.
  TextColumn get unit => text().nullable()();
  TextColumn get note => text().nullable()();

  /// Microseconds since the epoch (UTC), the order history shows in.
  IntColumn get clearedAtMicros => integer()();
  TextColumn get clearedById => text()();
  TextColumn get clearedByName => text()();

  @override
  Set<Column> get primaryKey => {itemId};
}

/// The device's Item changes not yet confirmed by the server, oldest first
/// (ADR-0001). A change stays here, shown on top of [SyncedItems], until the
/// server applied it and a pull brought its result back, or until the server
/// rejected it. Cleared on sign out.
class Outbox extends Table {
  /// Order the changes were made in, which is the order they are pushed in.
  IntColumn get seq => integer().autoIncrement()();

  /// The client mutation ID, so retrying a push applies it once.
  TextColumn get mutationId => text().unique()();

  /// Stored as the [MutationType] wire value.
  TextColumn get type => text().map(const _MutationTypeConverter())();
  TextColumn get itemId => text()();
  TextColumn get listId => text()();

  /// The changed fields, stored as [ItemFields] JSON.
  TextColumn get fields => text().map(const _ItemFieldsConverter())();
  IntColumn get clientTimestampMicros => integer()();

  /// The signed-in User when the change was made: shown as who added or checked it.
  TextColumn get byId => text()();
  TextColumn get byName => text()();

  /// True once the server applied it; it is dropped after the next full pull.
  BoolColumn get applied => boolean().withDefault(const Constant(false))();
}

/// The last pull cursor (single row, id 1). Cleared on sign out.
class SyncCursor extends Table {
  IntColumn get id => integer()();
  TextColumn get cursor => text()();

  @override
  Set<Column> get primaryKey => {id};
}

/// The deep link opened while signed out (single row, id 1), so it is still
/// opened after the User signs in even if the app restarted meanwhile. See
/// `PendingLink`.
class PendingDeepLink extends Table {
  IntColumn get id => integer()();
  TextColumn get location => text()();

  @override
  Set<Column> get primaryKey => {id};
}

/// The Share links this phone made (one per List): the server keeps only a
/// hash of each, so this is the only place its URL is, for Share list to show
/// its Share QR code again (decision on #10).
class MadeShareLinks extends Table {
  TextColumn get listId => text()();
  TextColumn get url => text()();
  DateTimeColumn get expiresAt => dateTime()();

  @override
  Set<Column> get primaryKey => {listId};
}

/// Device-level display preferences (single row, id 1): [languageTag] (nullable
/// BCP-47 language tag; null follows the phone setting) and [themeMode]
/// (`system`, `light`, or `dark`). Preserved across sign-out and User deletion.
class DevicePreferences extends Table {
  IntColumn get id => integer()();
  TextColumn get languageTag => text().nullable()();
  TextColumn get themeMode => text().withDefault(const Constant('system')).map(const _ThemeModeConverter())();

  @override
  Set<Column> get primaryKey => {id};
}

/// Stores [ThemeMode] by name, falling back unknown values to [ThemeMode.system].
class _ThemeModeConverter extends TypeConverter<ThemeMode, String> {
  const _ThemeModeConverter();

  @override
  ThemeMode fromSql(String fromDb) => switch (fromDb) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  @override
  String toSql(ThemeMode value) => value.name;
}

/// Stores [Role] by its API wire value.
class _RoleConverter extends TypeConverter<Role, String> {
  const _RoleConverter();

  @override
  Role fromSql(String fromDb) => Role.fromJson(fromDb);

  @override
  String toSql(Role value) => value.toJson();
}

/// Stores [MutationType] by its API wire value.
class _MutationTypeConverter extends TypeConverter<MutationType, String> {
  const _MutationTypeConverter();

  @override
  MutationType fromSql(String fromDb) => MutationType.fromJson(fromDb);

  @override
  String toSql(MutationType value) => value.toJson();
}

/// Stores [ItemFields] as their API JSON.
class _ItemFieldsConverter extends TypeConverter<ItemFields, String> {
  const _ItemFieldsConverter();

  @override
  ItemFields fromSql(String fromDb) => ItemFields.fromJson(jsonDecode(fromDb) as Map<String, Object?>);

  @override
  String toSql(ItemFields value) => jsonEncode(value.toJson());
}

/// The signed-in User as cached on the device.
final class CachedUser {
  const CachedUser({required this.authUid, required this.user});

  final String authUid;
  final User user;
}

/// Stores [HealthStatus] by its API wire value.
class _HealthStatusConverter extends TypeConverter<HealthStatus, String> {
  const _HealthStatusConverter();

  @override
  HealthStatus fromSql(String fromDb) => HealthStatus.fromJson(fromDb);

  @override
  String toSql(HealthStatus value) => value.toJson();
}

/// Stores [HealthDatabase] by its API wire value.
class _HealthDatabaseConverter extends TypeConverter<HealthDatabase, String> {
  const _HealthDatabaseConverter();

  @override
  HealthDatabase fromSql(String fromDb) => HealthDatabase.fromJson(fromDb);

  @override
  String toSql(HealthDatabase value) => value.toJson();
}

/// The app's local SQLite database (Drift). Source of truth for display.
///
/// Production opens it with `driftDatabase(name: 'cesta')`; tests pass
/// `NativeDatabase.memory()`.
@DriftDatabase(
  tables: [
    KnownHealth,
    SignedInUser,
    KnownLists,
    KnownListMembers,
    SyncedItems,
    SyncedHistory,
    Outbox,
    SyncCursor,
    PendingDeepLink,
    MadeShareLinks,
    DevicePreferences,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  @override
  int get schemaVersion => 9;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      if (from < 2) await m.createTable(signedInUser);
      if (from < 3) await m.createTable(knownLists);
      if (from < 4) {
        await m.createTable(syncedItems);
        await m.createTable(outbox);
        await m.createTable(syncCursor);
      }
      if (from < 5) {
        await m.createTable(syncedHistory);
        // Pull everything again, so the history of Items cleared before the
        // table existed comes too.
        await delete(syncCursor).go();
      }
      if (from < 6) await m.createTable(pendingDeepLink);
      if (from < 7) await m.createTable(madeShareLinks);
      if (from < 8) {
        await m.createTable(knownListMembers);
        await m.addColumn(syncedItems, syncedItems.addedByFormerMember);
        await m.addColumn(syncedItems, syncedItems.checkedByFormerMember);
      }
      if (from < 9) await m.createTable(devicePreferences);
    },
  );

  Future<DevicePreference?> readDevicePreferences() =>
      (select(devicePreferences)..where((t) => t.id.equals(1))).getSingleOrNull();

  Future<void> saveDevicePreferences({required String? languageTag, required ThemeMode themeMode}) =>
      into(devicePreferences).insertOnConflictUpdate(
        DevicePreferencesCompanion.insert(
          id: const Value(1),
          languageTag: Value(languageTag),
          themeMode: Value(themeMode),
        ),
      );

  /// Keeps [location] as the deep link to open after sign-in, or forgets it when null.
  Future<void> savePendingLink(String? location) => location == null
      ? delete(pendingDeepLink).go()
      : into(pendingDeepLink)
            .insertOnConflictUpdate(PendingDeepLinkCompanion.insert(id: const Value(1), location: location));

  /// Keeps the Share link this phone made for List [listId], in place of any before.
  Future<void> saveMadeShareLink(String listId, {required String url, required DateTime expiresAt}) =>
      into(madeShareLinks)
          .insertOnConflictUpdate(MadeShareLinksCompanion.insert(listId: listId, url: url, expiresAt: expiresAt));

  /// The Share link this phone made for List [listId], if it kept one.
  Future<MadeShareLink?> readMadeShareLink(String listId) =>
      (select(madeShareLinks)..where((t) => t.listId.equals(listId))).getSingleOrNull();

  Future<void> forgetMadeShareLink(String listId) =>
      (delete(madeShareLinks)..where((t) => t.listId.equals(listId))).go();

  Future<String?> readPendingLink() async =>
      (await (select(pendingDeepLink)..where((t) => t.id.equals(1))).getSingleOrNull())?.location;

  Future<void> _deleteSyncedTables() async {
    await delete(madeShareLinks).go();
    await delete(knownListMembers).go();
    await delete(syncedItems).go();
    await delete(syncedHistory).go();
    await delete(outbox).go();
    await delete(syncCursor).go();
  }

  /// Forgets every Item, the Item history, cached Members, pending changes, the
  /// pull cursor and the Share links made here (sign out, or another User
  /// signing in).
  Future<void> clearSyncedData() => transaction(_deleteSyncedTables);

  /// Forgets all local User data in one transaction (account deletion):
  /// signed-in User, cached Lists and Members, Items, Item history, outbox,
  /// pull cursor, Share links, and any pending deep link.
  Future<void> clearAllUserData() => transaction(() async {
    await delete(signedInUser).go();
    await delete(knownLists).go();
    await _deleteSyncedTables();
    await delete(pendingDeepLink).go();
  });

  /// Forgets what is stored locally for List [listId]: the List, its Items,
  /// Item history, cached Members and Share link. Its pending changes are
  /// the outbox's to drop (`ChangeOutbox.dropList`).
  Future<void> forgetListData(String listId) => transaction(() async {
    await (delete(syncedItems)..where((t) => t.listId.equals(listId))).go();
    await (delete(syncedHistory)..where((t) => t.listId.equals(listId))).go();
    await (delete(madeShareLinks)..where((t) => t.listId.equals(listId))).go();
    await forgetKnownList(listId);
  });

  /// Replaces the cached Lists and their Members with [lists] (the server's full answer).
  Future<void> saveKnownLists(List<ListSummary> lists) => transaction(() async {
    await delete(knownLists).go();
    await delete(knownListMembers).go();
    await batch((b) {
      b.insertAll(knownLists, [for (final l in lists) _listRow(l)]);
      b.insertAll(knownListMembers, [
        for (final l in lists)
          for (final m in l.members) _memberRow(l.id, m),
      ]);
    });
  });

  /// Adds or updates one cached List and its Members.
  Future<void> saveKnownList(ListSummary list) => transaction(() async {
    await into(knownLists).insertOnConflictUpdate(_listRow(list));
    await _replaceKnownListMembers(list.id, list.members);
  });

  /// Replaces the cached Members of List [listId] and updates its Member count.
  Future<void> saveKnownListMembers(String listId, List<MemberSummary> members) => transaction(() async {
    await _replaceKnownListMembers(listId, members);
    await (update(
      knownLists,
    )..where((t) => t.id.equals(listId))).write(KnownListsCompanion(memberCount: Value(members.length)));
  });

  /// Removes Member [userId] from the cached Members of List [listId] and
  /// updates its Member count; returns the remaining Members in display order.
  Future<List<MemberSummary>> removeKnownListMember(String listId, String userId) => transaction(() async {
    await (delete(knownListMembers)..where((t) => t.listId.equals(listId) & t.userId.equals(userId))).go();
    final remaining = await readKnownListMembers(listId);
    await (update(
      knownLists,
    )..where((t) => t.id.equals(listId))).write(KnownListsCompanion(memberCount: Value(remaining.length)));
    return remaining;
  });

  /// The cached active Members of List [listId], Owner first then Editors by
  /// joinedAt ascending.
  Future<List<MemberSummary>> readKnownListMembers(String listId) async {
    final rows = await (select(knownListMembers)..where((t) => t.listId.equals(listId))).get();
    return _orderedMembers(rows);
  }

  /// Watches the cached active Members of List [listId], Owner first then
  /// Editors by joinedAt ascending.
  Stream<List<MemberSummary>> watchKnownListMembers(String listId) =>
      (select(knownListMembers)..where((t) => t.listId.equals(listId))).watch().map(_orderedMembers);

  /// Sets the to-buy count of the cached Lists in [toBuy], by List ID.
  Future<void> saveToBuyCounts(Map<String, int> toBuy) => transaction(() async {
    for (final MapEntry(key: id, value: n) in toBuy.entries) {
      await (update(
        knownLists,
      )..where((t) => t.id.equals(id))).write(KnownListsCompanion(uncheckedItemCount: Value(n)));
    }
  });

  Future<void> forgetKnownList(String id) => transaction(() async {
    await _replaceKnownListMembers(id, const []);
    await (delete(knownLists)..where((t) => t.id.equals(id))).go();
  });

  /// Replaces the cached Members of List [listId] with [members] (none forgets them).
  Future<void> _replaceKnownListMembers(String listId, List<MemberSummary> members) async {
    await (delete(knownListMembers)..where((t) => t.listId.equals(listId))).go();
    if (members.isNotEmpty) {
      await batch((b) => b.insertAll(knownListMembers, [for (final m in members) _memberRow(listId, m)]));
    }
  }

  /// One cached List by ID (with its cached Members), or null when not cached.
  Future<ListSummary?> readKnownList(String id) async {
    final row = await (select(knownLists)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    final members = await readKnownListMembers(id);
    return _summary(row, members);
  }

  /// The cached Lists, newest first, with their cached Members.
  Future<List<ListSummary>> readKnownLists() async {
    final rows = await (select(knownLists)..orderBy([(t) => OrderingTerm.desc(t.createdAt)])).get();
    final memberRows = await select(knownListMembers).get();
    final byList = <String, List<KnownListMember>>{};
    for (final m in memberRows) {
      (byList[m.listId] ??= []).add(m);
    }
    return [for (final r in rows) _summary(r, _orderedMembers(byList[r.id] ?? const []))];
  }

  static List<MemberSummary> _orderedMembers(List<KnownListMember> rows) {
    final sorted = [...rows]
      ..sort((a, b) {
        if (a.role != b.role) return a.role == Role.owner ? -1 : 1;
        final byJoin = a.joinedAt.compareTo(b.joinedAt);
        return byJoin != 0 ? byJoin : a.userId.compareTo(b.userId);
      });
    return [
      for (final r in sorted)
        MemberSummary(id: r.userId, displayName: r.displayName, role: r.role, joinedAt: r.joinedAt.toUtc()),
    ];
  }

  static ListSummary _summary(KnownList r, List<MemberSummary> members) => ListSummary(
    id: r.id,
    name: r.name,
    role: r.role,
    uncheckedItemCount: r.uncheckedItemCount,
    memberCount: r.memberCount,
    members: members,
    createdAt: r.createdAt.toUtc(),
  );

  Future<void> clearKnownLists() => transaction(() async {
    await delete(knownListMembers).go();
    await delete(knownLists).go();
  });

  static KnownListsCompanion _listRow(ListSummary l) => KnownListsCompanion.insert(
    id: l.id,
    name: l.name,
    role: l.role,
    uncheckedItemCount: l.uncheckedItemCount,
    memberCount: l.memberCount,
    createdAt: l.createdAt,
  );

  static KnownListMembersCompanion _memberRow(String listId, MemberSummary m) => KnownListMembersCompanion.insert(
    listId: listId,
    userId: m.id,
    displayName: m.displayName,
    role: m.role,
    joinedAt: m.joinedAt,
  );

  Future<void> saveSignedInUser(CachedUser cached) => into(signedInUser).insertOnConflictUpdate(
    SignedInUserCompanion.insert(
      id: const Value(1),
      authUid: cached.authUid,
      userId: cached.user.id,
      email: cached.user.email,
      displayName: cached.user.displayName,
      displayNameConfirmed: cached.user.displayNameConfirmed,
    ),
  );

  Future<CachedUser?> readSignedInUser() async {
    final row = await (select(signedInUser)..where((t) => t.id.equals(1))).getSingleOrNull();
    if (row == null) return null;
    return CachedUser(
      authUid: row.authUid,
      user: User(
        id: row.userId,
        email: row.email,
        displayName: row.displayName,
        displayNameConfirmed: row.displayNameConfirmed,
      ),
    );
  }

  Future<void> clearSignedInUser() => delete(signedInUser).go();

  Future<void> saveKnownHealth(Health health) => into(knownHealth).insertOnConflictUpdate(
    KnownHealthCompanion.insert(id: const Value(1), status: health.status, database: health.database),
  );

  Future<Health?> readKnownHealth() async {
    final row = await (select(knownHealth)..where((t) => t.id.equals(1))).getSingleOrNull();
    return row == null ? null : Health(status: row.status, database: row.database);
  }
}
