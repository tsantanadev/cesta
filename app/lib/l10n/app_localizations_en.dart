// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Cesta';

  @override
  String get healthTitle => 'Server status';

  @override
  String get healthChecking => 'Checking the server…';

  @override
  String get healthServerUp => 'Server is up';

  @override
  String get healthServerDegraded => 'Server is degraded';

  @override
  String get healthDatabaseUp => 'Database: connected';

  @override
  String get healthDatabaseDown => 'Database: unreachable';

  @override
  String get healthOffline => 'You\'re offline';

  @override
  String get healthOfflineNoData => 'Couldn\'t reach the server.';

  @override
  String get healthLastKnown => 'Last known status';

  @override
  String get healthCheckFailed => 'Couldn\'t check the server status.';

  @override
  String get healthRetry => 'Check again';

  @override
  String get welcomeHeadline => 'One shopping list for the whole house.';

  @override
  String get welcomeSubtitle => 'Add what\'s missing, see what others added, and check things off at the market.';

  @override
  String get welcomeSampleOranges => 'Oranges';

  @override
  String get welcomeSampleBread => 'Bread';

  @override
  String get welcomeSampleCoffee => 'Coffee';

  @override
  String get welcomeSampleEggs => 'Eggs';

  @override
  String get welcomeSampleCheese => 'Cheese';

  @override
  String get welcomeContinueWithGoogle => 'Continue with Google';

  @override
  String get welcomeContinueWithEmail => 'Continue with email';

  @override
  String get signInTitle => 'Sign in';

  @override
  String get signInButton => 'Sign in';

  @override
  String get signInForgotPassword => 'Forgot password?';

  @override
  String get signInNoAccount => 'New here? Create an account';

  @override
  String get signUpTitle => 'Create account';

  @override
  String get signUpButton => 'Create account';

  @override
  String get signUpHaveAccount => 'Already have an account? Sign in';

  @override
  String get fieldEmail => 'Email';

  @override
  String get fieldPassword => 'Password';

  @override
  String get fieldPasswordShow => 'Show password';

  @override
  String get fieldPasswordHide => 'Hide password';

  @override
  String get fieldPasswordHint => 'At least 8 characters';

  @override
  String get errorEmailRequired => 'Enter your email address.';

  @override
  String get errorEmailInvalid => 'Enter a valid email address.';

  @override
  String get errorPasswordRequired => 'Enter your password.';

  @override
  String get errorPasswordTooShort => 'Use at least 8 characters.';

  @override
  String get errorWrongCredentials => 'Wrong email or password.';

  @override
  String get errorEmailInUse => 'An account with this email already exists. Sign in instead.';

  @override
  String get errorWeakPassword => 'Choose a stronger password.';

  @override
  String get errorOffline => 'You\'re offline. Connect to the internet and try again.';

  @override
  String get errorTooManyAttempts => 'Too many attempts. Wait a moment and try again.';

  @override
  String get errorAccountDisabled => 'This account has been disabled.';

  @override
  String get errorOtherSignInMethod =>
      'This email is already used with another sign-in method. Sign in that way instead.';

  @override
  String get errorUnknown => 'Something went wrong. Try again.';

  @override
  String get resetTitle => 'Reset password';

  @override
  String get resetExplanation =>
      'Enter the email you signed up with and we\'ll send you a link to choose a new password.';

  @override
  String get resetButton => 'Send reset link';

  @override
  String resetSent(String email) {
    return 'If an account exists for $email, we sent it a link to reset the password.';
  }

  @override
  String get resetBackToSignIn => 'Back to sign in';

  @override
  String get displayNameOnboardingTitle => 'What should we call you?';

  @override
  String get displayNameExplanation => 'Other Members of your Lists see this name.';

  @override
  String get displayNameEditTitle => 'Display name';

  @override
  String get fieldDisplayName => 'Display name';

  @override
  String get displayNameContinue => 'Continue';

  @override
  String get displayNameSave => 'Save';

  @override
  String get errorDisplayNameRequired => 'Enter a name.';

  @override
  String get errorDisplayNameTooLong => 'Use 50 characters or fewer.';

  @override
  String get errorDisplayNameInvalid => 'That name can\'t be used. Try another.';

  @override
  String get listsTitle => 'Your Lists';

  @override
  String get listsEmptyTitle => 'No Lists yet';

  @override
  String get listsEmptyBody => 'Lists you create or are invited to will show up here.';

  @override
  String get userMenu => 'User menu';

  @override
  String get userMenuChangeDisplayName => 'Change display name';

  @override
  String get userMenuServerStatus => 'Server status';

  @override
  String get userMenuSignOut => 'Sign out';

  @override
  String get loading => 'Loading…';

  @override
  String get userLoadFailed => 'We couldn\'t load your details.';

  @override
  String get userLoadRetry => 'Try again';

  @override
  String get sheetClose => 'Close';

  @override
  String get listsNew => 'New list';

  @override
  String get listsToBuy => 'to buy';

  @override
  String get listsNothingToBuy => 'Nothing to buy';

  @override
  String get listsOnlyYou => 'Only you';

  @override
  String listsSharedWithOne(String name) {
    return 'Shared with $name';
  }

  @override
  String listsSharedWithTwo(String first, String second) {
    return 'Shared with $first and $second';
  }

  @override
  String listsSharedWithPeople(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count people', one: '1 person');
    return 'Shared with $_temp0';
  }

  @override
  String get listsSharedWithYou => 'Shared with you';

  @override
  String get listsNewSheetTitle => 'New list';

  @override
  String get fieldListName => 'Name';

  @override
  String get listsCreate => 'Create list';

  @override
  String listsOptions(String name) {
    return 'Options for $name';
  }

  @override
  String get listsRename => 'Rename';

  @override
  String get listsRenameSheetTitle => 'Rename list';

  @override
  String get listsSave => 'Save';

  @override
  String get listsDelete => 'Delete list';

  @override
  String listsDeleted(String name) {
    return '“$name” deleted';
  }

  @override
  String get listsUndo => 'Undo';

  @override
  String get listsRestore => 'Restore';

  @override
  String listsRestored(String name) {
    return '“$name” restored';
  }

  @override
  String get listsRecentlyDeleted => 'Recently deleted';

  @override
  String listsRecentlyDeletedExplanation(int days) {
    return 'Deleted Lists can be restored for $days days. After that they\'re gone for good.';
  }

  @override
  String listsRecentlyDeletedEmpty(int days) {
    return 'Nothing deleted in the last $days days.';
  }

  @override
  String listsDaysLeft(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days days left',
      one: '1 day left',
      zero: 'Gone today',
    );
    return '$_temp0';
  }

  @override
  String get errorListNameRequired => 'Enter a name.';

  @override
  String errorListNameTooLong(int max) {
    return 'Use $max characters or fewer.';
  }

  @override
  String get errorListNameInvalid => 'That name can\'t be used. Try another.';

  @override
  String errorListLimit(int limit) {
    return 'You\'ve reached the limit of $limit Lists. Delete one to create another.';
  }

  @override
  String get errorListLimitGeneric => 'You\'ve reached the limit of Lists. Delete one to create another.';

  @override
  String get errorListNotFound => 'This List is no longer available.';

  @override
  String get errorListDeleted => 'This List was deleted. You can restore it from Recently deleted.';

  @override
  String get errorListNotRestorable => 'This List is no longer available and can\'t be restored.';

  @override
  String listToBuyInBasket(int toBuy, int inBasket) {
    return '$toBuy to buy, $inBasket in the basket';
  }

  @override
  String get listInTheBasket => 'In the basket';

  @override
  String get listClearChecked => 'Clear checked';

  @override
  String get listAddAnItem => 'Add an item';

  @override
  String get listCheckedByYou => 'You';

  @override
  String get itemCheck => 'Check';

  @override
  String get itemUncheck => 'Uncheck';

  @override
  String get itemOpen => 'Open';

  @override
  String get addItemsMatches => 'Matches';

  @override
  String get addItemsBoughtBefore => 'Bought before';

  @override
  String get itemAddAgain => 'Add';

  @override
  String get addItemsSearch => 'Search items';

  @override
  String get addItemsDone => 'Done';

  @override
  String addItemsAddAsNew(String name) {
    return 'Add “$name” as a new item';
  }

  @override
  String get newItemTitle => 'New item';

  @override
  String get newItemName => 'Name';

  @override
  String get newItemHowMuch => 'How much';

  @override
  String get newItemQuantity => 'Quantity';

  @override
  String get newItemLess => 'Less';

  @override
  String get newItemMore => 'More';

  @override
  String get newItemNoteHint => 'Add a note, like “ripe ones”';

  @override
  String newItemAddTo(String list) {
    return 'Add to $list';
  }

  @override
  String get unitUn => 'units';

  @override
  String get unitKg => 'kg';

  @override
  String get unitG => 'g';

  @override
  String get unitL => 'L';

  @override
  String get unitMl => 'ml';

  @override
  String get unitPack => 'pack';

  @override
  String itemAdded(String item, String list) {
    return '$item added to $list';
  }

  @override
  String get itemUndo => 'Undo';

  @override
  String get errorItemNameRequired => 'Enter a name.';

  @override
  String errorItemNameTooLong(int max) {
    return 'Use $max characters or fewer.';
  }

  @override
  String get errorItemQuantityInvalid => 'Use a number above zero, like 2 or 1.5.';

  @override
  String listOffline(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Offline · $count changes waiting to sync',
      one: 'Offline · 1 change waiting to sync',
      zero: 'Offline',
    );
    return '$_temp0';
  }

  @override
  String get listNothingToBuyYet => 'Nothing to buy yet';

  @override
  String get listEmptyTitle => 'Start your list';

  @override
  String get listEmptyBody => 'Add what you need. Everyone on this list sees it right away.';

  @override
  String get itemEditTitle => 'Edit item';

  @override
  String get itemSave => 'Save';

  @override
  String itemAddedBy(String name) {
    return 'Added by $name';
  }

  @override
  String get itemAddedByYou => 'Added by you';

  @override
  String itemCheckedBy(String name) {
    return 'Checked by $name';
  }

  @override
  String get itemCheckedByYou => 'Checked by you';

  @override
  String get itemRemove => 'Remove item';

  @override
  String itemRemoved(String item) {
    return '$item removed';
  }

  @override
  String itemRejectedRemoved(String name) {
    return 'Couldn’t save “$name”. It was removed.';
  }

  @override
  String itemRejectedListGone(String name) {
    return 'Couldn’t save “$name”. The list is no longer available.';
  }

  @override
  String itemRejectedNotChecked(String name) {
    return 'Couldn’t clear “$name”. It’s no longer checked.';
  }

  @override
  String itemRejected(String name) {
    return 'Couldn’t save “$name”.';
  }

  @override
  String get itemLimitTitle => 'This list is full';

  @override
  String itemLimitBody(int max) {
    return 'A list can hold up to $max items. Remove ones you no longer need to make room.';
  }

  @override
  String itemLimitBodyClearChecked(int max) {
    return 'A list can hold up to $max items. Clear checked items, or remove ones you no longer need, to make room.';
  }

  @override
  String get shareTitle => 'Share list';

  @override
  String shareScanToJoin(String list) {
    return 'Scan to join $list';
  }

  @override
  String shareQrLabel(String list) {
    return 'QR code to join $list';
  }

  @override
  String shareLinkExplanation(String date) {
    return 'Anyone who opens this link can add and check off items. The link stops working on $date.';
  }

  @override
  String get shareLinkButton => 'Share link';

  @override
  String get shareTurnOffLink => 'Turn off link';

  @override
  String shareTurnOnTitle(String list) {
    return 'Share $list';
  }

  @override
  String get shareTurnOnExplanation =>
      'Turn on a link and send it to anyone you shop with. Whoever opens it can join and add and check off items. It works for 7 days, and you can turn it off at any time.';

  @override
  String get shareTurnOnLink => 'Turn on link';

  @override
  String shareElsewhereTitle(String date) {
    return 'A link is on until $date';
  }

  @override
  String get shareElsewhereExplanation =>
      'It was made on another phone, so it can\'t be shown here. To share from this phone, make a new link: the old one stops working.';

  @override
  String get shareMakeNewLink => 'Make a new link';

  @override
  String shareMemberCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count members', one: '1 member');
    return '$_temp0';
  }

  @override
  String get shareLinkTitle => 'Join a list';

  @override
  String shareLinkHeading(String owner, String list) {
    return '$owner shared $list with you';
  }

  @override
  String get shareLinkBody => 'Join to add and check off items with the people on this list.';

  @override
  String get shareLinkJoin => 'Join';

  @override
  String get shareLinkNotNow => 'Not now';

  @override
  String shareLinkJoined(String list) {
    return 'You joined $list';
  }

  @override
  String get shareLinkStoppedTitle => 'This link doesn\'t work any more';

  @override
  String shareLinkExpired(String owner, String list) {
    return 'It expired 7 days after $owner made it. Ask them for a new link to join $list.';
  }

  @override
  String shareLinkRevoked(String owner) {
    return '$owner turned this link off. Ask them for a new one.';
  }

  @override
  String shareLinkReplaced(String owner) {
    return '$owner made a newer link. Ask them for it.';
  }

  @override
  String shareLinkListFull(String list, int limit) {
    return '$list already has $limit members, the most a list can have.';
  }

  @override
  String get shareLinkListDeleted => 'The owner deleted this list.';

  @override
  String get shareLinkNotFound => 'This link doesn\'t belong to any list. Check that you copied all of it.';

  @override
  String get shareGoToLists => 'Go to your lists';

  @override
  String listRemovedFrom(String name) {
    return 'You were removed from “$name”.';
  }

  @override
  String get listRemovedFromGeneric => 'You were removed from a list.';

  @override
  String listDeletedByOwner(String name) {
    return '“$name” was deleted by its owner.';
  }

  @override
  String get listDeletedByOwnerGeneric => 'A list was deleted by its owner.';

  @override
  String get formerMember => 'former member';

  @override
  String get listCheckedByFormerMember => 'Former member';

  @override
  String get membersTitle => 'Members';

  @override
  String membersListHeader(String list, int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count members', one: '1 member');
    return '$list · $_temp0';
  }

  @override
  String memberYou(String name) {
    return '$name (you)';
  }

  @override
  String get roleOwner => 'Owner';

  @override
  String get roleEditor => 'Editor';

  @override
  String memberRemoveTooltip(String name) {
    return 'Remove $name';
  }

  @override
  String get shareOwnerCannotLeaveNote =>
      'You own this list, so you can’t leave it. To get rid of it, delete it from Your lists.';

  @override
  String removeMemberTitle(String name) {
    return 'Remove $name?';
  }

  @override
  String removeMemberBody(String name, String listName) {
    return '$name will lose access to $listName. Items they added stay on the list.';
  }

  @override
  String removeMemberConfirm(String name) {
    return 'Remove $name';
  }

  @override
  String get shareListFullTitle => 'This list is full';

  @override
  String shareListFullBody(int limit) {
    return 'A list can have up to $limit members. Remove someone to let another person join.';
  }

  @override
  String shareMemberCountOfLimit(int count, int limit) {
    return '$count of $limit members';
  }

  @override
  String get membersLeaveList => 'Leave list';

  @override
  String membersLeaveTitle(String list) {
    return 'Leave $list?';
  }

  @override
  String get membersLeaveBody => 'You’ll lose access to this list. Items you added stay on it.';

  @override
  String get errorOwnerCannotLeave => 'You own this list, so you can’t leave it.';

  @override
  String get accountTitle => 'Account';

  @override
  String get accountEdit => 'Edit';

  @override
  String get accountPrivacyPolicy => 'Privacy policy';

  @override
  String get accountDelete => 'Delete account';

  @override
  String get accountLanguage => 'Language';

  @override
  String get accountTheme => 'Theme';

  @override
  String get accountPhoneSetting => 'Phone setting';

  @override
  String get accountThemeLight => 'Light';

  @override
  String get accountThemeDark => 'Dark';

  @override
  String get privacyUpdated => 'Updated November 2026';

  @override
  String get privacyCollectTitle => 'What we collect';

  @override
  String get privacyCollectBody =>
      'Your email address, display name, Lists, Items, Item history, Memberships, and cryptographic hashes (SHA-256) of Share links — never the plaintext share token.';

  @override
  String get privacyUseTitle => 'How we use it';

  @override
  String get privacyUseBody =>
      'Only to sign you in, sync your Lists across your devices (including offline), and share them with the Members you choose. We do not show ads, track you across other apps, or sell your data.';

  @override
  String get privacyStorageTitle => 'Where your data lives';

  @override
  String get privacyStorageBody =>
      'Application data (User details, Lists, Items, Item history, and Memberships) is stored in PostgreSQL on Neon and processed on Google Cloud Run, both in São Paulo, Brazil. Firebase Authentication (Google) stores sign-in credentials and your email address in the United States. Telemetry and logs strip personal identifiers such as IP address and user-agent.';

  @override
  String get privacyDeleteTitle => 'Deleting your account';

  @override
  String get privacyDeleteBody =>
      'You can delete your account anytime in Account → Delete account with no waiting period. Your personal data, Firebase Authentication account, and every List you own are permanently deleted for everyone. Items you added or checked on other people’s Lists stay as “former member” without your name. Soft-deleted Lists are purged after 30 days, and Share links expire after 7 days.';

  @override
  String get privacyRightsTitle => 'Your rights (LGPD)';

  @override
  String get privacyRightsBody =>
      'Under Brazil’s General Data Protection Law (LGPD — Law No. 13,709/2018), you can confirm processing, access or correct your data (including changing your display name in the app), request anonymization, deletion, or portability, and revoke consent. Contact privacy@cesta.tsantana.dev for privacy questions or requests.';

  @override
  String get deleteAccountTitle => 'Delete your account?';

  @override
  String get deleteAccountBody =>
      'Your account and personal data will be deleted permanently. Items you added to other people’s lists will stay as “former member”.';

  @override
  String get deleteAccountOwnedListsHeading => 'These lists will be deleted for everyone:';

  @override
  String get errorDeleteAccountUnauthenticated => 'Your session expired. Sign in again to delete your account.';
}
