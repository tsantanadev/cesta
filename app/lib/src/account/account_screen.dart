import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../lists/lists_controller.dart';
import '../routes.dart';
import '../session/session_controller.dart';
import '../ui/components.dart';
import 'delete_account_sheet.dart';
import 'language_sheet.dart';
import 'preferences_controller.dart';

/// Account screen (Figma "08 Account" 24:794): display name with Edit,
/// Language, Theme, Recently deleted, Privacy policy, Sign out, and Delete
/// account.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key, required this.session, required this.lists, required this.preferences});

  final SessionController session;
  final ListsController lists;
  final PreferencesController preferences;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  Future<void> _openRecentlyDeleted() async {
    await context.push(Routes.recentlyDeleted);
    await widget.lists.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([widget.session, widget.lists, widget.preferences]),
      builder: (context, _) {
        final displayName = widget.session.user?.displayName ?? '';
        final languageLabel = widget.preferences.selectedLanguage?.nativeName ?? l10n.accountPhoneSetting;
        return CesPageScaffold(
          title: l10n.accountTitle,
          onBack: () => context.canPop() ? context.pop() : context.go(Routes.home),
          children: [
            CesAccountSections(
              sections: [
                [
                  CesUserCard(
                    label: l10n.fieldDisplayName,
                    displayName: displayName,
                    editLabel: l10n.accountEdit,
                    onEdit: () => unawaited(context.push(Routes.changeDisplayName)),
                  ),
                ],
                [
                  CesPreferenceSection(
                    title: l10n.accountLanguage,
                    child: CesDropdownCard(
                      semanticsLabel: l10n.accountLanguage,
                      value: languageLabel,
                      onPressed: () => unawaited(showLanguageSheet(context, preferences: widget.preferences)),
                    ),
                  ),
                ],
                [
                  CesPreferenceSection(
                    title: l10n.accountTheme,
                    child: CesThemePicker(
                      selected: widget.preferences.themeMode,
                      onChanged: widget.preferences.setThemeMode,
                      systemLabel: l10n.accountPhoneSetting,
                      lightLabel: l10n.accountThemeLight,
                      darkLabel: l10n.accountThemeDark,
                    ),
                  ),
                ],
                [
                  CesActionCard(
                    icon: CesIcons.recentlyDeleted,
                    label: l10n.listsRecentlyDeleted,
                    onPressed: () => unawaited(_openRecentlyDeleted()),
                  ),
                  CesActionCard(
                    icon: CesIcons.privacy,
                    label: l10n.accountPrivacyPolicy,
                    onPressed: () => unawaited(context.push(Routes.privacyPolicy)),
                  ),
                ],
                [
                  CesActionCard(label: l10n.userMenuSignOut, onPressed: () => unawaited(widget.session.signOut())),
                  CesActionCard(
                    icon: CesIcons.delete,
                    label: l10n.accountDelete,
                    destructive: true,
                    onPressed: () =>
                        unawaited(showDeleteAccountSheet(context, session: widget.session, lists: widget.lists)),
                  ),
                ],
              ],
            ),
          ],
        );
      },
    );
  }
}
