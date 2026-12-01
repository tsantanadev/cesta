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

  for (final (shelf, checked) in [('to buy', false), ('In the basket', true)]) {
    testWidgets('pressing add on the exact name of an Item $shelf, in another case and accents, opens it instead', (
      tester,
    ) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final list = h.api.addList(ana, name: 'Feira');
      h.api.addItem(list, name: 'Pão', addedBy: ana, checkedBy: checked ? ana : null);
      await h.pumpApp();
      await h.openList('Feira');
      await h.tap(find.text('Add an item'));

      await h.addTyped('  PAO ');

      expect(find.text('Edit item'), findsOneWidget);
      expect(h.textInField('Name'), 'Pão');
      expect(h.api.itemsToBuy(list), checked ? isEmpty : ['Pão']);
      expect(h.api.itemsInBasket(list), checked ? ['Pão'] : isEmpty);
    });
  }

  testWidgets('pressing add on part of a name on the List still adds a new Item', (tester) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final list = h.api.addList(ana, name: 'Feira');
    h.api.addItem(list, name: 'Tomatoes', addedBy: ana);
    await h.pumpApp();
    await h.openList('Feira');
    await h.tap(find.text('Add an item'));

    await h.addTyped('to');

    expect(find.text('Edit item'), findsNothing);
    expect(h.newestItems(), ['Tomatoes', 'to']);
    expect(h.api.itemsToBuy(list), ['Tomatoes', 'to']);
  });
}
