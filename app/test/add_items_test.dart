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
}
