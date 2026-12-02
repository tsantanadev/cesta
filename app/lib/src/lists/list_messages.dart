import '../../l10n/app_localizations.dart';
import '../api/generated/cesta_api.dart';
import '../names.dart';
import 'lists_controller.dart';

/// Sharing subtitle for [list] relative to the signed-in User [myId], e.g.
/// "Only you", "Shared with Ana", "Shared with 5 people".
String listSharingSummary(AppLocalizations l10n, ListSummary list, String? myId) {
  if (list.memberCount <= 1) return l10n.listsOnlyYou;
  final otherCount = list.memberCount - 1;
  final others = [
    for (final m in list.members)
      if (m.id != myId) m.displayName,
  ];
  if (otherCount == 1 && others.length == 1) return l10n.listsSharedWithOne(others[0]);
  if (otherCount == 2 && others.length == 2) return l10n.listsSharedWithTwo(others[0], others[1]);
  if (others.isEmpty && list.role == Role.editor) return l10n.listsSharedWithYou;
  return l10n.listsSharedWithPeople(otherCount);
}

/// What to tell the User when a change to their Lists didn't go through.
String listFailureMessage(AppLocalizations l10n, ListFailure failure) => switch (failure) {
  ListInvalidName() => l10n.errorListNameInvalid,
  ListLimitReached(:final limit?) => l10n.errorListLimit(limit),
  ListLimitReached(limit: null) => l10n.errorListLimitGeneric,
  ListNotFound() => l10n.errorListNotFound,
  ListDeleted() => l10n.errorListDeleted,
  ListNotRestorable() => l10n.errorListNotRestorable,
  ListRateLimited() => l10n.errorTooManyAttempts,
  ListOffline() => l10n.errorOffline,
  ListFailed() => l10n.errorUnknown,
};

String? validateListName(AppLocalizations l10n, String? value) =>
    switch (checkName(value ?? '', maxLength: maxListNameLength)) {
      null => null,
      NameProblem.blank => l10n.errorListNameRequired,
      NameProblem.tooLong => l10n.errorListNameTooLong(maxListNameLength),
      NameProblem.invalidCharacters => l10n.errorListNameInvalid,
    };
