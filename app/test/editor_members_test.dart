import 'package:cesta/src/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness/harness.dart';

void main() {
  testWidgets(
    'an Editor taps Members avatars on a List to see read-only Members and Roles with no Share or remove controls',
    (tester) async {
      final h = Harness(tester);
      final ana = h.existingUser(email: 'ana@example.com', password: 'x', displayName: 'Ana Souza');
      final bruno = h.signedIn(email: 'bruno@example.com', displayName: 'Bruno Lima');
      final carla = h.existingUser(email: 'carla@example.com', password: 'x', displayName: 'Carla Dias');
      h.api.addList(ana, name: 'Weekend feira', sharedWith: [bruno, carla]);
      await h.pumpApp();
      await h.openList('Weekend feira');

      // Editor never sees Share list on 04 List, only Members avatars.
      expect(find.byTooltip('Share list'), findsNothing);
      await h.tap(find.byTooltip('Members'));

      expect(find.text('Members'), findsOneWidget);
      expect(find.text('Weekend feira · 3 members'), findsOneWidget);
      expect(find.text('Ana Souza'), findsOneWidget);
      expect(find.text('Owner'), findsOneWidget);
      expect(find.text('Bruno Lima (you)'), findsOneWidget);
      expect(find.text('Carla Dias'), findsOneWidget);
      expect(find.text('Editor'), findsNWidgets(2));
      expect(find.text('Leave list'), findsOneWidget);

      // No Owner-only controls: no remove buttons, no Share card, no Turn off link, no rename/delete.
      expect(find.byTooltip(RegExp('Remove')), findsNothing);
      expect(find.text('Share link'), findsNothing);
      expect(find.text('Turn on link'), findsNothing);
      expect(find.text('Turn off link'), findsNothing);
      expect(find.text('Rename'), findsNothing);
      expect(find.text('Delete list'), findsNothing);

      // Closing returns to the List.
      await h.tap(find.byTooltip('Close'));
      expect(find.text('Weekend feira'), findsOneWidget);
    },
  );

  testWidgets('an Editor confirms Leave list to return to Your Lists with local data purged and their Items kept', (
    tester,
  ) async {
    final h = Harness(tester);
    final ana = h.existingUser(email: 'ana@example.com', password: 'x', displayName: 'Ana Souza');
    final bruno = h.signedIn(email: 'bruno@example.com', displayName: 'Bruno Lima');
    final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [bruno]);
    final pharmacy = h.api.addList(bruno, name: 'Pharmacy');
    h.api.addItem(feira, name: 'Bread', addedBy: bruno, checkedBy: bruno);
    h.api.clearCheckedNow(feira, by: bruno);
    h.api.addItem(feira, name: 'Milk', addedBy: bruno);
    h.api.addItem(feira, name: 'Coffee', addedBy: ana, checkedBy: bruno);
    await h.pumpApp();
    await h.openList('Weekend feira');
    expect(await h.itemHistory(feira), hasLength(1));
    await h.tap(find.byTooltip('Members'));

    // Tapping Leave list opens 18b Leave list confirmation sheet; closing cancels.
    await h.tap(find.text('Leave list'));
    expect(find.text('Leave Weekend feira?'), findsOneWidget);
    expect(find.text('You’ll lose access to this list. Items you added stay on it.'), findsOneWidget);
    await h.tap(find.byTooltip('Close').last);
    expect(find.text('Leave Weekend feira?'), findsNothing);
    expect(find.text('Members'), findsOneWidget);
    expect(h.api.listNamesOf(bruno), contains('Weekend feira'));

    // Re-open and confirm Leave list.
    await h.tap(find.text('Leave list'));
    await h.tap(find.text('Leave list').last);

    expect(find.text('Your Lists'), findsOneWidget);
    expect(find.text('Weekend feira'), findsNothing);
    expect(find.text('Pharmacy'), findsOneWidget);

    // Backend dropped Bruno's membership, while Items Bruno added stay on the List.
    expect(h.api.listNamesOf(bruno), ['Pharmacy']);
    expect(h.api.itemsToBuy(feira), ['Milk']);
    expect(h.api.itemsInBasket(feira), ['Coffee']);

    // Local DB data for the left List was completely purged (even offline).
    expect(await tester.runAsync(() => h.db.readKnownList(feira)), isNull);
    expect(await tester.runAsync(() => h.db.readKnownListMembers(feira)), isEmpty);
    expect(
      await tester.runAsync(() => (h.db.select(h.db.syncedItems)..where((t) => t.listId.equals(feira))).get()),
      isEmpty,
    );
    expect(await h.itemHistory(feira), isEmpty);
    expect(
      await tester.runAsync(() => (h.db.select(h.db.outbox)..where((t) => t.listId.equals(feira))).get()),
      isEmpty,
    );

    h.goOffline();
    await h.pumpApp();
    expect(find.text('Your Lists'), findsOneWidget);
    expect(find.text('Weekend feira'), findsNothing);
    expect(find.text('Pharmacy'), findsOneWidget);
    expect(h.api.listNamesOf(bruno), ['Pharmacy']);
    expect(pharmacy, isNotEmpty);
  });

  testWidgets('offline with cached Members shows them, reports offline error on Leave list, and succeeds back online', (
    tester,
  ) async {
    final h = Harness(tester);
    final ana = h.existingUser(email: 'ana@example.com', password: 'x', displayName: 'Ana Souza');
    final bruno = h.signedIn(email: 'bruno@example.com', displayName: 'Bruno Lima');
    h.api.addList(ana, name: 'Weekend feira', sharedWith: [bruno]);
    await h.pumpApp();
    await h.openList('Weekend feira');

    h.goOffline();
    await h.tap(find.byTooltip('Members'));

    // Cached Members are still shown offline.
    expect(find.text('Weekend feira · 2 members'), findsOneWidget);
    expect(find.text('Ana Souza'), findsOneWidget);
    expect(find.text('Bruno Lima (you)'), findsOneWidget);

    // Confirming Leave list while offline shows an error toast and keeps the List.
    await h.tap(find.text('Leave list'));
    await h.tap(find.text('Leave list').last);

    expect(find.text("You're offline. Connect to the internet and try again."), findsOneWidget);
    expect(find.text('Members'), findsOneWidget);
    expect(h.api.listNamesOf(bruno), ['Weekend feira']);

    // Once online, confirming Leave list succeeds and returns to Your Lists.
    await h.goOnline();
    await h.tap(find.text('Leave list'));
    await h.tap(find.text('Leave list').last);

    expect(find.text('Your Lists'), findsOneWidget);
    expect(find.text('Weekend feira'), findsNothing);
  });

  testWidgets('offline with no cached Members shows an error and retries when back online', (tester) async {
    final h = Harness(tester);
    final ana = h.existingUser(email: 'ana@example.com', password: 'x', displayName: 'Ana Souza');
    final bruno = h.signedIn(email: 'bruno@example.com', displayName: 'Bruno Lima');
    await h.pumpApp();
    final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [bruno]);

    // Open Members directly while offline before the List's Members were cached locally.
    h.goOffline();
    await h.pumpApp(initialLocation: Routes.listMembers(feira));

    expect(find.text("You're offline. Connect to the internet and try again."), findsOneWidget);
    expect(find.widgetWithText(CesButton, 'Try again'), findsOneWidget);

    h.api.goOnline();
    h.auth.offline = false;
    await h.tap(find.widgetWithText(CesButton, 'Try again'));

    expect(find.text('Ana Souza'), findsOneWidget);
    expect(find.text('Bruno Lima (you)'), findsOneWidget);
  });

  testWidgets('rate-limited Leave list reports the error and stays on Members', (tester) async {
    final h = Harness(tester);
    final ana = h.existingUser(email: 'ana@example.com', password: 'x', displayName: 'Ana Souza');
    final bruno = h.signedIn(email: 'bruno@example.com', displayName: 'Bruno Lima');
    h.api.addList(ana, name: 'Weekend feira', sharedWith: [bruno]);
    await h.pumpApp();
    await h.openList('Weekend feira');
    await h.tap(find.byTooltip('Members'));

    h.api.rateLimited = true;
    await h.tap(find.text('Leave list'));
    await h.tap(find.text('Leave list').last);

    expect(find.text('Too many attempts. Wait a moment and try again.'), findsOneWidget);
    expect(find.text('Members'), findsOneWidget);
    expect(h.api.listNamesOf(bruno), ['Weekend feira']);
  });

  testWidgets('if the List was already deleted when confirming Leave list, returns cleanly to Your Lists', (
    tester,
  ) async {
    final h = Harness(tester);
    final ana = h.existingUser(email: 'ana@example.com', password: 'x', displayName: 'Ana Souza');
    final bruno = h.signedIn(email: 'bruno@example.com', displayName: 'Bruno Lima');
    final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [bruno]);
    await h.pumpApp();
    await h.openList('Weekend feira');
    await h.tap(find.byTooltip('Members'));

    h.api.deleteListNow(feira);
    await h.tap(find.text('Leave list'));
    await h.tap(find.text('Leave list').last);

    expect(find.text('Your Lists'), findsOneWidget);
    expect(find.text('Weekend feira'), findsNothing);
  });

  testWidgets('Members and Leave list are in Brazilian Portuguese on a Portuguese phone', (tester) async {
    final h = Harness(tester);
    final ana = h.existingUser(email: 'ana@example.com', password: 'x', displayName: 'Ana Souza');
    final bruno = h.signedIn(email: 'bruno@example.com', displayName: 'Bruno Lima');
    h.api.addList(ana, name: 'Feira de sábado', sharedWith: [bruno]);
    await h.pumpApp(locale: brazilianPortuguese);
    await h.openList('Feira de sábado');

    expect(find.byTooltip('Compartilhar lista'), findsNothing);
    await h.tap(find.byTooltip('Membros'));

    expect(find.text('Membros'), findsOneWidget);
    expect(find.text('Feira de sábado · 2 membros'), findsOneWidget);
    expect(find.text('Ana Souza'), findsOneWidget);
    expect(find.text('Dono'), findsOneWidget);
    expect(find.text('Bruno Lima (você)'), findsOneWidget);
    expect(find.text('Editor'), findsOneWidget);
    expect(find.text('Sair da lista'), findsOneWidget);

    await h.tap(find.text('Sair da lista'));
    expect(find.text('Sair de Feira de sábado?'), findsOneWidget);
    expect(find.text('Você vai perder o acesso a esta lista. Os itens que adicionou continuam nela.'), findsOneWidget);

    await h.tap(find.text('Sair da lista').last);
    expect(find.text('Suas listas'), findsOneWidget);
    expect(find.text('Feira de sábado'), findsNothing);
  });

  for (final themeMode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('Members and Leave list stay usable in ${themeMode.name} mode at 200% text scale', (tester) async {
      final h = Harness(tester);
      final ana = h.existingUser(email: 'ana@example.com', password: 'x', displayName: 'Ana Carolina Souza');
      final bruno = h.signedIn(email: 'bruno@example.com', displayName: 'Bruno Henrique Lima');
      final carla = h.existingUser(email: 'carla@example.com', password: 'x', displayName: 'Carla Dias');
      final diego = h.existingUser(email: 'diego@example.com', password: 'x', displayName: 'Diego Rocha');
      final elena = h.existingUser(email: 'elena@example.com', password: 'x', displayName: 'Elena Costa');
      h.api.addList(
        ana,
        name: 'Weekend organic market list for the whole house',
        sharedWith: [bruno, carla, diego, elena],
      );
      await h.pumpApp(themeMode: themeMode, textScale: 2);
      await h.openList('Weekend organic market list for the whole house');
      expect(tester.takeException(), isNull);
      expect(find.text('+2'), findsOneWidget);

      await h.tap(find.byTooltip('Members'));
      expect(tester.takeException(), isNull);
      expect(find.text('Weekend organic market list for the whole house · 5 members'), findsOneWidget);
      expect(find.text('Bruno Henrique Lima (you)'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Leave list'), 200, scrollable: find.byType(Scrollable).first);
      await h.tap(find.text('Leave list'));
      expect(tester.takeException(), isNull);
      expect(find.text('Leave Weekend organic market list for the whole house?'), findsOneWidget);

      await h.tap(find.text('Leave list').last);
      expect(tester.takeException(), isNull);
      expect(find.text('Your Lists'), findsOneWidget);
      expect(find.text('Weekend organic market list for the whole house'), findsNothing);
    });
  }
}
