import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness/harness.dart';

void main() {
  group('Account screen', () {
    testWidgets('opens from the Your Lists avatar and shows User details, utility links, and account actions', (
      tester,
    ) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      h.api.addList(ana, name: 'Groceries');
      await h.pumpApp();

      await h.tap(find.byTooltip('Account'));

      expect(find.text('Account'), findsOneWidget);
      expect(find.text('Display name'), findsOneWidget);
      expect(find.text('Ana Souza'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Recently deleted'), findsOneWidget);
      expect(find.text('Privacy policy'), findsOneWidget);
      expect(find.text('Server status'), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);
      expect(find.text('Delete account'), findsOneWidget);

      // Back returns to Your Lists.
      await h.tap(find.byTooltip('Back'));
      expect(find.text('Your Lists'), findsOneWidget);
    });

    testWidgets('Recently deleted refreshes Lists on return after restoring a List', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      h.api.addList(ana, name: 'Weekend feira', deletedAgo: const Duration(days: 2));
      await h.pumpApp();
      expect(find.text('Weekend feira'), findsNothing);

      await h.tap(find.byTooltip('Account'));
      await h.tap(find.text('Recently deleted'));
      await h.tap(find.widgetWithText(CesButton, 'Restore'));
      await h.tap(find.byTooltip('Back')); // back to Account
      await h.tap(find.byTooltip('Back')); // back to Your Lists

      expect(find.text('Weekend feira'), findsOneWidget);
    });
  });

  group('Privacy policy', () {
    testWidgets('is readable in-app in English, including offline', (tester) async {
      final h = Harness(tester)..signedIn();
      await h.pumpApp();
      h.goOffline();

      await h.openAccount();
      await h.tap(find.text('Privacy policy'));

      expect(find.text('Privacy policy'), findsOneWidget);
      expect(find.text('Updated November 2026'), findsOneWidget);
      expect(find.text('What we collect'), findsOneWidget);
      expect(find.text('How we use it'), findsOneWidget);
      expect(find.text('Where your data lives'), findsOneWidget);
      expect(find.textContaining('São Paulo'), findsOneWidget);
      expect(find.textContaining('United States'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Your rights (LGPD)'), 200);
      expect(find.text('Deleting your account'), findsOneWidget);
      expect(find.text('Your rights (LGPD)'), findsOneWidget);
      expect(find.textContaining('privacy@cesta.tsantana.dev'), findsOneWidget);

      await h.tap(find.byTooltip('Back'));
      expect(find.text('Account'), findsOneWidget);
    });

    testWidgets('is readable in-app in Brazilian Portuguese, including offline', (tester) async {
      final h = Harness(tester)..signedIn();
      await h.pumpApp(locale: brazilianPortuguese);
      h.goOffline();

      await h.openAccount(locale: brazilianPortuguese);
      await h.tap(find.text('Política de privacidade'));

      expect(find.text('Política de privacidade'), findsOneWidget);
      expect(find.text('Atualizada em novembro de 2026'), findsOneWidget);
      expect(find.text('O que coletamos'), findsOneWidget);
      expect(find.text('Como usamos seus dados'), findsOneWidget);
      expect(find.text('Onde seus dados ficam'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Seus direitos (LGPD)'), 200);
      expect(find.text('Exclusão de conta'), findsOneWidget);
      expect(find.text('Seus direitos (LGPD)'), findsOneWidget);
      expect(find.textContaining('privacy@cesta.tsantana.dev'), findsOneWidget);
    });
  });

  group('Delete account', () {
    testWidgets(
      'lists every owned List with sharing summary, omits Editor Lists, and cancelling leaves the account intact',
      (tester) async {
        final h = Harness(tester);
        final ana = h.signedIn();
        final bruno = h.existingUser(email: 'bruno@example.com', password: 'x', displayName: 'Bruno');
        final carla = h.existingUser(email: 'carla@example.com', password: 'x', displayName: 'Carla');
        final diego = h.existingUser(email: 'diego@example.com', password: 'x', displayName: 'Diego');
        h.api.addList(ana, name: 'Pharmacy');
        h.api.addList(ana, name: 'Weekend feira', sharedWith: [bruno]);
        h.api.addList(ana, name: 'BBQ', sharedWith: [bruno, carla, diego]);
        h.api.addList(bruno, name: "Bruno's list", sharedWith: [ana]);
        await h.pumpApp();

        await h.openAccount();
        await h.tap(find.text('Delete account'));

        expect(find.text('Delete your account?'), findsOneWidget);
        expect(
          find.text(
            'Your account and personal data will be deleted permanently. '
            'Items you added to other people’s lists will stay as “former member”.',
          ),
          findsOneWidget,
        );
        expect(find.text('These lists will be deleted for everyone:'), findsOneWidget);
        expect(find.text('Pharmacy'), findsOneWidget);
        expect(find.text('Only you'), findsOneWidget);
        expect(find.text('Weekend feira'), findsOneWidget);
        expect(find.text('Shared with Bruno'), findsOneWidget);
        expect(find.text('BBQ'), findsOneWidget);
        expect(find.text('Shared with 3 people'), findsOneWidget);
        expect(find.text("Bruno's list"), findsNothing);

        // Cancelling keeps the account and Lists intact.
        await h.tap(find.byTooltip('Close'));
        expect(find.text('Delete your account?'), findsNothing);
        expect(find.text('Account'), findsOneWidget);
        expect(h.api.userFor('ana@example.com'), isNotNull);

        await h.tap(find.byTooltip('Back'));
        expect(find.text('Pharmacy'), findsOneWidget);
        expect(find.text("Bruno's list"), findsOneWidget);
      },
    );

    testWidgets('confirming deletes the account, wipes local data, and returns to Welcome', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final feira = h.api.addList(ana, name: 'Weekend feira');
      h.api.addItem(feira, name: 'Coffee', addedBy: ana);
      await h.pumpApp();

      await h.openAccount();
      await h.tap(find.text('Delete account'));
      expect(find.text('Delete your account?'), findsOneWidget);

      await h.tap(find.text('Delete account').last);

      expect(find.text('Delete your account?'), findsNothing);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(h.auth.current, isNull);
      expect(h.api.userFor('ana@example.com'), isNull);
      await tester.runAsync(() async {
        expect(await h.db.readSignedInUser(), isNull);
        expect(await h.db.readKnownLists(), isEmpty);
        expect(await h.db.select(h.db.syncedItems).get(), isEmpty);
      });

      h.goOffline();
      await h.pumpApp();
      expect(find.text('Continue with Google'), findsOneWidget);
    });

    testWidgets('omits the owned-Lists warning card when the User owns zero Lists and completes deletion', (
      tester,
    ) async {
      final h = Harness(tester);
      final bruno = h.existingUser(email: 'bruno@example.com', password: 'x', displayName: 'Bruno');
      final ana = h.signedIn();
      // Ana is only an Editor on Bruno's list; she owns zero Lists.
      h.api.addList(bruno, name: "Bruno's list", sharedWith: [ana]);
      await h.pumpApp();

      await h.openAccount();
      await h.tap(find.text('Delete account'));

      expect(find.text('Delete your account?'), findsOneWidget);
      expect(find.text('These lists will be deleted for everyone:'), findsNothing);
      expect(find.text("Bruno's list"), findsNothing);

      await h.tap(find.text('Delete account').last);

      expect(find.text('Delete your account?'), findsNothing);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(h.api.userFor('ana@example.com'), isNull);
    });

    testWidgets('scrolls cleanly when the User owns many Lists', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      for (var i = 1; i <= 12; i++) {
        h.api.addList(ana, name: 'List $i');
      }
      await h.pumpApp();

      await h.openAccount();
      await h.tap(find.text('Delete account'));

      expect(tester.takeException(), isNull);
      expect(find.text('List 1'), findsOneWidget);
      await h.tap(find.text('Delete account').last);
      expect(find.text('Continue with Google'), findsOneWidget);
    });

    testWidgets('ignores double-taps while deletion is in flight', (tester) async {
      final h = Harness(tester);
      h.signedIn();
      await h.pumpApp();

      await h.openAccount();
      await h.tap(find.text('Delete account'));

      final gate = Completer<void>();
      h.api.slowDeleteMe = gate;

      await tester.tap(find.text('Delete account').last);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Second tap while busy must not trigger a second DELETE /api/me call.
      await tester.tap(find.text('Delete account').last);
      await tester.pump();
      expect(h.api.deleteMeCalls, 1);

      h.api.slowDeleteMe = null;
      gate.complete();
      await tester.pumpAndSettle();

      expect(find.text('Continue with Google'), findsOneWidget);
      expect(h.api.deleteMeCalls, 1);
    });

    testWidgets('offline error keeps sheet open without signing out and lets the User retry', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      h.api.addList(ana, name: 'Weekend feira');
      await h.pumpApp();

      await h.openAccount();
      h.goOffline();
      await h.tap(find.text('Delete account'));
      await h.tap(find.text('Delete account').last);

      expect(find.text('Delete your account?'), findsOneWidget);
      expect(find.text("You're offline. Connect to the internet and try again."), findsOneWidget);
      expect(h.api.userFor('ana@example.com'), isNotNull);

      await h.goOnline();
      await h.tap(find.text('Delete account').last);

      expect(find.text('Delete your account?'), findsNothing);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(h.api.userFor('ana@example.com'), isNull);
    });

    for (final (status, expectedMessage) in [
      (429, 'Too many attempts. Wait a moment and try again.'),
      (401, 'Your session expired. Sign in again to delete your account.'),
      (500, 'Something went wrong. Try again.'),
    ]) {
      testWidgets('HTTP $status displays inline error and lets the User retry', (tester) async {
        final h = Harness(tester)..signedIn();
        await h.pumpApp();

        await h.openAccount();
        h.api.deleteMeStatus = status;
        await h.tap(find.text('Delete account'));
        await h.tap(find.text('Delete account').last);

        expect(find.text('Delete your account?'), findsOneWidget);
        expect(find.text(expectedMessage), findsOneWidget);
        expect(h.api.userFor('ana@example.com'), isNotNull);

        h.api.deleteMeStatus = null;
        await h.tap(find.text('Delete account').last);

        expect(find.text('Continue with Google'), findsOneWidget);
      });
    }
  });

  group('Localization, dark mode, and accessibility', () {
    testWidgets('Account, Delete account sheet, and Privacy policy work in dark mode at 3.0x text scale in pt-BR', (
      tester,
    ) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final bruno = h.existingUser(email: 'bruno@example.com', password: 'x', displayName: 'Bruno');
      h.api.addList(ana, name: 'Feira da semana', sharedWith: [bruno]);
      await h.pumpApp(
        locale: brazilianPortuguese,
        themeMode: ThemeMode.dark,
        textScale: 3.0,
        screen: const Size(360, 640),
      );

      await h.openAccount(locale: brazilianPortuguese);
      expect(tester.takeException(), isNull);
      expect(find.text('Conta'), findsOneWidget);
      expect(find.text('Nome de exibição'), findsOneWidget);
      expect(find.text('Ana Souza'), findsOneWidget);
      expect(find.text('Editar'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Excluídas recentemente'), 200);
      expect(find.text('Excluídas recentemente'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Política de privacidade'), 200);
      expect(find.text('Política de privacidade'), findsOneWidget);
      await h.tap(find.text('Política de privacidade'));
      expect(tester.takeException(), isNull);
      expect(find.text('Atualizada em novembro de 2026'), findsOneWidget);
      await h.tap(find.byTooltip('Voltar'));

      await tester.scrollUntilVisible(find.text('Status do servidor'), 200);
      expect(find.text('Status do servidor'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Sair'), 200);
      expect(find.text('Sair'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Excluir conta'), 200);
      expect(find.text('Excluir conta'), findsOneWidget);

      // Delete account sheet in dark mode at 3.0x text scale.
      await h.tap(find.text('Excluir conta'));
      expect(tester.takeException(), isNull);
      expect(find.text('Excluir sua conta?'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Feira da semana'), 200, scrollable: find.byType(Scrollable).last);
      expect(find.text('Estas listas serão excluídas para todos:'), findsOneWidget);
      expect(find.text('Feira da semana'), findsOneWidget);
      expect(find.text('Compartilhada com Bruno'), findsOneWidget);
    });
  });
}
