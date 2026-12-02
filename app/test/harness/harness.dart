import 'dart:async' show unawaited;
import 'dart:ui' show Tristate;

import 'package:cesta/src/account/preferences_controller.dart';
import 'package:cesta/src/app.dart';
import 'package:cesta/src/db/app_database.dart';
import 'package:cesta/src/items/add_items_screen.dart' show AddItemsScreen;
import 'package:cesta/src/items/items_store.dart';
import 'package:cesta/src/items/list_screen.dart';
import 'package:cesta/src/lists/lists_screen.dart';
import 'package:cesta/src/session/session_controller.dart';
import 'package:cesta/src/sync/outbox.dart';
import 'package:cesta/src/ui/components.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart' show SemanticsNode;
import 'package:flutter/services.dart' show MethodCall, MethodChannel, SystemChannels, TextInputAction;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_api_client.dart';
import 'fake_auth_gateway.dart';
import 'fields.dart';

export 'package:cesta/src/ui/components.dart'
    show
        CesAddAsNew,
        CesAddBar,
        CesButton,
        CesCheckedItem,
        CesChoiceChip,
        CesItemTile,
        CesMessage,
        CesSearchField,
        CesSoftField,
        CesStatusPill,
        CesStepper;

export 'fake_api_client.dart';
export 'fake_auth_gateway.dart';
export 'fields.dart';

const english = Locale('en');
const brazilianPortuguese = Locale('pt', 'BR');

/// A phone-sized screen in logical pixels (the design's frame), taller than
/// the test default.
const iPhone = Size(390, 844);

