import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_pt.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale) : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate = _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates = <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en'), Locale('pt')];

  /// App name shown in the task switcher.
  ///
  /// In en, this message translates to:
  /// **'Cesta'**
  String get appTitle;

  /// Title of the placeholder screen that shows backend health.
  ///
  /// In en, this message translates to:
  /// **'Server status'**
  String get healthTitle;

  /// Shown while the health check is in flight.
  ///
  /// In en, this message translates to:
  /// **'Checking the server…'**
  String get healthChecking;

  /// The backend answered and is healthy.
  ///
  /// In en, this message translates to:
  /// **'Server is up'**
  String get healthServerUp;

  /// The backend answered but reports a problem.
  ///
  /// In en, this message translates to:
  /// **'Server is degraded'**
  String get healthServerDegraded;

  /// The backend can reach its database.
  ///
  /// In en, this message translates to:
  /// **'Database: connected'**
  String get healthDatabaseUp;

  /// The backend cannot reach its database.
  ///
  /// In en, this message translates to:
  /// **'Database: unreachable'**
  String get healthDatabaseDown;

  /// The app could not reach the backend.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline'**
  String get healthOffline;

  /// Offline and no earlier result is stored on the device.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach the server.'**
  String get healthOfflineNoData;

  /// Heading above the last health result stored on the device, shown when offline.
  ///
  /// In en, this message translates to:
  /// **'Last known status'**
  String get healthLastKnown;

  /// The health check failed for a reason other than being offline, e.g. an unreadable response or a local storage error.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t check the server status.'**
  String get healthCheckFailed;

  /// Button that repeats the health check.
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get healthRetry;

  /// Big headline on the welcome screen.
  ///
  /// In en, this message translates to:
  /// **'One shopping list for the whole house.'**
  String get welcomeHeadline;

  /// Line under the welcome headline.
  ///
  /// In en, this message translates to:
  /// **'Add what\'s missing, see what others added, and check things off at the market.'**
  String get welcomeSubtitle;

  /// Example Item on a decorative tag on the welcome screen.
  ///
  /// In en, this message translates to:
  /// **'Oranges'**
  String get welcomeSampleOranges;

  /// Example Item on a decorative tag on the welcome screen.
  ///
  /// In en, this message translates to:
  /// **'Bread'**
  String get welcomeSampleBread;

  /// Example Item on a decorative tag on the welcome screen.
  ///
  /// In en, this message translates to:
  /// **'Coffee'**
  String get welcomeSampleCoffee;

  /// Example Item on a decorative tag on the welcome screen.
  ///
  /// In en, this message translates to:
  /// **'Eggs'**
  String get welcomeSampleEggs;

  /// Example Item on a decorative tag on the welcome screen.
  ///
  /// In en, this message translates to:
  /// **'Cheese'**
  String get welcomeSampleCheese;

  /// Button that signs in or signs up with a Google account.
  ///
  /// In en, this message translates to:
  /// **'Continue with Google'**
  String get welcomeContinueWithGoogle;

  /// Button that opens the email sign-up form.
  ///
  /// In en, this message translates to:
  /// **'Continue with email'**
  String get welcomeContinueWithEmail;

  /// Title of the email sign-in screen.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signInTitle;

  /// Button that signs in with email and password.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signInButton;

  /// Link to the password reset screen.
  ///
  /// In en, this message translates to:
  /// **'Forgot password?'**
  String get signInForgotPassword;

  /// Link from sign-in to sign-up.
  ///
  /// In en, this message translates to:
  /// **'New here? Create an account'**
  String get signInNoAccount;

  /// Title of the email sign-up screen.
  ///
  /// In en, this message translates to:
  /// **'Create account'**
  String get signUpTitle;

  /// Button that creates an account with email and password.
  ///
  /// In en, this message translates to:
  /// **'Create account'**
  String get signUpButton;

  /// Link from sign-up to sign-in.
  ///
  /// In en, this message translates to:
  /// **'Already have an account? Sign in'**
  String get signUpHaveAccount;

  /// Label of the email address field.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get fieldEmail;

  /// Label of the password field.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get fieldPassword;

  /// Tooltip of the button that reveals the password.
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get fieldPasswordShow;

  /// Tooltip of the button that hides the password.
  ///
  /// In en, this message translates to:
  /// **'Hide password'**
  String get fieldPasswordHide;

  /// Helper text under the new password field on sign-up.
  ///
  /// In en, this message translates to:
  /// **'At least 8 characters'**
  String get fieldPasswordHint;

  /// Validation: email left empty.
  ///
  /// In en, this message translates to:
  /// **'Enter your email address.'**
  String get errorEmailRequired;

  /// Validation or server: the email address is malformed.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid email address.'**
  String get errorEmailInvalid;

  /// Validation: password left empty on sign-in.
  ///
  /// In en, this message translates to:
  /// **'Enter your password.'**
  String get errorPasswordRequired;

  /// Validation: new password too short.
  ///
  /// In en, this message translates to:
  /// **'Use at least 8 characters.'**
  String get errorPasswordTooShort;

  /// Sign-in failed because the email or password is wrong.
  ///
  /// In en, this message translates to:
  /// **'Wrong email or password.'**
  String get errorWrongCredentials;

  /// Sign-up failed because the email already has an account.
  ///
  /// In en, this message translates to:
  /// **'An account with this email already exists. Sign in instead.'**
  String get errorEmailInUse;

  /// The identity provider rejected the password as too weak.
  ///
  /// In en, this message translates to:
  /// **'Choose a stronger password.'**
  String get errorWeakPassword;

  /// An action that needs the network failed because the device is offline.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline. Connect to the internet and try again.'**
  String get errorOffline;

  /// The identity provider or the server is rate limiting this device.
  ///
  /// In en, this message translates to:
  /// **'Too many attempts. Wait a moment and try again.'**
  String get errorTooManyAttempts;

  /// Sign-in failed because the account is disabled.
  ///
  /// In en, this message translates to:
  /// **'This account has been disabled.'**
  String get errorAccountDisabled;

  /// The email already has an account that signs in another way.
  ///
  /// In en, this message translates to:
  /// **'This email is already used with another sign-in method. Sign in that way instead.'**
  String get errorOtherSignInMethod;

  /// Fallback error for unexpected failures.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get errorUnknown;

  /// Title of the password reset screen.
  ///
  /// In en, this message translates to:
  /// **'Reset password'**
  String get resetTitle;

  /// Explanation on the password reset screen.
  ///
  /// In en, this message translates to:
  /// **'Enter the email you signed up with and we\'ll send you a link to choose a new password.'**
  String get resetExplanation;

  /// Button that sends the password reset email.
  ///
  /// In en, this message translates to:
  /// **'Send reset link'**
  String get resetButton;

  /// Confirmation after requesting a password reset. Deliberately does not reveal whether the account exists.
  ///
  /// In en, this message translates to:
  /// **'If an account exists for {email}, we sent it a link to reset the password.'**
  String resetSent(String email);

  /// Button that returns to sign-in after sending a reset link.
  ///
  /// In en, this message translates to:
  /// **'Back to sign in'**
  String get resetBackToSignIn;

  /// Title of the display name screen shown once after sign-up.
  ///
  /// In en, this message translates to:
  /// **'What should we call you?'**
  String get displayNameOnboardingTitle;

  /// Explains what the display name is for.
  ///
  /// In en, this message translates to:
  /// **'Other Members of your Lists see this name.'**
  String get displayNameExplanation;

  /// Title of the screen that changes the display name.
  ///
  /// In en, this message translates to:
  /// **'Display name'**
  String get displayNameEditTitle;

  /// Label of the display name field.
  ///
  /// In en, this message translates to:
  /// **'Display name'**
  String get fieldDisplayName;

  /// Confirms the display name during onboarding.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get displayNameContinue;

  /// Saves a changed display name.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get displayNameSave;

  /// Validation: display name blank.
  ///
  /// In en, this message translates to:
  /// **'Enter a name.'**
  String get errorDisplayNameRequired;

  /// Validation: display name over 50 characters.
  ///
  /// In en, this message translates to:
  /// **'Use 50 characters or fewer.'**
  String get errorDisplayNameTooLong;

  /// Display name has characters that can't be used (e.g. control characters), or the server rejected it.
  ///
  /// In en, this message translates to:
  /// **'That name can\'t be used. Try another.'**
  String get errorDisplayNameInvalid;

  /// Title of the Lists screen (the home screen), which lists the User's Lists.
  ///
  /// In en, this message translates to:
  /// **'Your Lists'**
  String get listsTitle;

  /// Lists screen when the User has no Lists.
  ///
  /// In en, this message translates to:
  /// **'No Lists yet'**
  String get listsEmptyTitle;

  /// Lists screen empty state explanation.
  ///
  /// In en, this message translates to:
  /// **'Lists you create or are invited to will show up here.'**
  String get listsEmptyBody;

  /// Tooltip of the button that opens the User menu (display name, sign out).
  ///
  /// In en, this message translates to:
  /// **'User menu'**
  String get userMenu;

  /// User menu item.
  ///
  /// In en, this message translates to:
  /// **'Change display name'**
  String get userMenuChangeDisplayName;

  /// User menu item that opens the server status screen.
  ///
  /// In en, this message translates to:
  /// **'Server status'**
  String get userMenuServerStatus;

  /// User menu item that signs out.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get userMenuSignOut;

  /// Shown while the app is starting or loading the signed-in User.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get loading;

  /// Shown after sign-in when the signed-in User could not be loaded from the server and nothing is stored on the device.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t load your details.'**
  String get userLoadFailed;

  /// Retries loading the signed-in User.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get userLoadRetry;

  /// Tooltip of the button that closes a bottom sheet.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get sheetClose;

  /// Button on the Lists screen that starts creating a List.
  ///
  /// In en, this message translates to:
  /// **'New list'**
  String get listsNew;

  /// Caption under the number of unchecked Items on a List's card, e.g. '9 to buy'.
  ///
  /// In en, this message translates to:
  /// **'to buy'**
  String get listsToBuy;

  /// Accessible label of the sign on a List's card when it has no unchecked Items.
  ///
  /// In en, this message translates to:
  /// **'Nothing to buy'**
  String get listsNothingToBuy;

  /// Subtitle of a List the User owns and hasn't shared.
  ///
  /// In en, this message translates to:
  /// **'Only you'**
  String get listsOnlyYou;

  /// Subtitle of a List shared with one other Member.
  ///
  /// In en, this message translates to:
  /// **'Shared with {name}'**
  String listsSharedWithOne(String name);

  /// Subtitle of a List shared with two other Members.
  ///
  /// In en, this message translates to:
  /// **'Shared with {first} and {second}'**
  String listsSharedWithTwo(String first, String second);

  /// Subtitle of a List the User owns and shared; count is the other Members.
  ///
  /// In en, this message translates to:
  /// **'Shared with {count, plural, =1{1 person} other{{count} people}}'**
  String listsSharedWithPeople(int count);

  /// Subtitle of a List another User owns and shared with the User (the User is an Editor).
  ///
  /// In en, this message translates to:
  /// **'Shared with you'**
  String get listsSharedWithYou;

  /// Title of the sheet that creates a List.
  ///
  /// In en, this message translates to:
  /// **'New list'**
  String get listsNewSheetTitle;

  /// Label of the List name field.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get fieldListName;

  /// Button that creates the List.
  ///
  /// In en, this message translates to:
  /// **'Create list'**
  String get listsCreate;

  /// Tooltip of the button on a List's card that opens its options (rename, delete).
  ///
  /// In en, this message translates to:
  /// **'Options for {name}'**
  String listsOptions(String name);

  /// List option that renames the List.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get listsRename;

  /// Title of the sheet that renames a List.
  ///
  /// In en, this message translates to:
  /// **'Rename list'**
  String get listsRenameSheetTitle;

  /// Button that saves a List's new name.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get listsSave;

  /// List option that deletes the List (the Owner can restore it for 30 days).
  ///
  /// In en, this message translates to:
  /// **'Delete list'**
  String get listsDelete;

  /// Toast after deleting a List; it has an Undo action.
  ///
  /// In en, this message translates to:
  /// **'“{name}” deleted'**
  String listsDeleted(String name);

  /// Toast action that restores the List just deleted.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get listsUndo;

  /// Button that restores a deleted List.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get listsRestore;

  /// Toast after restoring a deleted List.
  ///
  /// In en, this message translates to:
  /// **'“{name}” restored'**
  String listsRestored(String name);

  /// Title of the screen of Lists the User deleted and can still restore, and the menu item that opens it.
  ///
  /// In en, this message translates to:
  /// **'Recently deleted'**
  String get listsRecentlyDeleted;

  /// Explanation at the top of the Recently deleted screen; days is the restore window.
  ///
  /// In en, this message translates to:
  /// **'Deleted Lists can be restored for {days} days. After that they\'re gone for good.'**
  String listsRecentlyDeletedExplanation(int days);

  /// Recently deleted screen when there is nothing to restore; days is the restore window.
  ///
  /// In en, this message translates to:
  /// **'Nothing deleted in the last {days} days.'**
  String listsRecentlyDeletedEmpty(int days);

  /// How long a deleted List can still be restored.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =0{Gone today} =1{1 day left} other{{days} days left}}'**
  String listsDaysLeft(int days);

  /// Validation: List name blank.
  ///
  /// In en, this message translates to:
  /// **'Enter a name.'**
  String get errorListNameRequired;

  /// Validation: List name too long; max is the longest allowed.
  ///
  /// In en, this message translates to:
  /// **'Use {max} characters or fewer.'**
  String errorListNameTooLong(int max);

  /// List name has characters that can't be used (e.g. control characters), or the server rejected it.
  ///
  /// In en, this message translates to:
  /// **'That name can\'t be used. Try another.'**
  String get errorListNameInvalid;

  /// Creating or restoring a List failed because the User already owns the most Lists allowed (limit).
  ///
  /// In en, this message translates to:
  /// **'You\'ve reached the limit of {limit} Lists. Delete one to create another.'**
  String errorListLimit(int limit);

  /// Creating or restoring a List failed because the User reached the List limit, when the server did not report the number.
  ///
  /// In en, this message translates to:
  /// **'You\'ve reached the limit of Lists. Delete one to create another.'**
  String get errorListLimitGeneric;

  /// The List is gone for good, or the User is no longer a Member.
  ///
  /// In en, this message translates to:
  /// **'This List is no longer available.'**
  String get errorListNotFound;

  /// Renaming failed because the List was deleted meanwhile (e.g. on another device); its Owner can still restore it.
  ///
  /// In en, this message translates to:
  /// **'This List was deleted. You can restore it from Recently deleted.'**
  String get errorListDeleted;

  /// Restoring failed because the List is gone: its restore window passed, it was purged, or the User lost access. The app can't tell which.
  ///
  /// In en, this message translates to:
  /// **'This List is no longer available and can\'t be restored.'**
  String get errorListNotRestorable;

  /// Under a List's name on its screen: how many Items are still to buy and how many are checked.
  ///
  /// In en, this message translates to:
  /// **'{toBuy} to buy, {inBasket} in the basket'**
  String listToBuyInBasket(int toBuy, int inBasket);

  /// Heading of the Checked Items on a List's screen.
  ///
  /// In en, this message translates to:
  /// **'In the basket'**
  String get listInTheBasket;

  /// Removes every Checked Item from the List, keeping them in its Item history.
  ///
  /// In en, this message translates to:
  /// **'Clear checked'**
  String get listClearChecked;

  /// The bar at the bottom of a List's screen that opens Add items.
  ///
  /// In en, this message translates to:
  /// **'Add an item'**
  String get listAddAnItem;

  /// Who checked an Item In the basket, when it was the signed-in User.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get listCheckedByYou;

  /// Screen reader hint on an Item tag: tapping it marks the Item as bought.
  ///
  /// In en, this message translates to:
  /// **'Check'**
  String get itemCheck;

  /// Screen reader hint on a Checked Item: tapping it puts the Item back to buy.
  ///
  /// In en, this message translates to:
  /// **'Uncheck'**
  String get itemUncheck;

  /// Screen reader hint on a tag of an Item on the List, on Add items (under Matches, or in the row of the newest Items): tapping it opens that Item.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get itemOpen;

  /// Heading on Add items over the Items whose names match what was typed.
  ///
  /// In en, this message translates to:
  /// **'Matches'**
  String get addItemsMatches;

  /// Heading on Add items, before anything is typed, over the most recent distinct names from the List's Item history.
  ///
  /// In en, this message translates to:
  /// **'Bought before'**
  String get addItemsBoughtBefore;

  /// Screen reader hint on Add items on the tag of an Item from the List's Item history (tapping it adds it to the List again, as last bought), or under Matches of an Item In the basket (tapping it puts it back to buy).
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get itemAddAgain;

  /// Label of the search field on Add items.
  ///
  /// In en, this message translates to:
  /// **'Search items'**
  String get addItemsSearch;

  /// Closes Add items and returns to the List.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get addItemsDone;

  /// Action on Add items that opens the New item sheet with the search text as its name.
  ///
  /// In en, this message translates to:
  /// **'Add “{name}” as a new item'**
  String addItemsAddAsNew(String name);

  /// Title of the sheet that adds a new Item.
  ///
  /// In en, this message translates to:
  /// **'New item'**
  String get newItemTitle;

  /// Label of the new Item's name field.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get newItemName;

  /// Label of the new Item's quantity and unit.
  ///
  /// In en, this message translates to:
  /// **'How much'**
  String get newItemHowMuch;

  /// Screen reader label of the quantity value in the stepper.
  ///
  /// In en, this message translates to:
  /// **'Quantity'**
  String get newItemQuantity;

  /// Stepper button that lowers the quantity.
  ///
  /// In en, this message translates to:
  /// **'Less'**
  String get newItemLess;

  /// Stepper button that raises the quantity.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get newItemMore;

  /// Placeholder of the new Item's note field.
  ///
  /// In en, this message translates to:
  /// **'Add a note, like “ripe ones”'**
  String get newItemNoteHint;

  /// Button that adds the new Item to the List.
  ///
  /// In en, this message translates to:
  /// **'Add to {list}'**
  String newItemAddTo(String list);

  /// The unit 'un' (counted pieces) on its chip.
  ///
  /// In en, this message translates to:
  /// **'units'**
  String get unitUn;

  /// Kilograms.
  ///
  /// In en, this message translates to:
  /// **'kg'**
  String get unitKg;

  /// Grams.
  ///
  /// In en, this message translates to:
  /// **'g'**
  String get unitG;

  /// Litres.
  ///
  /// In en, this message translates to:
  /// **'L'**
  String get unitL;

  /// Millilitres.
  ///
  /// In en, this message translates to:
  /// **'ml'**
  String get unitMl;

  /// Packs.
  ///
  /// In en, this message translates to:
  /// **'pack'**
  String get unitPack;

  /// Toast action that brings back the Item just removed.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get itemUndo;

  /// Validation: Item name blank.
  ///
  /// In en, this message translates to:
  /// **'Enter a name.'**
  String get errorItemNameRequired;

  /// Validation: Item name too long.
  ///
  /// In en, this message translates to:
  /// **'Use {max} characters or fewer.'**
  String errorItemNameTooLong(int max);

  /// Validation: the typed quantity isn't a positive number the app accepts.
  ///
  /// In en, this message translates to:
  /// **'Use a number above zero, like 2 or 1.5.'**
  String get errorItemQuantityInvalid;

  /// Pill on a List while the phone is offline (Figma 13 List offline), with how many changes wait to reach the server.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Offline} =1{Offline · 1 change waiting to sync} other{Offline · {count} changes waiting to sync}}'**
  String listOffline(int count);

  /// Subtitle of a List with no Items (Figma 15 Empty list), and what Add items shows in place of the newest Items when there are none to buy.
  ///
  /// In en, this message translates to:
  /// **'Nothing to buy yet'**
  String get listNothingToBuyYet;

  /// Heading of a List with no Items.
  ///
  /// In en, this message translates to:
  /// **'Start your list'**
  String get listEmptyTitle;

  /// Body of a List with no Items.
  ///
  /// In en, this message translates to:
  /// **'Add what you need. Everyone on this list sees it right away.'**
  String get listEmptyBody;

  /// Title of the Opened item sheet.
  ///
  /// In en, this message translates to:
  /// **'Edit item'**
  String get itemEditTitle;

  /// Saves the edits to an Item.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get itemSave;

  /// Who added the Item, on the Opened item sheet.
  ///
  /// In en, this message translates to:
  /// **'Added by {name}'**
  String itemAddedBy(String name);

  /// The signed-in User added the Item.
  ///
  /// In en, this message translates to:
  /// **'Added by you'**
  String get itemAddedByYou;

  /// Who checked the Item, on the Opened item sheet.
  ///
  /// In en, this message translates to:
  /// **'Checked by {name}'**
  String itemCheckedBy(String name);

  /// The signed-in User checked the Item.
  ///
  /// In en, this message translates to:
  /// **'Checked by you'**
  String get itemCheckedByYou;

  /// Removes the Item from the List.
  ///
  /// In en, this message translates to:
  /// **'Remove item'**
  String get itemRemove;

  /// Toast after removing an Item; it has an Undo action.
  ///
  /// In en, this message translates to:
  /// **'{item} removed'**
  String itemRemoved(String item);

  /// Toast (Figma 13b): a change to an Item that someone else removed was not saved.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t save “{name}”. It was removed.'**
  String itemRejectedRemoved(String name);

  /// Toast: a change was not saved because its List was deleted or the User left it.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t save “{name}”. The list is no longer available.'**
  String itemRejectedListGone(String name);

  /// Toast: Clear checked left this Item on the List because someone put it back to buy meanwhile.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t clear “{name}”. It’s no longer checked.'**
  String itemRejectedNotChecked(String name);

  /// Toast: the server refused a change made on this device, which was undone.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t save “{name}”.'**
  String itemRejected(String name);

  /// Title of the Item limit sheet (Figma 14).
  ///
  /// In en, this message translates to:
  /// **'This list is full'**
  String get itemLimitTitle;

  /// Body of the Item limit sheet, when the List has no Checked Items.
  ///
  /// In en, this message translates to:
  /// **'A list can hold up to {max} items. Remove ones you no longer need to make room.'**
  String itemLimitBody(int max);

  /// Body of the Item limit sheet when the List has Checked Items: the sheet then offers Clear checked.
  ///
  /// In en, this message translates to:
  /// **'A list can hold up to {max} items. Clear checked items, or remove ones you no longer need, to make room.'**
  String itemLimitBodyClearChecked(int max);

  /// Title of Share list (06), and the tooltip of its button on a List.
  ///
  /// In en, this message translates to:
  /// **'Share list'**
  String get shareTitle;

  /// Heading over the Share QR code; list is the List's name.
  ///
  /// In en, this message translates to:
  /// **'Scan to join {list}'**
  String shareScanToJoin(String list);

  /// Accessible label of the Share QR code.
  ///
  /// In en, this message translates to:
  /// **'QR code to join {list}'**
  String shareQrLabel(String list);

  /// Under the Share QR code; date is the day the link expires, e.g. 3 December.
  ///
  /// In en, this message translates to:
  /// **'Anyone who opens this link can add and check off items. The link stops working on {date}.'**
  String shareLinkExplanation(String date);

  /// Button that opens the system share sheet with the Share link.
  ///
  /// In en, this message translates to:
  /// **'Share link'**
  String get shareLinkButton;

  /// Turns the List's Share link off, so nobody new can join with it.
  ///
  /// In en, this message translates to:
  /// **'Turn off link'**
  String get shareTurnOffLink;

  /// Share list with no active link (06b); list is the List's name.
  ///
  /// In en, this message translates to:
  /// **'Share {list}'**
  String shareTurnOnTitle(String list);

  /// Share list with no active link (06b).
  ///
  /// In en, this message translates to:
  /// **'Turn on a link and send it to anyone you shop with. Whoever opens it can join and add and check off items. It works for 7 days, and you can turn it off at any time.'**
  String get shareTurnOnExplanation;

  /// Makes a Share link for the List (06b).
  ///
  /// In en, this message translates to:
  /// **'Turn on link'**
  String get shareTurnOnLink;

  /// Share list when the active link was made on another phone (06c); date is when it expires.
  ///
  /// In en, this message translates to:
  /// **'A link is on until {date}'**
  String shareElsewhereTitle(String date);

  /// Share list when the active link was made on another phone (06c).
  ///
  /// In en, this message translates to:
  /// **'It was made on another phone, so it can\'t be shown here. To share from this phone, make a new link: the old one stops working.'**
  String get shareElsewhereExplanation;

  /// Makes a new Share link in place of one made on another phone (06c).
  ///
  /// In en, this message translates to:
  /// **'Make a new link'**
  String get shareMakeNewLink;

  /// Heading over the Members on Share list.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 member} other{{count} members}}'**
  String shareMemberCount(int count);

  /// Top bar of the Share link landing (16).
  ///
  /// In en, this message translates to:
  /// **'Join a list'**
  String get shareLinkTitle;

  /// Share link landing (16): owner is the List's Owner, list its name.
  ///
  /// In en, this message translates to:
  /// **'{owner} shared {list} with you'**
  String shareLinkHeading(String owner, String list);

  /// Share link landing (16).
  ///
  /// In en, this message translates to:
  /// **'Join to add and check off items with the people on this list.'**
  String get shareLinkBody;

  /// Makes the User an Editor of the List (16).
  ///
  /// In en, this message translates to:
  /// **'Join'**
  String get shareLinkJoin;

  /// Leaves the Share link landing without joining (16).
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get shareLinkNotNow;

  /// Message after joining a List through a Share link.
  ///
  /// In en, this message translates to:
  /// **'You joined {list}'**
  String shareLinkJoined(String list);

  /// Share link landing when the link stopped working (16b).
  ///
  /// In en, this message translates to:
  /// **'This link doesn\'t work any more'**
  String get shareLinkStoppedTitle;

  /// 16b: the link is more than 7 days old.
  ///
  /// In en, this message translates to:
  /// **'It expired 7 days after {owner} made it. Ask them for a new link to join {list}.'**
  String shareLinkExpired(String owner, String list);

  /// 16b: the Owner turned the link off.
  ///
  /// In en, this message translates to:
  /// **'{owner} turned this link off. Ask them for a new one.'**
  String shareLinkRevoked(String owner);

  /// 16b: the Owner made a new link in place of this one.
  ///
  /// In en, this message translates to:
  /// **'{owner} made a newer link. Ask them for it.'**
  String shareLinkReplaced(String owner);

  /// Joining a List with the most Members allowed.
  ///
  /// In en, this message translates to:
  /// **'{list} already has {limit} members, the most a list can have.'**
  String shareLinkListFull(String list, int limit);

  /// 16b: the List the link is for was deleted.
  ///
  /// In en, this message translates to:
  /// **'The owner deleted this list.'**
  String get shareLinkListDeleted;

  /// 16b: no List has this link.
  ///
  /// In en, this message translates to:
  /// **'This link doesn\'t belong to any list. Check that you copied all of it.'**
  String get shareLinkNotFound;

  /// Leaves a stopped Share link for the Lists screen (16b).
  ///
  /// In en, this message translates to:
  /// **'Go to your lists'**
  String get shareGoToLists;

  /// Toast (Figma 19): the Owner removed the User from this List.
  ///
  /// In en, this message translates to:
  /// **'You were removed from “{name}”.'**
  String listRemovedFrom(String name);

  /// Toast (Figma 19): the Owner removed the User from a List whose name is not cached on the device.
  ///
  /// In en, this message translates to:
  /// **'You were removed from a list.'**
  String get listRemovedFromGeneric;

  /// Toast (Figma 22): the Owner deleted this List or their account.
  ///
  /// In en, this message translates to:
  /// **'“{name}” was deleted by its owner.'**
  String listDeletedByOwner(String name);

  /// Toast (Figma 22): the Owner deleted a List whose name is not cached on the device.
  ///
  /// In en, this message translates to:
  /// **'A list was deleted by its owner.'**
  String get listDeletedByOwnerGeneric;

  /// Shown instead of a display name inside 'Added by ...' / 'Checked by ...' when that User is no longer a Member of the List.
  ///
  /// In en, this message translates to:
  /// **'former member'**
  String get formerMember;

  /// Who checked an Item In the basket when that User is no longer a Member of the List.
  ///
  /// In en, this message translates to:
  /// **'Former member'**
  String get listCheckedByFormerMember;

  /// Title of the Editor's Members screen (18), and tooltip of the overlapping Member avatars on a List's top bar.
  ///
  /// In en, this message translates to:
  /// **'Members'**
  String get membersTitle;

  /// Heading over the Members on the Editor's Members screen (18).
  ///
  /// In en, this message translates to:
  /// **'{list} · {count, plural, =1{1 member} other{{count} members}}'**
  String membersListHeader(String list, int count);

  /// How a Member row labels the signed-in User.
  ///
  /// In en, this message translates to:
  /// **'{name} (you)'**
  String memberYou(String name);

  /// Role label on a Member row for the List's Owner.
  ///
  /// In en, this message translates to:
  /// **'Owner'**
  String get roleOwner;

  /// Role label on a Member row for an Editor.
  ///
  /// In en, this message translates to:
  /// **'Editor'**
  String get roleEditor;

  /// Tooltip of the subtle remove button on an Editor's row on Share list.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}'**
  String memberRemoveTooltip(String name);

  /// Calm caption beneath the Member rows on Share list explaining that the Owner cannot leave.
  ///
  /// In en, this message translates to:
  /// **'You own this list, so you can’t leave it. To get rid of it, delete it from Your lists.'**
  String get shareOwnerCannotLeaveNote;

  /// Title of the confirmation sheet when removing an Editor (Figma 17).
  ///
  /// In en, this message translates to:
  /// **'Remove {name}?'**
  String removeMemberTitle(String name);

  /// Body of the confirmation sheet when removing an Editor (Figma 17).
  ///
  /// In en, this message translates to:
  /// **'{name} will lose access to {listName}. Items they added stay on the list.'**
  String removeMemberBody(String name, String listName);

  /// Destructive action in the confirmation sheet that removes the Editor (Figma 17).
  ///
  /// In en, this message translates to:
  /// **'Remove {name}'**
  String removeMemberConfirm(String name);

  /// Title of the Share list card when the List is at its Member limit (Figma 06d).
  ///
  /// In en, this message translates to:
  /// **'This list is full'**
  String get shareListFullTitle;

  /// Body of the Share list card when the List is at its Member limit (Figma 06d).
  ///
  /// In en, this message translates to:
  /// **'A list can have up to {limit} members. Remove someone to let another person join.'**
  String shareListFullBody(int limit);

  /// Members header on Share list when the List is at its Member limit (Figma 06d).
  ///
  /// In en, this message translates to:
  /// **'{count} of {limit} members'**
  String shareMemberCountOfLimit(int count, int limit);

  /// Action on the Members screen (18) and Leave list sheet (18b) that ends the Editor's membership on the List.
  ///
  /// In en, this message translates to:
  /// **'Leave list'**
  String get membersLeaveList;

  /// Title of the Leave list confirmation sheet (18b).
  ///
  /// In en, this message translates to:
  /// **'Leave {list}?'**
  String membersLeaveTitle(String list);

  /// Body of the Leave list confirmation sheet (18b).
  ///
  /// In en, this message translates to:
  /// **'You’ll lose access to this list. Items you added stay on it.'**
  String get membersLeaveBody;

  /// Shown if the server reports that the Owner tried to leave a List.
  ///
  /// In en, this message translates to:
  /// **'You own this list, so you can’t leave it.'**
  String get errorOwnerCannotLeave;

  /// Title of the Account screen (08) and tooltip of the avatar button on Your Lists.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get accountTitle;

  /// Pill button on the Account User card that opens the display name screen.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get accountEdit;

  /// Account screen row that opens the in-app Privacy policy screen (21).
  ///
  /// In en, this message translates to:
  /// **'Privacy policy'**
  String get accountPrivacyPolicy;

  /// Destructive action on the Account screen (08) and Delete account sheet (20).
  ///
  /// In en, this message translates to:
  /// **'Delete account'**
  String get accountDelete;

  /// Section heading on Account (08) and title of the Language picker sheet (08b).
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get accountLanguage;

  /// Section heading over the Theme preview swatches on Account (08).
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get accountTheme;

  /// Option for Language and Theme that follows the device's system setting.
  ///
  /// In en, this message translates to:
  /// **'Phone setting'**
  String get accountPhoneSetting;

  /// Light mode Theme swatch label on Account (08).
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get accountThemeLight;

  /// Dark mode Theme swatch label on Account (08).
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get accountThemeDark;

  /// Subtitle under the Privacy policy title (21) showing when it was last updated.
  ///
  /// In en, this message translates to:
  /// **'Updated November 2026'**
  String get privacyUpdated;

  /// Privacy policy section heading.
  ///
  /// In en, this message translates to:
  /// **'What we collect'**
  String get privacyCollectTitle;

  /// Privacy policy section describing collected data.
  ///
  /// In en, this message translates to:
  /// **'Your email address, display name, Lists, Items, Item history, Memberships, and cryptographic hashes (SHA-256) of Share links — never the plaintext share token.'**
  String get privacyCollectBody;

  /// Privacy policy section heading.
  ///
  /// In en, this message translates to:
  /// **'How we use it'**
  String get privacyUseTitle;

  /// Privacy policy section describing how data is used.
  ///
  /// In en, this message translates to:
  /// **'Only to sign you in, sync your Lists across your devices (including offline), and share them with the Members you choose. We do not show ads, track you across other apps, or sell your data.'**
  String get privacyUseBody;

  /// Privacy policy section heading.
  ///
  /// In en, this message translates to:
  /// **'Where your data lives'**
  String get privacyStorageTitle;

  /// Privacy policy section describing storage location and international transfer.
  ///
  /// In en, this message translates to:
  /// **'Application data (User details, Lists, Items, Item history, and Memberships) is stored in PostgreSQL on Neon and processed on Google Cloud Run, both in São Paulo, Brazil. Firebase Authentication (Google) stores sign-in credentials and your email address in the United States. Telemetry and logs strip personal identifiers such as IP address and user-agent.'**
  String get privacyStorageBody;

  /// Privacy policy section heading.
  ///
  /// In en, this message translates to:
  /// **'Deleting your account'**
  String get privacyDeleteTitle;

  /// Privacy policy section describing retention and account deletion.
  ///
  /// In en, this message translates to:
  /// **'You can delete your account anytime in Account → Delete account with no waiting period. Your personal data, Firebase Authentication account, and every List you own are permanently deleted for everyone. Items you added or checked on other people’s Lists stay as “former member” without your name. Soft-deleted Lists are purged after 30 days, and Share links expire after 7 days.'**
  String get privacyDeleteBody;

  /// Privacy policy section heading.
  ///
  /// In en, this message translates to:
  /// **'Your rights (LGPD)'**
  String get privacyRightsTitle;

  /// Privacy policy section describing LGPD rights and contact email.
  ///
  /// In en, this message translates to:
  /// **'Under Brazil’s General Data Protection Law (LGPD — Law No. 13,709/2018), you can confirm processing, access or correct your data (including changing your display name in the app), request anonymization, deletion, or portability, and revoke consent. Contact privacy@cesta.tsantana.dev for privacy questions or requests.'**
  String get privacyRightsBody;

  /// Title of the Delete account confirmation bottom sheet (20).
  ///
  /// In en, this message translates to:
  /// **'Delete your account?'**
  String get deleteAccountTitle;

  /// Body of the Delete account confirmation bottom sheet (20).
  ///
  /// In en, this message translates to:
  /// **'Your account and personal data will be deleted permanently. Items you added to other people’s lists will stay as “former member”.'**
  String get deleteAccountBody;

  /// Heading of the owned-Lists warning card in the Delete account sheet (20).
  ///
  /// In en, this message translates to:
  /// **'These lists will be deleted for everyone:'**
  String get deleteAccountOwnedListsHeading;

  /// Shown in the Delete account sheet if the server rejects the session with 401.
  ///
  /// In en, this message translates to:
  /// **'Your session expired. Sign in again to delete your account.'**
  String get errorDeleteAccountUnauthenticated;
}

class _AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>['en', 'pt'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'pt':
      return AppLocalizationsPt();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
