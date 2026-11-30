import 'package:cesta/src/db/app_database.dart';
import 'package:cesta/src/lists/lists_controller.dart';
import 'package:cesta/src/members/members.dart';
import 'package:cesta/src/session/session_controller.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness/harness.dart';

void main() {
  testWidgets(
    'an Editor removed while offline sees pending changes discarded, returns to Your Lists, and sees the removed toast',
    (tester) async {
      final h = Harness(tester);
      final ana = h.existingUser(email: 'ana@example.com', password: 'x', displayName: 'Ana Souza');
      final bruno = h.signedIn(email: 'bruno@example.com', displayName: 'Bruno Lima');
      final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [bruno]);
      h.api.addItem(feira, name: 'Coffee', addedBy: ana);
      await h.pumpApp();
      await h.openList('Weekend feira');

      h.goOffline();
      await h.addNewItem('Milk', listName: 'Weekend feira');
      await h.tap(find.text('Done'));
      await h.tapTag('Coffee');
      expect(find.text('Offline · 2 changes waiting to sync'), findsOneWidget);

      h.api.removeMemberNow(feira, bruno);
      await h.goOnline();

      expect(find.text('Your Lists'), findsOneWidget);
      expect(find.text('Weekend feira'), findsNothing);
      expect(find.text('You were removed from “Weekend feira”.'), findsOneWidget);
      expect(find.textContaining('Couldn’t save'), findsNothing);
      expect(h.api.itemsToBuy(feira), ['Coffee']);
      expect(h.api.itemsInBasket(feira), isEmpty);

      // Restarting offline confirms the List and its local data were purged.
      h.goOffline();
      await h.pumpApp();
      expect(find.text('Your Lists'), findsOneWidget);
      expect(find.text('Weekend feira'), findsNothing);
    },
  );

  testWidgets('in Portuguese, removal from a child route (Add items) returns to Suas listas with the pt toast', (
    tester,
  ) async {
    final h = Harness(tester);
    final ana = h.existingUser(email: 'ana@example.com', password: 'x', displayName: 'Ana Souza');
    final bruno = h.signedIn(email: 'bruno@example.com', displayName: 'Bruno Lima');
    final feira = h.api.addList(ana, name: 'Feira', sharedWith: [bruno]);
    h.api.addItem(feira, name: 'Café', addedBy: ana);
    await h.pumpApp(locale: brazilianPortuguese);
    await h.openList('Feira');
    await h.tap(find.text('Adicionar um item'));

    h.goOffline();
    await h.search('Leite');
    await h.tap(find.text('Adicionar “Leite” como novo item'));
    await h.tap(find.widgetWithText(CesButton, 'Adicionar a Feira'));

    h.api.removeMemberNow(feira, bruno);
    await h.goOnline();

    expect(find.text('Suas listas'), findsOneWidget);
    expect(find.text('Feira'), findsNothing);
    expect(find.text('Você foi removido de “Feira”.'), findsOneWidget);
    expect(find.textContaining('Não foi possível salvar'), findsNothing);
  });

  testWidgets('a removed tombstone on pull (without local changes) dismisses open sheets, returns home, and toasts', (
    tester,
  ) async {
    final h = Harness(tester);
    final ana = h.existingUser(email: 'ana@example.com', password: 'x', displayName: 'Ana Souza');
    final bruno = h.signedIn(email: 'bruno@example.com', displayName: 'Bruno Lima');
    final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [bruno]);
    h.api.addItem(feira, name: 'Coffee', addedBy: ana);
    await h.pumpApp();
    await h.openList('Weekend feira');
    await h.openItem('Coffee');
    expect(find.text('Edit item'), findsOneWidget);

    h.goOffline();
    h.api.removeMemberNow(feira, bruno);
    await h.goOnline();

    expect(find.text('Edit item'), findsNothing);
    expect(find.text('Your Lists'), findsOneWidget);
    expect(find.text('Weekend feira'), findsNothing);
    expect(find.text('You were removed from “Weekend feira”.'), findsOneWidget);
  });

  testWidgets('a left tombstone on pull drops the List silently and returns to Your Lists without a removed toast', (
    tester,
  ) async {
    final h = Harness(tester);
    final ana = h.existingUser(email: 'ana@example.com', password: 'x', displayName: 'Ana Souza');
    final bruno = h.signedIn(email: 'bruno@example.com', displayName: 'Bruno Lima');
    final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [bruno]);
    h.api.addItem(feira, name: 'Coffee', addedBy: ana);
    await h.pumpApp();
    await h.openList('Weekend feira');

    h.goOffline();
    h.api.leaveListNow(feira, bruno);
    await h.goOnline();

    expect(find.text('Your Lists'), findsOneWidget);
    expect(find.text('Weekend feira'), findsNothing);
    expect(find.textContaining('You were removed'), findsNothing);
  });

  testWidgets('a deleted tombstone on pull drops the List and returns to Your Lists without a removed toast', (
    tester,
  ) async {
    final h = Harness(tester);
    final ana = h.existingUser(email: 'ana@example.com', password: 'x', displayName: 'Ana Souza');
    final bruno = h.signedIn(email: 'bruno@example.com', displayName: 'Bruno Lima');
    final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [bruno]);
    h.api.addItem(feira, name: 'Coffee', addedBy: ana);
    await h.pumpApp();
    await h.openList('Weekend feira');

    h.goOffline();
    h.api.deleteListNow(feira);
    await h.goOnline();

    expect(find.text('Your Lists'), findsOneWidget);
    expect(find.text('Weekend feira'), findsNothing);
    expect(find.textContaining('You were removed'), findsNothing);
  });

  testWidgets('being removed from one List while viewing another keeps the other List open and syncs its changes', (
    tester,
  ) async {
    final h = Harness(tester);
    final ana = h.existingUser(email: 'ana@example.com', password: 'x', displayName: 'Ana Souza');
    final bruno = h.signedIn(email: 'bruno@example.com', displayName: 'Bruno Lima');
    final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [bruno]);
    final pharmacy = h.api.addList(bruno, name: 'Pharmacy');
    h.api.addItem(feira, name: 'Coffee', addedBy: ana);
    h.api.addItem(pharmacy, name: 'Plasters', addedBy: bruno);
    await h.pumpApp();

    h.goOffline();
    await h.openList('Weekend feira');
    await h.tapTag('Coffee');
    await h.tap(find.byTooltip('Back'));
    await h.openList('Pharmacy');
    await h.tapTag('Plasters');

    h.api.removeMemberNow(feira, bruno);
    await h.goOnline();

    expect(find.text('Pharmacy'), findsOneWidget);
    expect(find.text('You were removed from “Weekend feira”.'), findsOneWidget);
    expect(h.api.itemsInBasket(pharmacy), ['Plasters']);
    expect(h.api.itemsInBasket(feira), isEmpty);

    await h.tap(find.byTooltip('Back'));
    expect(find.text('Pharmacy'), findsOneWidget);
    expect(find.text('Weekend feira'), findsNothing);
  });

  testWidgets('Items added or checked by a Member who left stay on the List and show former member', (tester) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui');
    final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [rui]);
    h.api.addItem(feira, name: 'Bread', addedBy: rui);
    h.api.addItem(feira, name: 'Coffee', addedBy: rui, checkedBy: rui);
    h.api.addItem(feira, name: 'Milk', addedBy: ana, checkedBy: rui);
    // Rui leaves before Ana pulls the List's Items.
    h.api.leaveListNow(feira, rui);
    await h.pumpApp();
    await h.openList('Weekend feira');

    expect(h.tags(), ['Bread']);
    expect(h.basketRows(), [('Coffee', 'Former member'), ('Milk', 'Former member')]);

    await h.openItem('Bread');
    expect(find.text('Added by former member'), findsOneWidget);
    await h.tap(find.byTooltip('Close'));

    await tester.longPress(find.widgetWithText(CesCheckedItem, 'Coffee'));
    await tester.pumpAndSettle();
    expect(find.text('Added by former member'), findsOneWidget);
    expect(find.text('Checked by former member'), findsOneWidget);
    await h.tap(find.byTooltip('Close'));

    await tester.longPress(find.widgetWithText(CesCheckedItem, 'Milk'));
    await tester.pumpAndSettle();
    expect(find.text('Added by you'), findsOneWidget);
    expect(find.text('Checked by former member'), findsOneWidget);
    await h.tap(find.byTooltip('Close'));

    // Also via Matches on Add items.
    await h.tap(find.text('Add an item'));
    await h.search('Bread');
    await h.tap(find.widgetWithText(CesItemTile, 'Bread'));
    expect(find.text('Added by former member'), findsOneWidget);
  });

  testWidgets('former member labels show in Portuguese (ex-membro)', (tester) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui');
    final feira = h.api.addList(ana, name: 'Feira', sharedWith: [rui]);
    h.api.addItem(feira, name: 'Café', addedBy: rui, checkedBy: rui);
    h.api.removeMemberNow(feira, rui);
    await h.pumpApp(locale: brazilianPortuguese);
    await h.openList('Feira');

    expect(h.basketRows(), [('Café', 'Ex-membro')]);

    await tester.longPress(find.widgetWithText(CesCheckedItem, 'Café'));
    await tester.pumpAndSettle();
    expect(find.text('Adicionado por ex-membro'), findsOneWidget);
    expect(find.text('Marcado por ex-membro'), findsOneWidget);
  });

  testWidgets('previously synced Items switch to former member once local KnownListMembers drops that Member', (
    tester,
  ) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui');
    final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [rui]);
    h.api.addItem(feira, name: 'Coffee', addedBy: rui, checkedBy: rui);
    await h.pumpApp();
    await h.openList('Weekend feira');

    expect(h.basketRows(), [('Coffee', 'Rui')]);
    await tester.longPress(find.widgetWithText(CesCheckedItem, 'Coffee'));
    await tester.pumpAndSettle();
    expect(find.text('Added by Rui'), findsOneWidget);
    expect(find.text('Checked by Rui'), findsOneWidget);
    await h.tap(find.byTooltip('Close'));

    // Rui leaves without touching Coffee; pulling down refreshes KnownListMembers.
    h.api.leaveListNow(feira, rui);
    await tester.fling(find.text('Weekend feira'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(h.basketRows(), [('Coffee', 'Former member')]);
    await tester.longPress(find.widgetWithText(CesCheckedItem, 'Coffee'));
    await tester.pumpAndSettle();
    expect(find.text('Added by former member'), findsOneWidget);
    expect(find.text('Checked by former member'), findsOneWidget);
    await h.tap(find.byTooltip('Close'));

    // Also survives an offline restart using cached KnownListMembers.
    h.goOffline();
    await h.pumpApp();
    await h.openList('Weekend feira');
    expect(h.basketRows(), [('Coffee', 'Former member')]);
  });

  testWidgets('restarting reloads KnownListMembers from ListSummary.members and updates former member labels', (
    tester,
  ) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui');
    final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [rui]);
    h.api.addItem(feira, name: 'Coffee', addedBy: rui, checkedBy: rui);
    await h.pumpApp();
    await h.openList('Weekend feira');
    expect(h.basketRows(), [('Coffee', 'Rui')]);

    // Rui leaves without touching Coffee; restarting fetches ListSummary.members.
    h.api.leaveListNow(feira, rui);
    await h.pumpApp();
    await h.openList('Weekend feira');

    expect(h.basketRows(), [('Coffee', 'Former member')]);
  });

  testWidgets('signing out clears cached KnownListMembers', (tester) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui');
    final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [rui]);
    await h.pumpApp();
    expect(await tester.runAsync(() => h.db.readKnownListMembers(feira)), hasLength(2));

    await h.signOut();

    expect(await tester.runAsync(() => h.db.readKnownListMembers(feira)), isEmpty);
  });

  test('Members controller loads, removes an Editor, and leaves a List with full local cleanup', () async {
    final auth = FakeAuthGateway();
    final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    final api = FakeApiClient(auth: auth);
    addTearDown(api.close);
    addTearDown(db.close);

    final ana = auth.addIdentity(email: 'ana@example.com', password: 'password123', name: 'Ana Souza', signedIn: true);
    api.addUser(ana, displayName: 'Ana Souza');
    final rui = auth.addIdentity(email: 'rui@example.com', password: 'password123', name: 'Rui');
    api.addUser(rui, displayName: 'Rui');
    final bia = auth.addIdentity(email: 'bia@example.com', password: 'password123', name: 'Bia Lima');
    api.addUser(bia, displayName: 'Bia Lima');
    final feira = api.addList(ana, name: 'Weekend feira', sharedWith: [rui, bia]);
    await db.saveMadeShareLink(
      feira,
      url: FakeApiClient.shareLinkUrl('tok'),
      expiresAt: DateTime.now().toUtc().add(const Duration(days: 7)),
    );

    final session = SessionController(auth: auth, api: api, db: db);
    final lists = ListsController(api: api, db: db, session: session);
    final members = Members(api: api, db: db, lists: lists);
    addTearDown(() {
      lists.dispose();
      session.dispose();
    });

    await lists.refresh();
    final loaded = await members.load(feira);
    expect(loaded, isA<MembersDone<ListMembers>>());
    final listMembers = (loaded as MembersDone<ListMembers>).value;
    expect(listMembers.members.map((m) => m.displayName), ['Ana Souza', 'Rui', 'Bia Lima']);
    expect(listMembers.maxMembers, 20);

    // Owner cannot leave or remove themselves.
    expect(await members.leave(feira), isA<MembersOwnerCannotLeave>());
    expect(await members.remove(feira, listMembers.members.first.id), isA<MembersCannotRemoveOwner>());

    // Owner removes Rui -> DB cache and ListsController update immediately.
    final ruiId = listMembers.members[1].id;
    expect(await members.remove(feira, ruiId), isA<MembersDone<void>>());
    expect((await members.readCached(feira)).map((m) => m.displayName), ['Ana Souza', 'Bia Lima']);
    expect(lists.lists.single.memberCount, 2);
    expect(lists.lists.single.members.map((m) => m.displayName), ['Ana Souza', 'Bia Lima']);

    // Switch to Bia (Editor) and test leaving cleans up every local table for the List.
    await auth.signOut();
    await auth.signInWithEmail(email: 'bia@example.com', password: 'password123');
    await lists.refresh();
    expect(await db.readKnownList(feira), isNotNull);
    expect(await members.leave(feira), isA<MembersDone<void>>());
    expect(lists.lists, isEmpty);
    expect(await db.readKnownList(feira), isNull);
    expect(await db.readKnownListMembers(feira), isEmpty);
    expect(await (db.select(db.syncedItems)..where((t) => t.listId.equals(feira))).get(), isEmpty);
    expect(await (db.select(db.syncedHistory)..where((t) => t.listId.equals(feira))).get(), isEmpty);
    expect(await (db.select(db.outbox)..where((t) => t.listId.equals(feira))).get(), isEmpty);
    expect(await db.readMadeShareLink(feira), isNull);
  });
}
