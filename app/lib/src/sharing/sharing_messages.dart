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

/// What to tell the User when something about a Share link didn't go
/// through. [owner] and [list] name who made the link and its List, when known.
String sharingFailureMessage(AppLocalizations l10n, SharingFailure failure, {String? owner, String? list}) =>
    switch (failure) {
      SharingOffline() => l10n.errorOffline,
      SharingRateLimited() => l10n.errorTooManyAttempts,
      SharingFailed() => l10n.errorUnknown,
      SharingListGone() => l10n.errorListNotFound,
      ShareLinkUnusable(:final reason, :final limit) => shareLinkProblemMessage(
        l10n,
        reason,
        owner: owner,
        list: list,
        limit: limit,
      ),
    };

/// Why the Share link can't be used to join, in the words of the landing (16b).
String shareLinkProblemMessage(
  AppLocalizations l10n,
  ShareLinkProblem problem, {
  String? owner,
  String? list,
  int? limit,
}) => switch (problem) {
  ShareLinkProblem.notFound => l10n.shareLinkNotFound,
  ShareLinkProblem.listDeleted => l10n.shareLinkListDeleted,
  ShareLinkProblem.listFull => l10n.shareLinkListFull(list ?? '', limit ?? 20),
  ShareLinkProblem.expired => l10n.shareLinkExpired(owner ?? '', list ?? ''),
  ShareLinkProblem.revoked => l10n.shareLinkRevoked(owner ?? ''),
  ShareLinkProblem.replaced => l10n.shareLinkReplaced(owner ?? ''),
};
