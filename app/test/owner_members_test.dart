import 'package:cesta/src/ui/tokens.dart' show CestaColors;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show BoxDecoration, Color, Container, ThemeMode;

import 'harness/harness.dart';

void main() {
  group('03 Lists cards', () {
    testWidgets('shows Member avatars and named subtitles for solo, 2-member, 3-member, and 4+ member Lists', (
      tester,
    ) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui');
      final bia = h.existingUser(email: 'bia@example.com', password: 'x', displayName: 'Bia Lima');

      h.api.addList(ana, name: 'Solo list');
      h.api.addList(ana, name: 'Two people', sharedWith: [rui]);
      h.api.addList(ana, name: 'Three people', sharedWith: [bia, rui]);
      h.api.addList(ana, name: 'Big party', sharedWith: [bia, rui], otherMembers: 2);
      h.api.addList(bia, name: 'Shared with me', sharedWith: [ana]);

      await h.pumpApp();

      expect(find.text('Only you'), findsOneWidget);
      expect(find.text('Shared with Rui'), findsOneWidget);
      expect(find.text('Shared with Bia Lima and Rui'), findsOneWidget);
      expect(find.text('Shared with 4 people'), findsOneWidget);
      expect(find.text('Shared with Bia Lima'), findsOneWidget);

      // Overlapping avatars: initials for Members, and +2 overflow badge for the 5-member List.
      expect(find.text('AS'), findsAtLeastNWidgets(5));
      expect(find.text('R'), findsAtLeastNWidgets(3));
      expect(find.text('BL'), findsAtLeastNWidgets(3));
      expect(find.text('+2'), findsOneWidget);
    });
  });

  group('04 List top bar', () {
    testWidgets('shows overlapping Member avatars with +N overflow; tapping opens Share list for the Owner', (
      tester,
    ) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui');
      final bia = h.existingUser(email: 'bia@example.com', password: 'x', displayName: 'Bia Lima');
      h.api.addList(ana, name: 'Big party', sharedWith: [bia, rui], otherMembers: 2);

      await h.pumpApp();
      await h.openList('Big party');

      expect(find.byTooltip('Members'), findsOneWidget);
      expect(find.byTooltip('Share list'), findsOneWidget);
      expect(find.text('AS'), findsOneWidget);
      expect(find.text('BL'), findsOneWidget);
      expect(find.text('R'), findsOneWidget);
      expect(find.text('+2'), findsOneWidget);

      await h.tap(find.byTooltip('Members'));

      expect(find.text('Share list'), findsOneWidget);
      expect(find.text('5 members'), findsOneWidget);
    });

    testWidgets('shows overlapping Member avatars for an Editor without a Share list button', (tester) async {
      final h = Harness(tester);
      final ana = h.existingUser(email: 'ana@example.com', password: 'x', displayName: 'Ana Souza');
      final bruno = h.signedIn(email: 'bruno@example.com', displayName: 'Bruno Lima');
      h.api.addList(ana, name: 'Weekend feira', sharedWith: [bruno]);

      await h.pumpApp();
      await h.openList('Weekend feira');

      expect(find.byTooltip('Members'), findsOneWidget);
      expect(find.byTooltip('Share list'), findsNothing);
      expect(find.text('AS'), findsOneWidget);
      expect(find.text('BL'), findsOneWidget);
    });
  });

  group('06 Share list', () {
    testWidgets('shows Members with Roles, (you) on self, remove button on Editors only, and Owner delete-only note', (
      tester,
    ) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final bia = h.existingUser(email: 'bia@example.com', password: 'x', displayName: 'Bia Lima');
      final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui');
      h.api.addList(ana, name: 'Weekend feira', sharedWith: [bia, rui]);

      await h.pumpApp();
      await h.openList('Weekend feira');
      await h.openShareList();

      expect(find.text('3 members'), findsOneWidget);
      expect(find.text('Ana Souza (you)'), findsOneWidget);
      expect(find.text('Owner'), findsOneWidget);
      expect(find.text('Bia Lima'), findsOneWidget);
      expect(find.text('Rui'), findsOneWidget);
      expect(find.text('Editor'), findsNWidgets(2));

      // Remove button on Editor rows only, never on Owner.
      expect(find.byTooltip('Remove Ana Souza'), findsNothing);
      expect(find.byTooltip('Remove Bia Lima'), findsOneWidget);
      expect(find.byTooltip('Remove Rui'), findsOneWidget);

      // Owner delete-only note (story 52).
      expect(
        find.text('You own this list, so you can’t leave it. To get rid of it, delete it from Your lists.'),
        findsOneWidget,
      );
    });

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('reserves Banana avatar fill for the Owner and alternates Editor fills in ${mode.name} mode', (
        tester,
      ) async {
        final h = Harness(tester);
        final ana = h.signedIn();
        final bia = h.existingUser(email: 'bia@example.com', password: 'x', displayName: 'Bia Lima');
        final carla = h.existingUser(email: 'carla@example.com', password: 'x', displayName: 'Carla Dias');
        final diego = h.existingUser(email: 'diego@example.com', password: 'x', displayName: 'Diego Rocha');
        final elena = h.existingUser(email: 'elena@example.com', password: 'x', displayName: 'Elena Costa');
        h.api.addList(ana, name: 'Big party', sharedWith: [bia, carla, diego, elena]);

        await h.pumpApp(themeMode: mode);
        await h.openList('Big party');
        await h.openShareList();

        Color fillOf(String initials) {
          final container = tester.widget<Container>(
            find.ancestor(of: find.text(initials), matching: find.byType(Container)).first,
          );
          return (container.decoration! as BoxDecoration).color!;
        }

        final isDark = mode == ThemeMode.dark;
        final ownerFill = isDark ? CestaColors.bananaDark : CestaColors.banana;
        final oddEditorFill = isDark ? CestaColors.folhaDark : CestaColors.tinta;
        final evenEditorFill = isDark ? CestaColors.tintaDark : CestaColors.folha;

        expect(fillOf('AS'), ownerFill);
        expect(fillOf('BL'), oddEditorFill);
        expect(fillOf('CD'), evenEditorFill);
        expect(fillOf('DR'), oddEditorFill);
        expect(fillOf('EC'), evenEditorFill);
      });
    }

    testWidgets('confirming Remove member removes the Editor from Share list, 04 List top bar, and 03 Lists card', (
      tester,
    ) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final bia = h.existingUser(email: 'bia@example.com', password: 'x', displayName: 'Bia Lima');
      final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui');
      h.api.addList(ana, name: 'Weekend feira', sharedWith: [bia, rui]);

      await h.pumpApp();
      await h.openList('Weekend feira');
      await h.openShareList();

      // Dismissing the confirmation sheet keeps Rui on the List.
      await h.tap(find.byTooltip('Remove Rui'));
      expect(find.text('Remove Rui?'), findsOneWidget);
      expect(find.text('Rui will lose access to Weekend feira. Items they added stay on the list.'), findsOneWidget);
      expect(find.text('Remove Rui'), findsOneWidget);

      await h.tap(find.byTooltip('Close').last);
      expect(find.text('Remove Rui?'), findsNothing);
      expect(find.text('Rui'), findsOneWidget);
      expect(h.api.listNamesOf(rui), ['Weekend feira']);

      // Confirming removes Rui immediately across Share list, 04 List, and 03 Lists.
      await h.tap(find.byTooltip('Remove Rui'));
      await h.tap(find.text('Remove Rui'));

      expect(find.text('Remove Rui?'), findsNothing);
      expect(find.text('Rui'), findsNothing);
      expect(find.text('2 members'), findsOneWidget);
      expect(h.api.listNamesOf(rui), isEmpty);

      // Pop back to 04 List: Rui's avatar is gone.
      await h.tap(find.byTooltip('Close'));
      expect(find.text('AS'), findsOneWidget);
      expect(find.text('BL'), findsOneWidget);
      expect(find.text('R'), findsNothing);

      // Pop back to 03 Lists: subtitle updated immediately to "Shared with Bia Lima".
      await h.tap(find.byTooltip('Back'));
      expect(find.text('Shared with Bia Lima'), findsOneWidget);
      expect(find.text('R'), findsNothing);
    });

    testWidgets('removing a Member offline says there is no connection and keeps them on the List', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui');
      h.api.addList(ana, name: 'Weekend feira', sharedWith: [rui]);

      await h.pumpApp();
      await h.openList('Weekend feira');
      await h.openShareList();

      h.goOffline();
      await h.tap(find.byTooltip('Remove Rui'));
      await h.tap(find.text('Remove Rui'));

      expect(find.text("You're offline. Connect to the internet and try again."), findsOneWidget);
      expect(find.text('Rui'), findsOneWidget);
      expect(find.text('2 members'), findsOneWidget);
    });
  });

  group('06d Share list, list full', () {
    testWidgets('shows the full state at the configured limit, keeps Turn off link, and restores sharing on removal', (
      tester,
    ) async {
      final h = Harness(tester);
      h.api.maxMembersPerList = 3;
      final ana = h.signedIn();
      final bia = h.existingUser(email: 'bia@example.com', password: 'x', displayName: 'Bia Lima');
      final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui');
      final listId = h.api.addList(ana, name: 'Weekend feira', sharedWith: [bia, rui]);
      h.api.makeShareLink(listId);

      await h.pumpApp();
      await h.openList('Weekend feira');
      await h.openShareList();

      expect(find.text('This list is full'), findsOneWidget);
      expect(find.text('A list can have up to 3 members. Remove someone to let another person join.'), findsOneWidget);
      expect(find.text('3 of 3 members'), findsOneWidget);
      expect(find.widgetWithText(CesButton, 'Turn on link'), findsNothing);
      expect(find.widgetWithText(CesButton, 'Make a new link'), findsNothing);
      expect(find.text('Turn off link'), findsOneWidget);

      // Owner can still turn off the active link while full.
      await h.tap(find.text('Turn off link'));
      expect(h.api.hasActiveShareLink(listId), isFalse);
      expect(find.text('Turn off link'), findsNothing);
      expect(find.text('This list is full'), findsOneWidget);

      // Removing an Editor drops below the limit and restores sharing immediately.
      await h.tap(find.byTooltip('Remove Rui'));
      await h.tap(find.text('Remove Rui'));

      expect(find.text('This list is full'), findsNothing);
      expect(find.text('2 members'), findsOneWidget);
      expect(find.text('Share Weekend feira'), findsOneWidget);
      expect(find.widgetWithText(CesButton, 'Turn on link'), findsOneWidget);
    });
  });

  group('06d Share list, list full, Members not loaded', () {
    testWidgets('still shows the full state when the Members fail to load, from the last known limit', (tester) async {
      final h = Harness(tester);
      h.api.maxMembersPerList = 3;
      final ana = h.signedIn();
      final bia = h.existingUser(email: 'bia@example.com', password: 'x', displayName: 'Bia Lima');
      final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui');
      final listId = h.api.addList(ana, name: 'Weekend feira', sharedWith: [bia, rui]);
      h.api.makeShareLink(listId);
      await h.pumpApp();
      await h.openList('Weekend feira');
      await h.openShareList();
      expect(find.text('This list is full'), findsOneWidget);
      await h.tap(find.byTooltip('Close'));

      h.api.listMembersRateLimited = true;
      await h.openShareList();

      expect(find.text('This list is full'), findsOneWidget);
      expect(find.text('3 of 3 members'), findsOneWidget);
    });

    testWidgets('shows the full state at the default limit before the server has said its limit', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final listId = h.api.addList(ana, name: 'Weekend feira', otherMembers: 19);
      h.api.makeShareLink(listId);
      h.api.listMembersRateLimited = true;
      await h.pumpApp();
      await h.openList('Weekend feira');
      await h.openShareList();

      expect(find.text('This list is full'), findsOneWidget);
      expect(find.text('20 of 20 members'), findsOneWidget);
    });
  });

  group('localization and accessibility', () {
    testWidgets('all Owner member management flows render in Brazilian Portuguese (pt-BR)', (tester) async {
      final h = Harness(tester);
      h.api.maxMembersPerList = 3;
      final ana = h.signedIn();
      final bia = h.existingUser(email: 'bia@example.com', password: 'x', displayName: 'Bia Lima');
      final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui');

      h.api.addList(ana, name: 'Só minha');
      h.api.addList(ana, name: 'Com Rui', sharedWith: [rui]);
      h.api.addList(ana, name: 'Feira', sharedWith: [bia, rui]);
      h.api.addList(ana, name: 'Churrasco', sharedWith: [bia, rui], otherMembers: 2);

      await h.pumpApp(locale: brazilianPortuguese);

      expect(find.text('Só você'), findsOneWidget);
      expect(find.text('Compartilhada com Rui'), findsOneWidget);
      expect(find.text('Compartilhada com Bia Lima e Rui'), findsOneWidget);
      expect(find.text('Compartilhada com 4 pessoas'), findsOneWidget);

      await h.openList('Feira');
      expect(find.byTooltip('Membros'), findsOneWidget);
      await h.tap(find.byTooltip('Membros'));

      expect(find.text('Esta lista está cheia'), findsOneWidget);
      expect(find.text('Uma lista pode ter até 3 membros. Remova alguém para outra pessoa entrar.'), findsOneWidget);
      expect(find.text('3 de 3 membros'), findsOneWidget);
      expect(find.text('Ana Souza (você)'), findsOneWidget);
      expect(find.text('Dono'), findsOneWidget);
      expect(find.text('Editor'), findsNWidgets(2));
      expect(
        find.text('Você é dono desta lista, então não pode sair dela. Para removê-la, exclua em Suas listas.'),
        findsOneWidget,
      );

      await h.tap(find.byTooltip('Remover Rui'));
      expect(find.text('Remover Rui?'), findsOneWidget);
      expect(find.text('Rui vai perder o acesso a Feira. Os itens que adicionou continuam na lista.'), findsOneWidget);
      await h.tap(find.text('Remover Rui'));

      expect(find.text('Esta lista está cheia'), findsNothing);
      expect(find.text('2 membros'), findsOneWidget);
      expect(find.text('Compartilhar Feira'), findsOneWidget);
      expect(find.widgetWithText(CesButton, 'Ativar link'), findsOneWidget);
    });

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('stays usable in ${mode.name} mode at 200% text scale', (tester) async {
        final h = Harness(tester);
        h.api.maxMembersPerList = 3;
        final ana = h.signedIn(displayName: 'Ana Carolina Souza');
        final bia = h.existingUser(email: 'bia@example.com', password: 'x', displayName: 'Beatriz Oliveira Lima');
        final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui Fernando');
        final listId = h.api.addList(ana, name: 'Weekend feira with the whole family', sharedWith: [bia, rui]);
        h.api.makeShareLink(listId);

        await h.pumpApp(themeMode: mode, textScale: 2.0);
        expect(tester.takeException(), isNull);

        await h.openList('Weekend feira with the whole family');
        expect(tester.takeException(), isNull);

        await h.tap(find.byTooltip('Members'));
        expect(tester.takeException(), isNull);
        expect(find.text('This list is full'), findsOneWidget);

        await tester.scrollUntilVisible(find.byTooltip('Remove Rui Fernando'), 200);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await h.tap(find.byTooltip('Remove Rui Fernando'));
        expect(tester.takeException(), isNull);
        expect(find.text('Remove Rui Fernando?'), findsOneWidget);

        await h.tap(find.text('Remove Rui Fernando'));
        expect(tester.takeException(), isNull);
        expect(find.text('This list is full'), findsNothing);
        await tester.scrollUntilVisible(find.text('2 members'), -200);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('2 members'), findsOneWidget);
      });
    }
  });
}
