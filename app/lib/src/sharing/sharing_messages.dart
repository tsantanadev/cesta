import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart' show Locale;

import '../../l10n/app_localizations.dart';
import 'sharing.dart';

/// The day a Share link stops working, as Share list writes it: "3 December",
/// or "3 de dezembro" in Portuguese.
String linkDay(DateTime expiresAt, Locale locale) {
  final day = expiresAt.toLocal();
  return locale.languageCode == 'pt'
      ? DateFormat("d 'de' MMMM", 'pt').format(day)
      : DateFormat('d MMMM', locale.toLanguageTag()).format(day);
}

/// What to tell the User when something about a Share link didn't go through.
String sharingFailureMessage(AppLocalizations l10n, SharingFailure failure) => switch (failure) {
  SharingOffline() => l10n.errorOffline,
  SharingRateLimited() => l10n.errorTooManyAttempts,
  SharingFailed() => l10n.errorUnknown,
  SharingListGone() => l10n.errorListNotFound,
  final ShareLinkUnusable unusable => shareLinkProblemMessage(l10n, unusable),
};

/// Why the Share link can't be used to join, in the words of the landing (16b).
String shareLinkProblemMessage(AppLocalizations l10n, ShareLinkUnusable failure, {LinkPreview? preview}) {
  final owner = failure.owner ?? preview?.ownerName ?? '';
  final list = failure.list ?? preview?.listName ?? '';
  return switch (failure.reason) {
    ShareLinkProblem.notFound => l10n.shareLinkNotFound,
    ShareLinkProblem.listDeleted => l10n.shareLinkListDeleted,
    ShareLinkProblem.listFull => l10n.shareLinkListFull(list, failure.limit ?? 20),
    ShareLinkProblem.expired => l10n.shareLinkExpired(owner, list),
    ShareLinkProblem.revoked => l10n.shareLinkRevoked(owner),
    ShareLinkProblem.replaced => l10n.shareLinkReplaced(owner),
  };
}
