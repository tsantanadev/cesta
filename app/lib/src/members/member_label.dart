import '../sync/outbox.dart' show Actor;

/// How the app names a User an Item mentions (who added, checked or cleared
/// it) to the signed-in User.
enum MemberLabel {
  /// The signed-in User themselves.
  you,

  /// A User who is no longer a Member of the List (they left or were removed).
  formerMember,

  /// An active Member, by their display name.
  name,
}

/// How to name [user] to the signed-in User [myId]; [formerMember] is what the
/// server said of them for that List.
MemberLabel memberLabel(Actor user, {required bool formerMember, required String? myId}) => switch (user) {
  _ when user.id == myId => MemberLabel.you,
  _ when formerMember => MemberLabel.formerMember,
  _ => MemberLabel.name,
};
