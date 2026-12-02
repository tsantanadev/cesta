import 'package:cesta/src/api/generated/cesta_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness/harness.dart';

void main() {
  testWidgets('pressing add puts the name on the List, last in the newest row, and clears the field without a Toast', (
    tester,
  ) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final list = h.api.addList(ana, name: 'Weekend feira');
    h.api.addItem(list, name: 'Coffee', addedBy: ana);
    await h.pumpApp();
    await h.openList('Weekend feira');
    await h.tap(find.text('Add an item'));
    expect(h.newestItems(), ['Coffee']);

    await h.addTyped('Tomatoes');

    expect(h.newestItems(), ['Coffee', 'Tomatoes']);
    expect(h.searchText, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Edit item'), findsNothing);
    expect(find.text('New item'), findsNothing);
    expect(h.api.itemsToBuy(list), ['Coffee', 'Tomatoes']);

    await h.tap(find.text('Done'));
    expect(h.tags(), ['Coffee', 'Tomatoes']);
  });

  testWidgets('the newest row shows only the three newest Items to buy, newest last, leaving out the basket', (
    tester,
  ) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final list = h.api.addList(ana, name: 'Weekend feira');
    h.api.addItem(list, name: 'Coffee', addedBy: ana);
    h.api.addItem(list, name: 'Rice', addedBy: ana);
    h.api.addItem(list, name: 'Beans', addedBy: ana, quantity: '2');
    h.api.addItem(list, name: 'Milk', addedBy: ana, checkedBy: ana);
    await h.pumpApp();
    await h.openList('Weekend feira');
    await h.tap(find.text('Add an item'));
    expect(h.newestItems(), ['Coffee', 'Rice', '2 Beans']);

    await h.addTyped('Bread');

    expect(h.newestItems(), ['Rice', '2 Beans', 'Bread']);
  });

  testWidgets('adding to an empty List, the row says there is nothing to buy yet', (tester) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    h.api.addList(ana, name: 'Weekend feira');
    await h.pumpApp();
    await h.openList('Weekend feira');

    await h.tap(find.text('Add an item'));

    expect(h.newestItems(), isEmpty);
    expect(find.semantics.byLabel('Nothing to buy yet'), findsOne);

    await h.addTyped('Bread');

    expect(h.newestItems(), ['Bread']);
    expect(find.semantics.byLabel('Nothing to buy yet'), findsNothing);
  });

  testWidgets('the search field stays in the same place as the List and sheet content change', (tester) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final list = h.api.addList(ana, name: 'Weekend feira');
    h.api.addItem(list, name: 'Milk', addedBy: ana, checkedBy: ana);
    await h.pumpApp();
    await h.openList('Weekend feira');
    await h.tap(find.text('Clear checked'));
    await h.tap(find.text('Add an item'));

    double fieldTop() => tester.getTopLeft(find.byType(CesSearchField)).dy;
    final initial = fieldTop();

    // Exhausting Bought before and moving the List from empty to populated.
    await h.tapInMatchesOrBoughtBefore('Milk');
    expect(fieldTop(), initial);

    // Typing shows "Add … as a new item" below the field.
    await h.search('Tomatoes');
    expect(fieldTop(), initial);

    // Submitting clears "Add … as a new item" and adds to the newest row.
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(fieldTop(), initial);
  });

  testWidgets('pressing add on the exact name of an Item to buy, in another case and accents, opens it instead', (
    tester,
  ) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final list = h.api.addList(ana, name: 'Feira');
    h.api.addItem(list, name: 'Pão', addedBy: ana);
    await h.pumpApp();
    await h.openList('Feira');
    await h.addTyped('  PAO ');

    expect(find.text('Edit item'), findsOneWidget);
    expect(h.textInField('Name'), 'Pão');
    expect(h.api.itemsToBuy(list), ['Pão']);
  });

  testWidgets('pressing add on the exact name of an Item In the basket puts it back to buy, newest in the row', (
    tester,
  ) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final list = h.api.addList(ana, name: 'Feira');
    h.api.addItem(list, name: 'Pão', addedBy: ana, quantity: '2', checkedBy: ana);
    for (final name in ['Rice', 'Beans', 'Milk']) {
      h.api.addItem(list, name: name, addedBy: ana);
    }
    await h.pumpApp();
    await h.openList('Feira');
    await h.addTyped('  PAO ');

    expect(find.text('Edit item'), findsNothing);
    expect(h.newestItems(), ['Beans', 'Milk', '2 Pão']);
    expect(h.searchText, isEmpty);
    expect(h.api.itemsToBuy(list), ['Pão', 'Rice', 'Beans', 'Milk']);
    expect(h.api.itemsInBasket(list), isEmpty);
  });

  testWidgets('tapping an Item In the basket under Matches puts it back to buy, keeping its details', (tester) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final list = h.api.addList(ana, name: 'Feira');
    h.api.addItem(list, name: 'Pãozinho', addedBy: ana, quantity: '6', checkedBy: ana);
    h.api.addItem(list, name: 'Rice', addedBy: ana);
    await h.pumpApp();
    await h.openList('Feira');
    await h.tap(find.text('Add an item'));
    await h.search('pao');

    await h.tapInMatchesOrBoughtBefore('Pãozinho');

    expect(find.text('Edit item'), findsNothing);
    expect(h.newestItems(), ['Rice', '6 Pãozinho']);
    expect(h.searchText, isEmpty);
    expect(h.api.itemsToBuy(list), ['Pãozinho', 'Rice']);
    expect(h.api.itemsInBasket(list), isEmpty);

    await h.tap(find.text('Done'));
    expect(h.tags(), ['6 Pãozinho', 'Rice']);
    expect(h.basketRows(), isEmpty);
  });

  testWidgets('pressing add on part of a name on the List still adds a new Item', (tester) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final list = h.api.addList(ana, name: 'Feira');
    h.api.addItem(list, name: 'Tomatoes', addedBy: ana);
    await h.pumpApp();
    await h.openList('Feira');
    await h.addTyped('to');

    expect(find.text('Edit item'), findsNothing);
    expect(h.newestItems(), ['Tomatoes', 'to']);
    expect(h.api.itemsToBuy(list), ['Tomatoes', 'to']);
  });

  testWidgets('offline, Items added show in the newest row at once and sync after reconnecting', (tester) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final list = h.api.addList(ana, name: 'Weekend feira');
    await h.pumpApp();
    await h.openList('Weekend feira');
    h.goOffline();
    await h.addTyped('Tomatoes');
    await h.addTyped('Bread');

    expect(h.newestItems(), ['Tomatoes', 'Bread']);
    expect(h.api.itemsToBuy(list), isEmpty);
    await h.tap(find.text('Done'));
    expect(find.text('Offline · 2 changes waiting to sync'), findsOneWidget);

    await h.goOnline();

    expect(h.api.itemsToBuy(list), ['Tomatoes', 'Bread']);
  });

  testWidgets('an Item another Member added shows in the newest row once it arrives', (tester) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui');
    final list = h.api.addList(ana, name: 'Weekend feira', sharedWith: [rui]);
    await h.pumpApp();
    await h.openList('Weekend feira');
    await h.tap(find.text('Add an item'));

    h.api.addItem(list, name: 'Milk', addedBy: rui);
    await h.addTyped('Bread'); // syncing it brings Rui's Item too

    expect(h.newestItems(), ['Milk', 'Bread']);
  });

  testWidgets('an add the server refuses leaves the newest row, with a message', (tester) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final list = h.api.addList(ana, name: 'Weekend feira');
    h.api.addItem(list, name: 'Coffee', addedBy: ana);
    await h.pumpApp();
    await h.openList('Weekend feira');
    await h.tap(find.text('Add an item'));
    h.api.rejectMutations = ApiErrorCode.listNotFound;

    await h.addTyped('Bread');

    expect(h.newestItems(), ['Coffee']);
    expect(find.text('Couldn’t save “Bread”. The list is no longer available.'), findsOneWidget);
  });

  testWidgets('pressing add on a full List shows the limit sheet', (tester) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final list = h.api.addList(ana, name: 'Weekend feira');
    h.api.addItem(list, name: 'Coffee', addedBy: ana);
    h.api.itemLimit = 1; // filled up from another phone meanwhile
    await h.pumpApp();
    await h.openList('Weekend feira');
    await h.addTyped('Bread');

    expect(find.text('This list is full'), findsOneWidget);
    await h.tap(find.byTooltip('Close'));
    expect(h.newestItems(), ['Coffee']);
    expect(h.api.itemsToBuy(list), ['Coffee']);
  });

  testWidgets('Add items reads in Portuguese', (tester) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    h.api.addList(ana, name: 'Feira');
    await h.pumpApp(locale: brazilianPortuguese);
    await h.openList('Feira');

    await h.tap(find.text('Adicionar um item'));

    expect(find.semantics.byLabel('Nada para comprar ainda'), findsOne);
    expect(find.descendant(of: find.byType(CesSearchField), matching: find.text('Adicionar um item')), findsOne);
    expect(find.text('Concluir'), findsOneWidget);

    await h.addTyped('Leite');

    expect(h.newestItems(), ['Leite']);
    expect(find.semantics.byHint('Abrir'), findsOne);
  });

  testWidgets('a new Item swings into the row and, once settled, opens when tapped', (tester) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    h.api.addList(ana, name: 'Weekend feira');
    await h.pumpApp();
    await h.openList('Weekend feira');
    await h.tap(find.text('Add an item'));

    await h.search('Tomatoes');
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100)); // mid-swing
    await tester.pumpAndSettle();

    expect(h.newestItems(), ['Tomatoes']);
    await h.tapNewest('Tomatoes');
    expect(find.text('Edit item'), findsOneWidget);
  });

  testWidgets('swiping the sheet down closes Add items and shows the whole List', (tester) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    h.api.addList(ana, name: 'Weekend feira');
    await h.pumpApp();
    await h.openList('Weekend feira');
    await h.addTyped('Tomatoes');

    await tester.fling(find.text('Done'), const Offset(0, 500), 2000);
    await tester.pumpAndSettle();

    expect(find.byType(CesSearchField), findsNothing);
    expect(h.tags(), ['Tomatoes']);
    await h.tap(find.text('Add an item')); // and it opens again
    expect(h.newestItems(), ['Tomatoes']);
  });

  testWidgets('pressing add on a name that is too long says so and adds nothing', (tester) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final list = h.api.addList(ana, name: 'Weekend feira');
    await h.pumpApp();
    await h.openList('Weekend feira');
    final tooLong = 'a' * 81;

    await h.addTyped(tooLong);

    expect(find.text('Use 80 characters or fewer.'), findsOneWidget);
    expect(h.searchText, tooLong);
    expect(h.newestItems(), isEmpty);
    expect(h.api.itemsToBuy(list), isEmpty);

    await h.addTyped('a' * 80);

    expect(find.text('Use 80 characters or fewer.'), findsNothing);
    expect(h.newestItems(), ['a' * 80]);
  });

  testWidgets('once the List is known to be full, pressing add shows the limit sheet and adds nothing', (tester) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final list = h.api.addList(ana, name: 'Weekend feira');
    h.api.addItem(list, name: 'Coffee', addedBy: ana);
    h.api.itemLimit = 1;
    await h.pumpApp();
    await h.openList('Weekend feira');
    await h.addTyped('Bread'); // the server says the List holds 1
    await h.tap(find.byTooltip('Close'));
    h.goOffline();

    await h.addTyped('Rice');

    expect(find.text('This list is full'), findsOneWidget);
    await h.tap(find.byTooltip('Close'));
    expect(h.newestItems(), ['Coffee']);
    await h.tap(find.text('Done'));
    expect(find.text('Offline'), findsOneWidget); // nothing waiting to sync
  });

  testWidgets('with reduced motion, an added Item shows in the row at once, with nothing left moving', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final h = Harness(tester);
    final ana = h.signedIn();
    h.api.addList(ana, name: 'Weekend feira');
    await h.pumpApp();
    await h.openList('Weekend feira');

    await h.addTyped('Tomatoes');
    expect(h.newestItems(), ['Tomatoes']);
    await h.tapNewest('Tomatoes');
    expect(find.text('Edit item'), findsOneWidget);
  });
}
