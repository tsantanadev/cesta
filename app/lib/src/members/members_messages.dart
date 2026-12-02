import '../../l10n/app_localizations.dart';
import '../api/generated/cesta_api.dart';
import 'members.dart';

/// What to tell the User when a Membership operation didn't go through.
String membersFailureMessage(AppLocalizations l10n, MembersFailure failure) => switch (failure) {
  MembersOffline() => l10n.errorOffline,
  MembersRateLimited() => l10n.errorTooManyAttempts,
  MembersListGone() => l10n.errorListNotFound,
  MembersOwnerCannotLeave() => l10n.errorOwnerCannotLeave,
  MembersNotOwner() || MembersNotFound() || MembersCannotRemoveOwner() || MembersFailed() => l10n.errorUnknown,
};

/// How a Member's [role] is labelled on Members and Share list.
String memberRoleLabel(AppLocalizations l10n, Role role) => switch (role) {
  Role.owner => l10n.roleOwner,
  Role.editor => l10n.roleEditor,
};

/// How [member] is named in a Member list: with "(you)" when they are the
/// signed-in User ([myId]).
String memberDisplayName(AppLocalizations l10n, MemberSummary member, String? myId) =>
    member.id == myId ? l10n.memberYou(member.displayName) : member.displayName;

/// The Members to show for a List: the live/cached [members] stream when loaded,
/// falling back to the summary's [list] members until then.
List<MemberSummary> shownMembers(List<MemberSummary> members, ListSummary? list) =>
    members.isNotEmpty ? members : (list?.members ?? const []);
