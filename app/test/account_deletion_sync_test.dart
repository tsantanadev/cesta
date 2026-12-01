import 'dart:async';

import 'package:cesta/src/session/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness/harness.dart';

void main() {
  testWidgets(
    'when an Owner deletes their account while an Editor has the List open, sync dismisses open sheets, returns home, and shows the deleted-by-owner toast',
    (tester) async {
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
      h.api.deleteUserNow(ana);
      await h.goOnline();

      expect(find.text('Edit item'), findsNothing);
      expect(find.text('Your Lists'), findsOneWidget);
      expect(find.text('Weekend feira'), findsNothing);
      expect(find.text('“Weekend feira” was deleted by its owner.'), findsOneWidget);

      // Restarting offline confirms the List and its local data were purged.
      h.goOffline();
      await h.pumpApp();
      expect(find.text('Your Lists'), findsOneWidget);
      expect(find.text('Weekend feira'), findsNothing);
    },
  );

  testWidgets(
    'an offline Editor still gets the deleted-by-owner tombstone when an Owner soft-deletes a List and then deletes their account',
    (tester) async {
      final h = Harness(tester);
      final ana = h.existingUser(email: 'ana@example.com', password: 'x', displayName: 'Ana Souza');
      final bruno = h.signedIn(email: 'bruno@example.com', displayName: 'Bruno Lima');
      final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [bruno]);
      h.api.addItem(feira, name: 'Coffee', addedBy: ana);
      await h.pumpApp();
      await h.openList('Weekend feira');

      h.goOffline();
      h.api.deleteListNow(feira);
      h.api.deleteUserNow(ana);
      await h.goOnline();

      expect(find.text('Your Lists'), findsOneWidget);
      expect(find.text('Weekend feira'), findsNothing);
      expect(find.text('“Weekend feira” was deleted by its owner.'), findsOneWidget);
    },
  );

  testWidgets(
    'an Editor with offline pending edits (create and check) drops them without a spurious error toast when the Owner deletes their account',
    (tester) async {
      final h = Harness(tester);
      final ana = h.existingUser(email: 'ana@example.com', password: 'x', displayName: 'Ana Souza');
      final bruno = h.signedIn(email: 'bruno@example.com', displayName: 'Bruno Lima');
      final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [bruno]);
      h.api.addItem(feira, name: 'Coffee', addedBy: ana);
      await h.pumpApp();
      await h.openList('Weekend feira');

      h.goOffline();
      await h.tapTag('Coffee');
      await h.addNewItem('Milk', listName: 'Weekend feira');
      await h.tap(find.text('Done'));
      expect(find.text('Offline · 2 changes waiting to sync'), findsOneWidget);

      h.api.deleteUserNow(ana);
      await h.goOnline();

      expect(find.text('Your Lists'), findsOneWidget);
      expect(find.text('Weekend feira'), findsNothing);
      expect(find.text('“Weekend feira” was deleted by its owner.'), findsOneWidget);
      expect(find.textContaining('Couldn’t save'), findsNothing);
    },
  );

  testWidgets(
    'in Portuguese, when an Owner deletes their account while an Editor has offline edits on a child route (Add items), returns to Suas listas with the pt toast',
    (tester) async {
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

      h.api.deleteUserNow(ana);
      await h.goOnline();

      expect(find.text('Suas listas'), findsOneWidget);
      expect(find.text('Feira'), findsNothing);
      expect(find.text('“Feira” foi excluída pelo dono.'), findsOneWidget);
      expect(find.textContaining('Não foi possível salvar'), findsNothing);
    },
  );

  for (final (label, locale, expected) in [
    ('English', english, 'A list was deleted by its owner.'),
    ('Portuguese', brazilianPortuguese, 'Uma lista foi excluída pelo dono.'),
  ]) {
    testWidgets('still shows the generic deleted-by-owner toast in $label when GET /api/lists races ahead of pull', (
      tester,
    ) async {
      final h = Harness(tester);
      final ana = h.existingUser(email: 'ana@example.com', password: 'x', displayName: 'Ana Souza');
      final bruno = h.signedIn(email: 'bruno@example.com', displayName: 'Bruno Lima');
      h.api.addList(ana, name: 'Weekend feira', sharedWith: [bruno]);
      await h.pumpApp(locale: locale);
      expect(find.text('Weekend feira'), findsOneWidget);

      h.api.deleteUserNow(ana);
      final pullGate = Completer<void>();
      h.api.slowSync = pullGate;
      await h.pumpApp(locale: locale);
      expect(find.text('Weekend feira'), findsNothing);

      h.api.slowSync = null;
      pullGate.complete();
      await tester.pumpAndSettle();

      expect(find.text(expected), findsOneWidget);
    });
  }

  testWidgets(
    'an Owner deleting their own List on this phone or another phone does not see the deleted-by-owner toast',
    (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final feira = h.api.addList(ana, name: 'Weekend feira');
      h.api.addList(ana, name: 'Pharmacy');
      h.api.addItem(feira, name: 'Coffee', addedBy: ana);
      await h.pumpApp();

      // Delete on this phone, then trigger a sync pull.
      await h.deleteList('Pharmacy');
      h.goOffline();
      await h.goOnline();
      expect(find.text('Pharmacy'), findsNothing);
      expect(find.textContaining('deleted by its owner'), findsNothing);

      // Delete on another phone while viewing the List on this phone.
      await h.openList('Weekend feira');
      h.goOffline();
      h.api.deleteListNow(feira);
      await h.goOnline();

      expect(find.text('Your Lists'), findsOneWidget);
      expect(find.text('Weekend feira'), findsNothing);
      expect(find.textContaining('deleted by its owner'), findsNothing);
    },
  );

  testWidgets(
    'when an Owner deletes their account while an Editor is viewing another List, that other List stays open and syncs',
    (tester) async {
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

      h.api.deleteUserNow(ana);
      await h.goOnline();

      expect(find.text('Pharmacy'), findsOneWidget);
      expect(find.text('“Weekend feira” was deleted by its owner.'), findsOneWidget);
      expect(find.textContaining('Couldn’t save'), findsNothing);
      expect(h.api.itemsInBasket(pharmacy), ['Plasters']);

      await h.tap(find.byTooltip('Back'));
      expect(find.text('Pharmacy'), findsOneWidget);
      expect(find.text('Weekend feira'), findsNothing);
    },
  );

  testWidgets(
    'Items added or checked by a User who deletes their account stay on another Owner’s List as former member',
    (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui');
      final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [rui]);
      h.api.addItem(feira, name: 'Bread', addedBy: rui);
      h.api.addItem(feira, name: 'Coffee', addedBy: rui, checkedBy: rui);
      h.api.addItem(feira, name: 'Milk', addedBy: ana, checkedBy: rui);
      await h.pumpApp();
      await h.openList('Weekend feira');
      expect(h.basketRows(), [('Coffee', 'Rui'), ('Milk', 'Rui')]);

      // Rui deletes his account; Ana's next pull updates the Items to former member.
      h.api.deleteUserNow(rui);
      await tester.fling(find.text('Weekend feira'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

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

      // Also survives an offline restart.
      h.goOffline();
      await h.pumpApp();
      await h.openList('Weekend feira');
      expect(h.tags(), ['Bread']);
      expect(h.basketRows(), [('Coffee', 'Former member'), ('Milk', 'Former member')]);
    },
  );

  testWidgets('in Portuguese, Items from a User who deleted their account show as ex-membro', (tester) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui');
    final feira = h.api.addList(ana, name: 'Feira', sharedWith: [rui]);
    h.api.addItem(feira, name: 'Café', addedBy: rui, checkedBy: rui);
    await h.pumpApp(locale: brazilianPortuguese);
    await h.openList('Feira');
    expect(h.basketRows(), [('Café', 'Rui')]);

    h.api.deleteUserNow(rui);
    await tester.fling(find.text('Feira'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(h.basketRows(), [('Café', 'Ex-membro')]);
    await tester.longPress(find.widgetWithText(CesCheckedItem, 'Café'));
    await tester.pumpAndSettle();
    expect(find.text('Adicionado por ex-membro'), findsOneWidget);
    expect(find.text('Marcado por ex-membro'), findsOneWidget);
  });

  testWidgets(
    'SessionController.deleteAccount wipes all local SQLite data without flushing the outbox, signs out, and redirects to Welcome',
    (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final rui = h.existingUser(email: 'rui@example.com', password: 'x', displayName: 'Rui');
      final feira = h.api.addList(ana, name: 'Weekend feira', sharedWith: [rui]);
      h.api.addItem(feira, name: 'Coffee', addedBy: ana);
      h.api.addItem(feira, name: 'Bananas', addedBy: ana, checkedBy: ana);
      h.api.clearCheckedNow(feira, by: ana);
      await h.pumpApp();

      // Populate MadeShareLinks, PendingDeepLink, and a held removal in Outbox.
      await h.openList('Weekend feira');
      await h.openShareList();
      await h.tap(find.text('Turn on link'));
      await h.tap(find.byTooltip('Close'));
      await tester.runAsync(() => h.db.savePendingLink('/join/stale-token'));
      await h.openItem('Coffee');
      await h.tap(find.text('Remove item'));
      expect(find.text('Undo'), findsOneWidget);

      final pushesBefore = h.api.pushAttempts;
      final failure = await h.deleteAccount();

      expect(failure, isNull);
      // Outbox was NOT flushed before deleting the account.
      expect(h.api.pushAttempts, pushesBefore);
      // Redirected to Welcome, Undo snackbar dismissed, identity revoked.
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
      expect(h.auth.current, isNull);
      expect(h.auth.hasIdentity('ana@example.com'), isFalse);
      expect(h.api.userFor('ana@example.com'), isNull);

      // Every local user SQLite table is empty.
      await tester.runAsync(() async {
        expect(await h.db.readSignedInUser(), isNull);
        expect(await h.db.readKnownLists(), isEmpty);
        expect(await h.db.readKnownListMembers(feira), isEmpty);
        expect(await h.db.select(h.db.syncedItems).get(), isEmpty);
        expect(await h.db.select(h.db.syncedHistory).get(), isEmpty);
        expect(await h.db.select(h.db.outbox).get(), isEmpty);
        expect(await h.db.select(h.db.syncCursor).get(), isEmpty);
        expect(await h.db.readMadeShareLink(feira), isNull);
        expect(await h.db.readPendingLink(), isNull);
      });

      // Restarting offline confirms nothing remained cached.
      h.goOffline();
      await h.pumpApp();
      expect(find.text('Continue with Google'), findsOneWidget);
    },
  );

  testWidgets(
    'an in-memory pending deep link is cleared when deleteAccount succeeds, but preserved if deleteAccount fails',
    (tester) async {
      final h = Harness(tester);
      final bia = h.existingUser(email: 'bia@example.com', password: 'x', displayName: 'Bia Lima');
      final token = h.api.makeShareLink(h.api.addList(bia, name: 'Barbecue'));
      h.existingUser(email: 'bruno@example.com', password: 'x', displayName: 'Bruno Lima', withGoogle: true);
      h.signedIn();
      await tester.runAsync(() => h.db.savePendingLink('/join/$token'));
      await h.pumpApp();

      // A failed deletion must not clear the pending deep link.
      h.api.deleteMeStatus = 500;
      expect(await h.deleteAccount(), DeleteAccountFailure.failed);
      await tester.runAsync(() async {
        expect(await h.db.readPendingLink(), '/join/$token');
      });

      // A successful deletion clears the pending deep link both on disk and in
      // memory, so the next User signing in during the same session lands on
      // Your Lists instead of the previous User's Share link.
      h.api.deleteMeStatus = null;
      expect(await h.deleteAccount(), isNull);
      expect(find.text('Continue with Google'), findsOneWidget);

      await h.tap(find.text('Continue with Google'));

      expect(find.text('Your Lists'), findsOneWidget);
      expect(find.text('Bia Lima shared Barbecue with you'), findsNothing);
    },
  );

  testWidgets('SessionController.deleteAccount stops an in-flight sync so it cannot write back after local wipe', (
    tester,
  ) async {
    final h = Harness(tester);
    final ana = h.signedIn();
    final feira = h.api.addList(ana, name: 'Weekend feira');
    h.api.addItem(feira, name: 'Coffee', addedBy: ana);
    await h.pumpApp();
    await h.openList('Weekend feira');

    // Start a pull-to-refresh that stays in flight while deleteAccount begins.
    final pullGate = Completer<void>();
    h.api.slowSync = pullGate;
    h.api.addItem(feira, name: 'Milk', addedBy: ana);
    await tester.fling(find.text('Weekend feira'), const Offset(0, 400), 1000);
    await tester.pump();

    DeleteAccountFailure? failure;
    var done = false;
    final target = h.session;
    tester.binding.addPostFrameCallback((_) {
      unawaited(
        target.deleteAccount().then((f) {
          failure = f;
          done = true;
        }),
      );
    });
    tester.binding.scheduleFrame();
    await tester.pump();

    // Release the in-flight pull; because SyncEngine.stop() bumped generation,
    // neither Milk nor the old cursor can be written back to SQLite.
    h.api.slowSync = null;
    pullGate.complete();
    for (var i = 0; i < 50 && !done; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(done, isTrue);
    await tester.pumpAndSettle();

    expect(failure, isNull);
    expect(find.text('Continue with Google'), findsOneWidget);
    await tester.runAsync(() async {
      expect(await h.db.readSignedInUser(), isNull);
      expect(await h.db.readKnownLists(), isEmpty);
      expect(await h.db.select(h.db.syncedItems).get(), isEmpty);
      expect(await h.db.select(h.db.syncCursor).get(), isEmpty);
    });
  });

  testWidgets(
    'SessionController.deleteAccount still wipes local data and signs out if the auth provider signOut throws',
    (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      h.api.addList(ana, name: 'Weekend feira');
      await h.pumpApp();
      expect(find.text('Weekend feira'), findsOneWidget);

      h.auth.failSignOut = true;
      final failure = await h.deleteAccount();

      expect(failure, isNull);
      expect(find.text('Continue with Google'), findsOneWidget);
      await tester.runAsync(() async {
        expect(await h.db.readSignedInUser(), isNull);
        expect(await h.db.readKnownLists(), isEmpty);
      });
    },
  );

  testWidgets(
    'SessionController.deleteAccount while offline keeps session and local data intact and resumes syncing once online',
    (tester) async {
      final h = Harness(tester);
      final ana = h.signedIn();
      final feira = h.api.addList(ana, name: 'Weekend feira');
      h.api.addItem(feira, name: 'Coffee', addedBy: ana);
      await h.pumpApp();
      await h.openList('Weekend feira');
      await tester.runAsync(() => h.db.savePendingLink('/join/keep-me'));

      h.goOffline();
      await h.tapTag('Coffee');
      expect(find.text('Offline · 1 change waiting to sync'), findsOneWidget);

      final failure = await h.deleteAccount();

      expect(failure, DeleteAccountFailure.offline);
      expect(h.session.status, SessionStatus.signedIn);
      expect(find.text('Weekend feira'), findsOneWidget);
      expect(h.api.userFor('ana@example.com'), isNotNull);
      await tester.runAsync(() async {
        expect(await h.db.readSignedInUser(), isNotNull);
        expect(await h.db.readKnownLists(), hasLength(1));
        expect(await h.db.select(h.db.syncedItems).get(), hasLength(1));
        expect(await h.db.select(h.db.outbox).get(), hasLength(1));
        expect(await h.db.readPendingLink(), '/join/keep-me');
      });

      // SyncEngine was restarted, so reconnecting pushes the pending edit.
      await h.goOnline();
      expect(h.api.itemsInBasket(feira), ['Coffee']);
    },
  );

  for (final (status, expected) in [
    (429, DeleteAccountFailure.rateLimited),
    (401, DeleteAccountFailure.unauthenticated),
    (500, DeleteAccountFailure.failed),
  ]) {
    testWidgets(
      'SessionController.deleteAccount on HTTP $status returns $expected, keeps data intact, and resumes sync',
      (tester) async {
        final h = Harness(tester);
        final ana = h.signedIn();
        final feira = h.api.addList(ana, name: 'Weekend feira');
        h.api.addItem(feira, name: 'Coffee', addedBy: ana);
        await h.pumpApp();
        await h.openList('Weekend feira');

        h.api.deleteMeStatus = status;
        final failure = await h.deleteAccount();

        expect(failure, expected);
        expect(h.session.status, SessionStatus.signedIn);
        expect(find.text('Weekend feira'), findsOneWidget);
        expect(h.api.userFor('ana@example.com'), isNotNull);
        await tester.runAsync(() async {
          expect(await h.db.readSignedInUser(), isNotNull);
          expect(await h.db.readKnownLists(), hasLength(1));
        });

        // SyncEngine resumed: checking Coffee reaches the server.
        h.api.deleteMeStatus = null;
        await h.tapTag('Coffee');
        expect(h.api.itemsInBasket(feira), ['Coffee']);
      },
    );
  }
}
