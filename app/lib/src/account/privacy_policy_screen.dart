import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../routes.dart';
import '../ui/components.dart';

/// In-app Privacy policy screen (Figma "21 Privacy policy" 55:6144). Works
/// fully offline using localized copy aligned with `/privacy`.
class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return CesPageScaffold(
      title: l10n.accountPrivacyPolicy,
      subtitle: l10n.privacyUpdated,
      onBack: () => context.canPop() ? context.pop() : context.go(Routes.account),
      children: [
        CesDocumentCard(
          sections: [
            CesDocumentSection(title: l10n.privacyCollectTitle, body: l10n.privacyCollectBody),
            CesDocumentSection(title: l10n.privacyUseTitle, body: l10n.privacyUseBody),
            CesDocumentSection(title: l10n.privacyStorageTitle, body: l10n.privacyStorageBody),
            CesDocumentSection(title: l10n.privacyDeleteTitle, body: l10n.privacyDeleteBody),
            CesDocumentSection(title: l10n.privacyRightsTitle, body: l10n.privacyRightsBody),
          ],
        ),
      ],
    );
  }
}
