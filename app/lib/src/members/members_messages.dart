import '../../l10n/app_localizations.dart';
import 'members.dart';

/// What to tell the User when a Membership operation didn't go through.
String membersFailureMessage(AppLocalizations l10n, MembersFailure failure) => switch (failure) {
  MembersOffline() => l10n.errorOffline,
  MembersRateLimited() => l10n.errorTooManyAttempts,
  MembersListGone() => l10n.errorListNotFound,
  MembersOwnerCannotLeave() => l10n.errorOwnerCannotLeave,
  MembersNotOwner() || MembersNotFound() || MembersCannotRemoveOwner() || MembersFailed() => l10n.errorUnknown,
};