/// Seam 2 harness: the real app with an in-memory local database, a fake API
/// client and a fake identity provider. Each test gets its own [Harness]; [db]
/// and [auth] can be reused across [pumpApp] calls to simulate the app
/// restarting with the same storage and the same stored session.
class Harness {
  Harness(this.tester)
    : auth = FakeAuthGateway(),
      db = AppDatabase(
        // Close stream queries at once when their listener goes, rather than on a
        // later timer that a widget test's fake clock would never run.
        DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true),
      ) {
    api = FakeApiClient(auth: auth);
    addTearDown(() => _preferences?.dispose());
    addTearDown(api.close);
    addTearDown(db.close);
    // The system share sheet: what the app hands it is kept in [shared].
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_shareSheet, (call) async {
      final args = call.arguments as Map<Object?, Object?>;
      shared.add((args['uri'] ?? args['text'])! as String);
      return 'dev.fluttercommunity.plus/share/success';
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_shareSheet, null));
  }

  static const _shareSheet = MethodChannel('dev.fluttercommunity.plus/share');

  /// What the app handed the system share sheet, oldest first.
  final shared = <String>[];

  final WidgetTester tester;
  final FakeAuthGateway auth;

  late final FakeApiClient api;
  final AppDatabase db;
  PreferencesController? _preferences;

  Future<void> pumpApp({
    Locale locale = english,
    ThemeMode themeMode = ThemeMode.light,
    double textScale = 1.0,
    String? initialLocation,
    Size screen = iPhone,
    bool settle = true,
  }) async {
    // Unmount any previous instance so restarts start from a clean widget tree.
    await tester.pumpWidget(const SizedBox.shrink());
    _preferences?.dispose();
    _preferences = (await tester.runAsync(() => PreferencesController.load(db)))!;
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = screen;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.platformDispatcher.localesTestValue = [locale];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.platformDispatcher.platformBrightnessTestValue = themeMode == ThemeMode.dark
        ? Brightness.dark
        : Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(
      CestaApp(
        api: api,
        auth: auth,
        database: db,
        network: api.network,
        preferences: _preferences,
        initialLocation: initialLocation,
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  /// A User who has used Cesta before, with a confirmed display name.
  /// [withGoogle] makes the Google picker return them; [signedIn] starts the
  /// app with their session stored.
  FakeIdentity existingUser({
    required String email,
    required String password,
    required String displayName,
    bool withGoogle = false,
    bool signedIn = false,
  }) {
    final identity = auth.addIdentity(email: email, password: password, name: displayName, signedIn: signedIn);
    api.addUser(identity, displayName: displayName);
    if (withGoogle) auth.googleAccount = FakeGoogleAccount(email: email, name: displayName);
    return identity;
  }

  /// Starts signed in as a User with a confirmed display name.
  FakeIdentity signedIn({String email = 'ana@example.com', String displayName = 'Ana Souza'}) =>
      existingUser(email: email, password: 'irrelevant', displayName: displayName, signedIn: true);

  /// Opens [url] in the running app, as the OS does when the User taps a
  /// universal link or App Link to Cesta.
  Future<void> openLink(String url) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.navigation.name,
      SystemChannels.navigation.codec.encodeMethodCall(
        MethodCall('pushRouteInformation', {'location': url, 'state': null}),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
  }

  /// Creates a List named [name] from the Lists screen.
  Future<void> createList(String name) async {
    await tester.tap(find.text('New list').last);
    await tester.pumpAndSettle();
    await tester.enterText(field('Name'), name);
    await tester.tap(find.widgetWithText(CesButton, 'Create list'));
    await tester.pumpAndSettle();
  }

  /// Opens the options of the List named [name] on the Lists screen.
  Future<void> openListOptions(String name) async {
    await tester.tap(find.byTooltip('Options for $name'));
    await tester.pumpAndSettle();
  }

  /// Renames the List named [from] to [to] from its options.
  Future<void> renameList(String from, String to) async {
    await openListOptions(from);
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Name'), to);
    await tester.tap(find.widgetWithText(CesButton, 'Save'));
    await tester.pumpAndSettle();
  }

  /// Starts the app and opens Recently deleted from the Account screen.
  Future<void> openRecentlyDeleted({Locale locale = english}) async {
    await pumpApp(locale: locale);
    final inEnglish = locale == english;
    await openAccount(locale: locale);
    await tap(find.text(inEnglish ? 'Recently deleted' : 'Excluídas recentemente'));
  }

  /// Deletes the List named [name] from its options.
  Future<void> deleteList(String name) async {
    await openListOptions(name);
    await tester.tap(find.text('Delete list'));
    await tester.pumpAndSettle();
  }

  /// Both the backend and the identity provider become unreachable.
  void goOffline() {
    api.goOffline();
    auth.offline = true;
  }

  /// The network and both servers become reachable again; waits for the app
  /// to notice and sync.
  Future<void> goOnline() async {
    api.goOnline();
    auth.offline = false;
    await tester.pumpAndSettle();
  }

  /// Scrolls [target] into view, taps it and waits for the app to settle.
  Future<void> tap(Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  /// From the welcome screen: email, then over from sign-up to sign-in.
  Future<void> openEmailSignIn() async {
    await tap(find.text('Continue with email'));
    await tester.tap(find.text('Already have an account? Sign in'));
    await tester.pumpAndSettle();
  }

  Future<void> signInWithEmail(String email, String password) async {
    await openEmailSignIn();
    await tester.enterText(field('Email'), email);
    await tester.enterText(field('Password'), password);
    await tester.tap(find.widgetWithText(CesButton, 'Sign in'));
    await tester.pumpAndSettle();
  }

  Future<void> signUpWithEmail(String email, String password) async {
    await tap(find.text('Continue with email'));
    await tester.enterText(field('Email'), email);
    await tester.enterText(field('Password'), password);
    await tester.tap(find.widgetWithText(CesButton, 'Create account'));
    await tester.pumpAndSettle();
  }

  /// A first-time User signs in with Google as [email] and lands on the
  /// display name screen, which suggests [name].
  Future<void> signInWithGoogleForTheFirstTime({String email = 'ana@example.com', String name = 'Ana Souza'}) async {
    auth.googleAccount = FakeGoogleAccount(email: email, name: name);
    await pumpApp();
    await tap(find.text('Continue with Google'));
  }

  /// Opens Account (08) from the Lists screen avatar.
  Future<void> openAccount({Locale locale = english}) => tap(find.byTooltip(locale == english ? 'Account' : 'Conta'));

  Future<void> openUserMenu() => openAccount();

  /// Signs out from the Account screen.
  Future<void> signOut() async {
    await openAccount();
    await tap(find.text('Sign out'));
  }

  /// Opens the List named [name] from the Lists screen.
  Future<void> openList(String name) => tap(find.text(name));

  /// The Item tags to buy, in order, as they read on screen: the quantity,
  /// if any, then the name (e.g. "1 kg Tomatoes").
  List<String> tags() => [for (final n in find.semantics.byHint(_check).evaluate()) n.label];

  /// The rows In the basket, in order: each Checked Item's name and who
  /// checked it, as they read on screen.
  List<(String, String)> basketRows() => [
    for (final n in find.semantics.byHint(_uncheck).evaluate())
      switch (n.label.split('\n')) {
        [final name, final checkedBy] => (name, checkedBy),
        final other => throw StateError('Unexpected basket row: $other'),
      },
  ];

  /// The tags of the List's Items to buy under Matches on Add items, in
  /// order, each as its label reads ("2 L leite").
  List<String> matches() => _labels(AddItemsScreen.matchesOrBoughtBeforeId, _open);

  /// The tags on Add items that tapping adds to the List again, in order,
  /// each as its label reads: the Item history under Bought before, or under
  /// Matches the List's Items In the basket and then its Item history.
  List<String> fromItemHistory() => _labels(AddItemsScreen.matchesOrBoughtBeforeId, _addAgain);

  /// The row of the newest Items to buy above Add items' search field, as
  /// their tags read, in order (the newest last).
  List<String> newestItems() => _labels(AddItemsScreen.newestRowId, _open);

  /// Taps the tag of the Item named [name] in Add items' newest-Items row.
  Future<void> tapNewest(String name) => _tapTag(AddItemsScreen.newestRowId, name);

  /// Taps the tag named [name] under Matches or Bought before on Add items.
  Future<void> tapInMatchesOrBoughtBefore(String name) => _tapTag(AddItemsScreen.matchesOrBoughtBeforeId, name);

  /// From a List's screen or Add items, types [name] in Add items' search
  /// field and presses the keyboard's add action.
  Future<void> addTyped(String name) async {
    if (find.byType(CesSearchField).evaluate().isEmpty) await tap(find.byType(CesAddBar));
    await search(name);
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
  }

  /// What the search field on Add items holds.
  String get searchText => tester
      .widget<EditableText>(find.descendant(of: find.byType(CesSearchField), matching: find.byType(EditableText)))
      .controller
      .text;

  /// The semantics node Add items identifies as [region].
  static FinderBase<SemanticsNode> _region(String region) => find.semantics.byPredicate((n) => n.identifier == region);

  /// The labels of the tags in [region] whose hint is [hint], in order.
  static List<String> _labels(String region, Pattern hint) => [
    for (final n in find.semantics.descendant(of: _region(region), matching: find.semantics.byHint(hint)).evaluate())
      n.label,
  ];

  /// Taps the middle of the tag in [region] whose label ends with [name]
  /// (after any quantity), as a screen reader's double tap does.
  Future<void> _tapTag(String region, String name) async {
    final label = RegExp('(^| )${RegExp.escape(name)}\$');
    final tag = find.semantics
        .descendant(of: _region(region), matching: find.semantics.byLabel(label))
        .evaluate()
        .single;
    var rect = tag.rect;
    for (SemanticsNode? n = tag; n != null; n = n.parent) {
      if (n.transform case final transform?) rect = MatrixUtils.transformRect(transform, rect);
    }
    await tester.tapAt(rect.center);
    await tester.pumpAndSettle();
  }

  /// What tapping a tag or a basket row does, as screen readers say it.
  static final _addAgain = RegExp(r'^(Add|Adicionar)$');
  static final _check = RegExp(r'^(Check|Marcar como comprado)$');
  static final _open = RegExp(r'^(Open|Abrir)$');
  static final _uncheck = RegExp(r'^(Uncheck|Desmarcar)$');

  /// From a List's screen, adds a new Item named [name] through Add items and
  /// the New item sheet, pressing + [steps] times and picking [unit] (as its
  /// chip reads); stays on Add items.
  Future<void> addNewItem(String name, {required String listName, int steps = 0, String? unit}) async {
    if (find.byType(CesSearchField).evaluate().isEmpty) await tap(find.text('Add an item'));
    await search(name);
    await tap(find.text('Add “$name” as a new item'));
    for (var i = 0; i < steps; i++) {
      await tap(find.bySemanticsLabel('More'));
    }
    if (unit != null) await tap(find.widgetWithText(CesChoiceChip, unit));
    await tap(find.widgetWithText(CesButton, 'Add to $listName'));
  }

  /// Types [text] in Add items' search field.
  Future<void> search(String text) async {
    await tester.enterText(find.descendant(of: find.byType(CesSearchField), matching: find.byType(EditableText)), text);
    await tester.pumpAndSettle();
  }

  /// Taps the tag of the Item named [name] (checks it).
  Future<void> tapTag(String name) => tap(find.widgetWithText(CesItemTile, name));

  /// Long-presses the tag of the Item named [name] (opens it).
  Future<void> openItem(String name) async {
    await tester.longPress(find.widgetWithText(CesItemTile, name));
    await tester.pumpAndSettle();
  }

  /// The quantity typed in the open Item sheet's stepper.
  String get quantityText => tester
      .widget<EditableText>(find.descendant(of: find.byType(CesStepper), matching: find.byType(EditableText)))
      .controller
      .text;

  /// The label of the selected unit chip, or null.
  String? get selectedUnit =>
      find.semantics.byPredicate((n) => n.flagsCollection.isSelected == Tristate.isTrue).evaluate().firstOrNull?.label;

  /// The note field of the open Item sheet.
  Finder get noteField => find.descendant(of: find.byType(CesSoftField), matching: find.byType(EditableText));

  String get noteText => tester.widget<EditableText>(noteField).controller.text;

  /// Taps the In the basket row of the Item named [name] (unchecks it).
  Future<void> tapBasketRow(String name) => tap(find.widgetWithText(CesCheckedItem, name));

  /// List [listId]'s Item history on the device, most recent first, as
  /// screens read it.
  Future<List<HistoryEntry>> itemHistory(String listId) => tester
      .runAsync(() async {
        final outbox = ChangeOutbox(db);
        try {
          return await ItemsStore(db, outbox).readHistory(listId);
        } finally {
          outbox.dispose();
        }
      })
      .then((h) => h!);

  /// From a List's screen, opens Share list (06).
  Future<void> openShareList() => tap(find.byTooltip('Share list'));

  /// The live [SessionController] of the running app.
  SessionController get session => find.byType(ListsScreen).evaluate().isNotEmpty
      ? tester.widget<ListsScreen>(find.byType(ListsScreen)).session
      : tester.widget<ListScreen>(find.byType(ListScreen)).session;

  /// Calls [SessionController.deleteAccount] from a frame callback (the same
  /// zone a widget tap runs in) and pumps until it finishes and settles.
  Future<DeleteAccountFailure?> deleteAccount() async {
    DeleteAccountFailure? failure;
    var done = false;
    final target = session;
    tester.binding.addPostFrameCallback((_) {
      unawaited(
        target.deleteAccount().then((f) {
          failure = f;
          done = true;
        }),
      );
    });
    tester.binding.scheduleFrame();
    for (var i = 0; i < 50 && !done; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    if (!done) fail('deleteAccount did not finish after 50 pumps');
    await tester.pumpAndSettle();
    return failure;
  }

  /// The text in the field labelled [label].
  String textInField(String label) => fieldController(tester, label).text;
}
