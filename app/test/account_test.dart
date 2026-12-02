import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:cesta/src/account/preferences_controller.dart';
import 'package:cesta/src/app.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness/harness.dart';

Brightness _activeBrightness(WidgetTester tester) => Theme.of(tester.element(find.byType(Scaffold))).brightness;

List<String> _selectedLabels() => [
  for (final n in find.semantics.byPredicate((n) => n.flagsCollection.isSelected == Tristate.isTrue).evaluate())
    n.label,
];

List<String> _unselectedLabels() => [
  for (final n in find.semantics.byPredicate((n) => n.flagsCollection.isSelected == Tristate.isFalse).evaluate())
    n.label,
];

void main() {
  group('Account screen', () {
    testWidgets('opens from the Your Lists avatar and renders sections in order without Server status', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      h.api.addList(ana, name: 'Groceries');
      await h.pumpApp();

      await h.tap(find.byTooltip('Account'));

      expect(find.text('Account'), findsOneWidget);
      expect(find.text('Display name'), findsOneWidget);
      expect(find.text('Ana Souza'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Language'), findsOneWidget);
      expect(find.text('Theme'), findsOneWidget);
      expect(find.text('Recently deleted'), findsOneWidget);
      expect(find.text('Privacy policy'), findsOneWidget);
      expect(find.text('Server status'), findsNothing);
      expect(find.text('Sign out'), findsOneWidget);
      expect(find.text('Delete account'), findsOneWidget);

      final orderedLabels = [
        'Display name',
        'Language',
        'Theme',
        'Recently deleted',
        'Privacy policy',
        'Sign out',
        'Delete account',
      ];
      final ys = [for (final label in orderedLabels) tester.getTopLeft(find.text(label)).dy];
      for (var i = 1; i < ys.length; i++) {
        expect(
          ys[i],
          greaterThan(ys[i - 1]),
          reason: '${orderedLabels[i]} should appear below ${orderedLabels[i - 1]}',
        );
      }

      // Back returns to Your Lists.
      await h.tap(find.byTooltip('Back'));
      expect(find.text('Your Lists'), findsOneWidget);
    });

    testWidgets('editing display name from Account returns to Account with updated name, and falls back to Lists', (
      tester,
    ) async {
      final h = Harness(tester)..signedIn();
      await h.pumpApp();

      await h.openAccount();
      await h.tap(find.text('Edit'));
      await tester.enterText(field('Display name'), 'Aninha');
      await h.tap(find.widgetWithText(CesButton, 'Save'));

      expect(find.text('Account'), findsOneWidget);
      expect(find.text('Aninha'), findsOneWidget);

      // Opened directly without a back stack, saving falls back to Your Lists.
      await h.pumpApp(initialLocation: '/me/name');
      await tester.enterText(field('Display name'), 'Ana Maria');
      await h.tap(find.widgetWithText(CesButton, 'Save'));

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

  group('Language preference', () {
    testWidgets('defaults to Phone setting, exposes disambiguated button semantics, and switches live offline', (
      tester,
    ) async {
      final h = Harness(tester)..signedIn();
      await h.pumpApp();
      h.goOffline();

      await h.openAccount();
      expect(find.text('Language'), findsOneWidget);
      expect(find.text('Phone setting'), findsNWidgets(2));

      // Screen readers announce both section ("Language") and value ("Phone setting") as a button,
      // disambiguating it from the "Phone setting" Theme swatch.
      final languageButton = find.semantics.byLabel('Language, Phone setting');
      expect(languageButton, findsOneWidget);
      expect(languageButton.evaluate().single.flagsCollection.isButton, isTrue);

      // Open Language sheet: Phone setting is localized and selected; languages are in native names.
      await h.tap(find.text('Phone setting').first);
      final sheet = find.byType(BottomSheet);
      expect(sheet, findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('Language')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('Phone setting')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('English')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('Português')), findsOneWidget);
      expect(_selectedLabels(), ['Phone setting']);
      expect(_unselectedLabels(), ['English', 'Português']);

      // Selecting Português closes the sheet and immediately switches UI copy offline.
      await h.tap(find.descendant(of: sheet, matching: find.text('Português')));
      expect(sheet, findsNothing);
      expect(find.text('Conta'), findsOneWidget);
      expect(find.text('Idioma'), findsOneWidget);
      expect(find.text('Português'), findsOneWidget);
      expect(find.text('Excluídas recentemente'), findsOneWidget);
      final portugueseButton = find.semantics.byLabel('Idioma, Português');
      expect(portugueseButton, findsOneWidget);
      expect(portugueseButton.evaluate().single.flagsCollection.isButton, isTrue);

      // Re-opening the sheet shows localized Padrão do celular, native names, and Português selected.
      await h.tap(find.text('Português'));
      expect(find.descendant(of: sheet, matching: find.text('Idioma')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('Padrão do celular')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('English')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('Português')), findsOneWidget);
      expect(_selectedLabels(), ['Português']);
      expect(_unselectedLabels(), ['Padrão do celular', 'English']);
    });

    testWidgets('selecting Phone setting returns to following the device locale, and open sheet updates live', (
      tester,
    ) async {
      final h = Harness(tester)..signedIn();
      await h.pumpApp(locale: brazilianPortuguese);

      await h.openAccount(locale: brazilianPortuguese);
      expect(find.text('Idioma'), findsOneWidget);
      expect(find.text('Padrão do celular'), findsAtLeastNWidgets(1));

      // Switch to English on a pt-BR phone.
      await h.tap(find.text('Padrão do celular').first);
      await h.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('English')));
      expect(find.text('Account'), findsOneWidget);
      expect(find.text('English'), findsOneWidget);

      // Switch back to Phone setting: follows the pt-BR device locale again.
      await h.tap(find.text('English'));
      await h.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('Phone setting')));
      expect(find.text('Conta'), findsOneWidget);
      expect(find.text('Padrão do celular'), findsAtLeastNWidgets(1));

      // If the device locale changes while the Language sheet is open, title, close tooltip, and Phone setting update.
      await h.tap(find.text('Padrão do celular').first);
      final sheet = find.byType(BottomSheet);
      expect(find.descendant(of: sheet, matching: find.text('Idioma')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.byTooltip('Fechar')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('Padrão do celular')), findsOneWidget);

      tester.platformDispatcher.localesTestValue = [english];
      await tester.pumpAndSettle();
      expect(find.descendant(of: sheet, matching: find.text('Language')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.byTooltip('Close')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('Phone setting')), findsOneWidget);
    });
  });

  group('Theme preference', () {
    testWidgets('defaults to Phone setting and switches brightness live offline with selected semantics', (
      tester,
    ) async {
      final h = Harness(tester)..signedIn();
      await h.pumpApp();
      h.goOffline();

      await h.openAccount();
      expect(find.text('Theme'), findsOneWidget);
      expect(find.text('Light'), findsOneWidget);
      expect(find.text('Dark'), findsOneWidget);
      expect(_activeBrightness(tester), Brightness.light);
      expect(_selectedLabels(), ['Phone setting']);
      expect(_unselectedLabels(), ['Light', 'Dark']);

      await h.tap(find.text('Dark'));
      expect(_activeBrightness(tester), Brightness.dark);
      expect(_selectedLabels(), ['Dark']);
      expect(_unselectedLabels(), ['Phone setting', 'Light']);

      await h.tap(find.text('Light'));
      expect(_activeBrightness(tester), Brightness.light);
      expect(_selectedLabels(), ['Light']);
      expect(_unselectedLabels(), ['Phone setting', 'Dark']);
    });

    testWidgets('selecting Phone setting returns to following the device brightness', (tester) async {
      final h = Harness(tester)..signedIn();
      await h.pumpApp(themeMode: ThemeMode.dark);

      await h.openAccount();
      expect(_activeBrightness(tester), Brightness.dark);
      expect(_selectedLabels(), ['Phone setting']);

      await h.tap(find.text('Light'));
      expect(_activeBrightness(tester), Brightness.light);
      expect(_selectedLabels(), ['Light']);

      // Language row is first "Phone setting", Theme swatch is last.
      await h.tap(find.text('Phone setting').last);
      expect(_activeBrightness(tester), Brightness.dark);
      expect(_selectedLabels(), ['Phone setting']);
    });
  });

  group('Preferences persistence and lifecycle', () {
    Locale activeLocale(WidgetTester tester) => Localizations.localeOf(tester.element(find.byType(Scaffold)));

    Future<void> choosePortugueseAndDark(Harness h) async {
      await h.openAccount();
      await h.tap(find.text('Phone setting').first);
      await h.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('Português')));
      await h.tap(find.text('Escuro'));
    }

    testWidgets('persists across app restart and renders the very first frame in saved Language and Theme', (
      tester,
    ) async {
      final h = Harness(tester)..signedIn();
      await h.pumpApp();
      await choosePortugueseAndDark(h);

      // Simulate restarting the app on an English, Light-mode phone: inspect the very first frame!
      await h.pumpApp(settle: false);
      expect(activeLocale(tester).languageCode, 'pt');
      expect(_activeBrightness(tester), Brightness.dark);

      await tester.pumpAndSettle();
      expect(find.text('Suas listas'), findsOneWidget);
      expect(_activeBrightness(tester), Brightness.dark);

      await h.openAccount(locale: brazilianPortuguese);
      expect(find.text('Português'), findsOneWidget);
      expect(_selectedLabels(), ['Escuro']);
    });

    testWidgets('preserves saved Language and Theme across sign-out', (tester) async {
      final h = Harness(tester)..signedIn();
      await h.pumpApp();
      await choosePortugueseAndDark(h);

      await h.tap(find.text('Sair'));
      expect(find.text('Continuar com Google'), findsOneWidget);
      expect(_activeBrightness(tester), Brightness.dark);

      await h.pumpApp();
      expect(find.text('Continuar com Google'), findsOneWidget);
      expect(_activeBrightness(tester), Brightness.dark);
    });

    testWidgets('preserves saved Language and Theme across User deletion while wiping User data', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final feira = h.api.addList(ana, name: 'Feira');
      h.api.addItem(feira, name: 'Café', addedBy: ana);
      await h.pumpApp();
      await choosePortugueseAndDark(h);

      await h.tap(find.text('Excluir conta'));
      await h.tap(find.text('Excluir conta').last);

      expect(find.text('Continuar com Google'), findsOneWidget);
      expect(_activeBrightness(tester), Brightness.dark);
      await tester.runAsync(() async {
        expect(await h.db.readSignedInUser(), isNull);
        expect(await h.db.readKnownLists(), isEmpty);
        expect(await h.db.select(h.db.syncedItems).get(), isEmpty);
      });

      await h.pumpApp();
      expect(find.text('Continuar com Google'), findsOneWidget);
      expect(_activeBrightness(tester), Brightness.dark);
    });

    testWidgets('unknown stored locale tag or theme mode gracefully falls back to Phone setting', (tester) async {
      final h = Harness(tester)..signedIn();
      await h.pumpApp();
      await choosePortugueseAndDark(h);

      // Simulate an older app version having saved values that are no longer supported.
      await tester.runAsync(
        () => h.db.customStatement("UPDATE device_preferences SET language_tag = 'fr', theme_mode = 'sepia'"),
      );

      await h.pumpApp();
      expect(find.text('Your Lists'), findsOneWidget);
      expect(_activeBrightness(tester), Brightness.light);

      await h.openAccount();
      expect(find.text('Phone setting'), findsNWidgets(2));
    });

    testWidgets('explicit locale and themeMode constructor overrides on CestaApp still take precedence', (
      tester,
    ) async {
      final h = Harness(tester)..signedIn();
      await h.pumpApp();
      await choosePortugueseAndDark(h);

      await tester.pumpWidget(const SizedBox.shrink());
      final prefs = (await tester.runAsync(() => PreferencesController.load(h.db)))!;
      addTearDown(prefs.dispose);
      await tester.pumpWidget(
        CestaApp(
          api: h.api,
          auth: h.auth,
          database: h.db,
          network: h.api.network,
          preferences: prefs,
          locale: english,
          themeMode: ThemeMode.light,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Your Lists'), findsOneWidget);
      expect(_activeBrightness(tester), Brightness.light);

      // Constructing CestaApp synchronously without pre-loaded preferences defaults cleanly to Phone setting.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(CestaApp(api: h.api, auth: h.auth, database: h.db, network: h.api.network));
      await tester.pumpAndSettle();

      expect(find.text('Your Lists'), findsOneWidget);
      expect(_activeBrightness(tester), Brightness.light);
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

      // Language row and Language picker sheet at 3.0x text scale on 360x640.
      await tester.scrollUntilVisible(find.text('Idioma'), 200);
      expect(find.text('Idioma'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Padrão do celular').first, 200);
      await h.tap(find.text('Padrão do celular').first);
      expect(tester.takeException(), isNull);
      final languageSheet = find.byType(BottomSheet);
      expect(languageSheet, findsOneWidget);
      expect(find.descendant(of: languageSheet, matching: find.text('Padrão do celular')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.descendant(of: languageSheet, matching: find.text('Português')),
        120,
        scrollable: find.descendant(of: languageSheet, matching: find.byType(Scrollable)),
      );
      expect(tester.takeException(), isNull);
      await h.tap(find.descendant(of: languageSheet, matching: find.text('Português')));
      expect(tester.takeException(), isNull);
      expect(languageSheet, findsNothing);

      // Theme swatches at 3.0x text scale on 360x640.
      await tester.scrollUntilVisible(find.text('Tema'), 200);
      expect(find.text('Tema'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Escuro'), 200);
      await h.tap(find.text('Escuro'));
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(find.text('Excluídas recentemente'), 200);
      expect(find.text('Excluídas recentemente'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Política de privacidade'), 200);
      expect(find.text('Política de privacidade'), findsOneWidget);
      await h.tap(find.text('Política de privacidade'));
      expect(tester.takeException(), isNull);
      expect(find.text('Atualizada em novembro de 2026'), findsOneWidget);
      await h.tap(find.byTooltip('Voltar'));

      expect(find.text('Status do servidor'), findsNothing);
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
