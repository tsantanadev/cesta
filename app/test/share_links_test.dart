import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:qr_flutter/qr_flutter.dart';

import 'harness/harness.dart';

/// How Share list writes the day a link made now stops working.
String expiryDay({String locale = 'en'}) {
  final day = DateTime.now().add(const Duration(days: 7));
  return locale == 'pt' ? DateFormat("d 'de' MMMM", 'pt').format(day) : DateFormat('d MMMM', 'en').format(day);
}

final turnOnLink = find.widgetWithText(CesButton, 'Turn on link');
final shareLink = find.widgetWithText(CesButton, 'Share link');
final join = find.widgetWithText(CesButton, 'Join');

void main() {
  group('Share list', () {
    testWidgets('with no link, the Owner turns one on and sees its QR code and expiry', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final listId = h.api.addList(
        ana,
        name: 'Weekend feira',
        sharedWith: [h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui')],
      );
      await h.pumpApp();
      await h.openList('Weekend feira');
      await h.openShareList();

      expect(find.text('Share Weekend feira'), findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);
      expect(find.text('Turn off link'), findsNothing);
      expect(find.text('2 members'), findsOneWidget);

      await h.tap(turnOnLink);

      expect(h.api.hasActiveShareLink(listId), isTrue);
      expect(find.text('Scan to join Weekend feira'), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.textContaining('The link stops working on ${expiryDay()}.'), findsOneWidget);
      expect(find.text('Turn off link'), findsOneWidget);
    });

    testWidgets('Share link hands the link to the share sheet', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      h.api.addList(ana, name: 'Weekend feira');
      await h.pumpApp();
      await h.openList('Weekend feira');
      await h.openShareList();
      await h.tap(turnOnLink);

      await h.tap(shareLink);

      expect(h.shared, [FakeApiClient.shareLinkUrl('share-token-1')]);
    });

    testWidgets('the phone that made the link shows it again, even after a restart', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      h.api.addList(ana, name: 'Weekend feira');
      await h.pumpApp();
      await h.openList('Weekend feira');
      await h.openShareList();
      await h.tap(turnOnLink);

      await h.pumpApp();
      await h.openList('Weekend feira');
      await h.openShareList();

      expect(find.byType(QrImageView), findsOneWidget);
      await h.tap(shareLink);
      expect(h.shared, [FakeApiClient.shareLinkUrl('share-token-1')]);
    });

    testWidgets('turning the link off goes back to Turn on link', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final listId = h.api.addList(ana, name: 'Weekend feira');
      await h.pumpApp();
      await h.openList('Weekend feira');
      await h.openShareList();
      await h.tap(turnOnLink);

      await h.tap(find.text('Turn off link'));

      expect(h.api.hasActiveShareLink(listId), isFalse);
      expect(turnOnLink, findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);
    });

    testWidgets('a link made on another phone can be replaced by a new one', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final listId = h.api.addList(ana, name: 'Weekend feira');
      final old = h.api.makeShareLink(listId);
      await h.pumpApp();
      await h.openList('Weekend feira');
      await h.openShareList();

      expect(find.text('A link is on until ${expiryDay()}'), findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);
      expect(find.text('Turn off link'), findsOneWidget);

      await h.tap(find.widgetWithText(CesButton, 'Make a new link'));

      expect(find.byType(QrImageView), findsOneWidget);
      await h.tap(shareLink);
      expect(h.shared.single, isNot(FakeApiClient.shareLinkUrl(old)));
    });

    testWidgets('a link that stopped working on the server is no longer shown', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      h.api.addList(ana, name: 'Weekend feira');
      await h.pumpApp();
      await h.openList('Weekend feira');
      await h.openShareList();
      await h.tap(turnOnLink);
      h.api.stopShareLink('share-token-1', ShareLinkStop.expired);

      await h.pumpApp();
      await h.openList('Weekend feira');
      await h.openShareList();

      expect(turnOnLink, findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);
    });

    testWidgets('offline, Share list says so', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      h.api.addList(ana, name: 'Weekend feira');
      await h.pumpApp();
      await h.openList('Weekend feira');
      h.api.goOffline();

      await h.openShareList();

      expect(find.text("You're offline. Connect to the internet and try again."), findsOneWidget);
      h.api.goOnline();
      await h.tap(find.widgetWithText(CesButton, 'Try again'));
      expect(turnOnLink, findsOneWidget);
    });

    testWidgets('an Editor has no Share list', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      h.api.addListSharedWith(ana, name: 'Weekend feira');
      await h.pumpApp();
      await h.openList('Weekend feira');

      expect(find.byTooltip('Share list'), findsNothing);
    });

    testWidgets('is in Brazilian Portuguese on a Portuguese phone', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      h.api.addList(ana, name: 'Feira de sábado');
      await h.pumpApp(locale: brazilianPortuguese);
      await h.openList('Feira de sábado');
      await h.tap(find.byTooltip('Compartilhar lista'));

      await h.tap(find.widgetWithText(CesButton, 'Ativar link'));

      expect(find.text('Escaneie para entrar em Feira de sábado'), findsOneWidget);
      expect(find.textContaining('O link para de funcionar em ${expiryDay(locale: 'pt')}.'), findsOneWidget);
    });
  });

  group('a Share link', () {
    /// Bia owns a List named Barbecue and made a Share link to it; returns its URL.
    String biaSharesBarbecue(Harness h, {int otherMembers = 0}) {
      final bia = h.existingUser(email: 'bia@example.com', password: 'x', displayName: 'Bia Lima');
      final listId = h.api.addList(bia, name: 'Barbecue', otherMembers: otherMembers);
      return FakeApiClient.shareLinkUrl(h.api.makeShareLink(listId));
    }

    testWidgets('shows who shared which List, and Join makes the User an Editor of it', (tester) async {
      final h = Harness(tester);
      final link = biaSharesBarbecue(h);
      final ana = h.signedIn();
      await h.pumpApp();

      await h.openLink(link);

      expect(find.text('Join a list'), findsOneWidget);
      expect(find.text('Bia Lima shared Barbecue with you'), findsOneWidget);
      expect(h.api.listNamesOf(ana), isEmpty, reason: 'opening the link alone joins nothing');

      await h.tap(join);

      expect(h.api.listNamesOf(ana), ['Barbecue']);
      expect(find.text('You joined Barbecue'), findsOneWidget);
      await h.tap(find.byTooltip('Back'));
      expect(find.text('Barbecue'), findsOneWidget, reason: 'the List is with their Lists');
    });

    testWidgets('Not now goes to the Lists without joining', (tester) async {
      final h = Harness(tester);
      final link = biaSharesBarbecue(h);
      final ana = h.signedIn();
      await h.pumpApp();
      await h.openLink(link);

      await h.tap(find.widgetWithText(CesButton, 'Not now'));

      expect(h.api.listNamesOf(ana), isEmpty);
      expect(find.text('Your Lists'), findsOneWidget);
    });

    testWidgets('opened while signed out, goes through sign-in and then shows the landing', (tester) async {
      final h = Harness(tester);
      final link = biaSharesBarbecue(h);
      final ana = h.existingUser(email: 'ana@example.com', password: 'correct horse battery', displayName: 'Ana Souza');
      await h.pumpApp();

      await h.openLink(link);
      expect(find.text('Continue with email'), findsOneWidget);
      await h.signInWithEmail('ana@example.com', 'correct horse battery');

      expect(find.text('Bia Lima shared Barbecue with you'), findsOneWidget);
      await h.tap(join);
      expect(h.api.listNamesOf(ana), ['Barbecue']);
    });

    testWidgets('opened while signed out is still there after the app restarts', (tester) async {
      final h = Harness(tester);
      final link = biaSharesBarbecue(h);
      h.existingUser(email: 'ana@example.com', password: 'correct horse battery', displayName: 'Ana Souza');
      await h.pumpApp();
      await h.openLink(link);

      await h.pumpApp();
      await h.signInWithEmail('ana@example.com', 'correct horse battery');

      expect(find.text('Bia Lima shared Barbecue with you'), findsOneWidget);
    });

    testWidgets('opened before confirming a display name is kept through onboarding and restart', (tester) async {
      final h = Harness(tester);
      final link = biaSharesBarbecue(h);
      await h.pumpApp();
      await h.signUpWithEmail('ana@example.com', 'correct horse battery');
      expect(find.text('What should we call you?'), findsOneWidget);

      await h.openLink(link);
      expect(find.text('What should we call you?'), findsOneWidget);

      await h.pumpApp();
      expect(find.text('What should we call you?'), findsOneWidget);

      await h.tap(find.widgetWithText(CesButton, 'Continue'));

      expect(find.text('Bia Lima shared Barbecue with you'), findsOneWidget);
    });

    testWidgets('opened on cold start before confirming a display name is kept through onboarding', (tester) async {
      final h = Harness(tester);
      final bia = h.existingUser(email: 'bia@example.com', password: 'x', displayName: 'Bia Lima');
      final token = h.api.makeShareLink(h.api.addList(bia, name: 'Barbecue'));
      final ana = h.auth.addIdentity(email: 'ana@example.com', password: 'x', name: 'Ana Souza', signedIn: true);
      h.api.addUser(ana, displayName: 'Ana Souza', confirmed: false);

      await h.pumpApp(initialLocation: '/join/$token');
      expect(find.text('What should we call you?'), findsOneWidget);

      await h.tap(find.widgetWithText(CesButton, 'Continue'));

      expect(find.text('Bia Lima shared Barbecue with you'), findsOneWidget);
    });

    testWidgets('opened by a Member goes straight to the List', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final listId = h.api.addList(ana, name: 'Weekend feira');
      final link = FakeApiClient.shareLinkUrl(h.api.makeShareLink(listId));
      await h.pumpApp();

      await h.openLink(link);

      expect(find.text('Join a list'), findsNothing);
      expect(find.text('Weekend feira'), findsOneWidget);
      expect(find.byTooltip('Share list'), findsOneWidget, reason: "on the List's own screen");
    });

    testWidgets('opened by a Member on cold start shows the List name and Owner controls', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final listId = h.api.addList(ana, name: 'Weekend feira');
      final token = h.api.makeShareLink(listId);

      await h.pumpApp(initialLocation: '/join/$token');

      expect(find.text('Join a list'), findsNothing);
      expect(find.text('Weekend feira'), findsOneWidget);
      expect(find.byTooltip('Share list'), findsOneWidget);
    });

    testWidgets('opened by a Member on cold start offers retry if loading Lists fails', (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final listId = h.api.addList(ana, name: 'Weekend feira');
      final token = h.api.makeShareLink(listId);
      h.api.listListsStatus = 429;

      await h.pumpApp(initialLocation: '/join/$token');

      expect(find.text('Too many attempts. Wait a moment and try again.'), findsOneWidget);
      h.api.listListsStatus = null;
      await h.tap(find.widgetWithText(CesButton, 'Try again'));

      expect(find.text('Weekend feira'), findsOneWidget);
      expect(find.byTooltip('Share list'), findsOneWidget);
    });

    for (final (name, stop, message) in [
      (
        'expired',
        ShareLinkStop.expired,
        'It expired 7 days after Bia Lima made it. Ask them for a new link to join Barbecue.',
      ),
      ('turned off', ShareLinkStop.turnedOff, 'Bia Lima turned this link off. Ask them for a new one.'),
      ('replaced', ShareLinkStop.replaced, 'Bia Lima made a newer link. Ask them for it.'),
    ]) {
      testWidgets('that was $name says so, and leads to the Lists', (tester) async {
        final h = Harness(tester);
        final bia = h.existingUser(email: 'bia@example.com', password: 'x', displayName: 'Bia Lima');
        final token = h.api.makeShareLink(h.api.addList(bia, name: 'Barbecue'));
        h.api.stopShareLink(token, stop);
        final ana = h.signedIn();
        await h.pumpApp();

        await h.openLink(FakeApiClient.shareLinkUrl(token));

        expect(find.text("This link doesn't work any more"), findsOneWidget);
        expect(find.text(message), findsOneWidget);
        expect(join, findsNothing);
        await h.tap(find.widgetWithText(CesButton, 'Go to your lists'));
        expect(find.text('Your Lists'), findsOneWidget);
        expect(h.api.listNamesOf(ana), isEmpty);
      });
    }

    testWidgets('to a full List says so when joining', (tester) async {
      final h = Harness(tester);
      final link = biaSharesBarbecue(h, otherMembers: 19);
      final ana = h.signedIn();
      await h.pumpApp();
      await h.openLink(link);

      await h.tap(join);

      expect(find.text('Barbecue already has 20 members, the most a list can have.'), findsOneWidget);
      expect(h.api.listNamesOf(ana), isEmpty);
    });

    testWidgets('to a deleted List says so', (tester) async {
      final h = Harness(tester);
      final bia = h.existingUser(email: 'bia@example.com', password: 'x', displayName: 'Bia Lima');
      final listId = h.api.addList(bia, name: 'Barbecue');
      final link = FakeApiClient.shareLinkUrl(h.api.makeShareLink(listId));
      h.api.deleteListNow(listId);
      h.signedIn();
      await h.pumpApp();

      await h.openLink(link);

      expect(find.text('The owner deleted this list.'), findsOneWidget);
    });

    testWidgets('that matches no List says so', (tester) async {
      final h = Harness(tester);
      h.signedIn();
      await h.pumpApp();

      await h.openLink(FakeApiClient.shareLinkUrl('nobodys-token'));

      expect(find.text("This link doesn't belong to any list. Check that you copied all of it."), findsOneWidget);
    });

    testWidgets('offline, says so and offers to try again', (tester) async {
      final h = Harness(tester);
      final link = biaSharesBarbecue(h);
      h.signedIn();
      await h.pumpApp();
      h.api.goOffline();

      await h.openLink(link);
      expect(find.text("You're offline. Connect to the internet and try again."), findsOneWidget);
      h.api.goOnline();
      await h.tap(find.widgetWithText(CesButton, 'Try again'));

      expect(find.text('Bia Lima shared Barbecue with you'), findsOneWidget);
    });

    testWidgets('is in Brazilian Portuguese on a Portuguese phone', (tester) async {
      final h = Harness(tester);
      final link = biaSharesBarbecue(h);
      h.signedIn();
      await h.pumpApp(locale: brazilianPortuguese);

      await h.openLink(link);

      expect(find.text('Bia Lima compartilhou Barbecue com você'), findsOneWidget);
      expect(find.widgetWithText(CesButton, 'Entrar'), findsOneWidget);
    });

    testWidgets('stays usable in dark mode at the largest text size', (tester) async {
      final h = Harness(tester);
      final link = biaSharesBarbecue(h);
      final ana = h.signedIn();
      final listId = h.api.addList(ana, name: 'A list with quite a long name for sharing');
      await h.pumpApp(themeMode: ThemeMode.dark, textScale: 2);

      await h.openLink(link);
      expect(tester.takeException(), isNull);
      await h.tap(find.widgetWithText(CesButton, 'Not now'));
      await h.openList('A list with quite a long name for sharing');
      await h.openShareList();
      await h.tap(turnOnLink);

      expect(tester.takeException(), isNull);
      expect(h.api.hasActiveShareLink(listId), isTrue);
    });
  });
}
