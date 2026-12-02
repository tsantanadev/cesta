/// The app's route paths, so a path changes in one place.
abstract final class Routes {
  static const splash = '/splash';
  static const welcome = '/welcome';
  static const signIn = '/sign-in';
  static const signUp = '/sign-up';
  static const resetPassword = '/reset-password';
  static const onboardingName = '/onboarding/name';
  static const home = '/';
  static const recentlyDeleted = '/lists/deleted';

  /// A List's screen (04).
  static String list(String listId) => '/lists/$listId';

  /// Add items (05) for a List.
  static String addItems(String listId) => '/lists/$listId/add';

  /// Share list (06) for a List.
  static String shareList(String listId) => '/lists/$listId/share';

  /// Members (18) for a List (Editor read-only view).
  static String listMembers(String listId) => '/lists/$listId/members';

  /// The landing a Share link opens (`https://cesta.tsantana.dev/join/<token>`).
  static String shareLink(String token) => '/join/$token';

  /// Whether [path] is one a link from outside the app opens, which is kept
  /// through sign-in.
  static bool isDeepLink(String path) => path.startsWith('/join/');
  static const account = '/account';
  static const privacyPolicy = '/account/privacy';
  static const changeDisplayName = '/me/name';
  static const serverStatus = '/server-status';
}
