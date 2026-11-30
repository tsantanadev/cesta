import 'dart:async';

import 'package:cesta/src/routes.dart';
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

  testWidgets('leaving on another phone with changes waiting here drops the List silently, without a removed toast', (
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
    await h.tapTag('Coffee');
    expect(find.text('Offline · 1 change waiting to sync'), findsOneWidget);

    h.api.leaveListNow(feira, bruno);
    await h.goOnline();

    expect(find.text('Your Lists'), findsOneWidget);
    expect(find.text('Weekend feira'), findsNothing);
    expect(find.textContaining('You were removed'), findsNothing);
    expect(find.textContaining('Couldn’t save'), findsNothing);
    expect(h.api.itemsToBuy(feira), ['Coffee']);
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

  testWidgets('Items already on this phone switch to former member when their author leaves', (tester) async {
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

    // Rui leaves without touching Coffee; the server sends Coffee again on the next pull.
    h.api.leaveListNow(feira, rui);
    await tester.fling(find.text('Weekend feira'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(h.basketRows(), [('Coffee', 'Former member')]);
    await tester.longPress(find.widgetWithText(CesCheckedItem, 'Coffee'));
    await tester.pumpAndSettle();
    expect(find.text('Added by former member'), findsOneWidget);
    expect(find.text('Checked by former member'), findsOneWidget);
    await h.tap(find.byTooltip('Close'));

    // Also survives an offline restart.
    h.goOffline();
    await h.pumpApp();
    await h.openList('Weekend feira');
    expect(h.basketRows(), [('Coffee', 'Former member')]);
  });

  testWidgets('an Editor who joined since the Members were cached shows by name, not as a former member', (
    tester,
  ) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui');
    final carla = h.existingUser(email: 'carla@example.com', password: 'x', displayName: 'Carla');
    final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [rui]);
    h.api.addItem(feira, name: 'Coffee', addedBy: ana);
    await h.pumpApp();
    await h.openList('Weekend feira');

    // While Ana is offline, Carla joins on her phone and checks Coffee; the
    // sync on reconnecting brings it, without reloading the Members.
    h.goOffline();
    h.api.joinListNow(feira, carla);
    h.api.checkItemNow('Coffee', by: carla);
    await h.goOnline();

    expect(h.basketRows(), [('Coffee', 'Carla')]);
    await tester.longPress(find.widgetWithText(CesCheckedItem, 'Coffee'));
    await tester.pumpAndSettle();
    expect(find.text('Checked by Carla'), findsOneWidget);
  });

  testWidgets('Items already on this phone show former member after a restart once their author left', (tester) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui');
    final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [rui]);
    h.api.addItem(feira, name: 'Coffee', addedBy: rui, checkedBy: rui);
    await h.pumpApp();
    await h.openList('Weekend feira');
    expect(h.basketRows(), [('Coffee', 'Rui')]);

    // Rui leaves without touching Coffee; the sync on restarting sends Coffee again.
    h.api.leaveListNow(feira, rui);
    await h.pumpApp();
    await h.openList('Weekend feira');

    expect(h.basketRows(), [('Coffee', 'Former member')]);
  });

  testWidgets('still shows the generic removed toast when GET /api/lists races ahead of sync pull', (tester) async {
    final h = Harness(tester);
    final ana = h.existingUser(email: 'ana@example.com', password: 'x', displayName: 'Ana Souza');
    final bruno = h.signedIn(email: 'bruno@example.com', displayName: 'Bruno Lima');
    final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [bruno]);
    h.api.addItem(feira, name: 'Coffee', addedBy: ana);
    await h.pumpApp();
    expect(find.text('Weekend feira'), findsOneWidget);

    // Ana removes Bruno; on restart, GET /api/lists finishes before sync pull
    // and drops Weekend feira from KnownLists before the removed tombstone lands.
    h.api.removeMemberNow(feira, bruno);
    final pullGate = Completer<void>();
    h.api.slowSync = pullGate;
    await h.pumpApp();
    expect(find.text('Weekend feira'), findsNothing);

    h.api.slowSync = null;
    pullGate.complete();
    await tester.pumpAndSettle();

    expect(find.text('You were removed from a list.'), findsOneWidget);
  });

  testWidgets('signing out clears cached Members so the next User offline does not see them', (tester) async {
    final h = Harness(tester);
    final ana = h.existingUser(
      email: 'ana@example.com',
      password: 'password123',
      displayName: 'Ana Souza',
      signedIn: true,
    );
    final rui = h.existingUser(email: 'rui@example.com', password: 'password123', displayName: 'Rui');
    h.existingUser(email: 'bia@example.com', password: 'password123', displayName: 'Bia Lima');
    final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [rui]);
    await h.pumpApp();

    await h.signOut();
    await h.signInWithEmail('bia@example.com', 'password123');
    h.goOffline();
    await h.pumpApp(initialLocation: Routes.listMembers(feira));

    expect(find.text('Ana Souza'), findsNothing);
    expect(find.text('Rui'), findsNothing);
    expect(find.text("You're offline. Connect to the internet and try again."), findsOneWidget);
  });
}
