import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../ui/components.dart';
import 'preferences_controller.dart';

/// Opens the scalable Language picker bottom sheet (Figma "08b Language"
/// 79:7034, "08c Language, many languages" 80:7204): pinned localized `Phone
/// setting` row, 1 dp divider, and scrollable native-named languages.
Future<void> showLanguageSheet(BuildContext context, {required PreferencesController preferences}) =>
    showCesPickerSheet(
      context,
      builder: (sheetContext) {
        final l10n = AppLocalizations.of(sheetContext);
        final activeTag = preferences.languageTag;
        return CesPickerSheet(
          title: l10n.accountLanguage,
          closeTooltip: l10n.sheetClose,
          pinnedOption: CesPickerOption(
            label: l10n.accountPhoneSetting,
            selected: activeTag == null,
            onTap: () => preferences.setLanguageTag(null),
          ),
          options: [
            for (final language in supportedLanguages)
              CesPickerOption(
                label: language.nativeName,
                selected: activeTag == language.tag,
                onTap: () => preferences.setLanguageTag(language.tag),
              ),
          ],
        );
      },
    );
