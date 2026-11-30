import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;

import '../api/generated/cesta_api.dart';
import '../api/network.dart';
import '../db/app_database.dart';
import '../lists/lists_controller.dart';
import '../sync/outbox.dart';

/// How many Members a List can have, the Owner included, until the server
/// says otherwise.
const defaultMaxMembersPerList = 20;

/// Active Members of a List and the server's configured Member limit.
final class ListMembers {
  const ListMembers({required this.members, required this.maxMembers});

  /// Active Members of the List, Owner first and then Editors by joinedAt ascending.
  final List<MemberSummary> members;

  /// The configured maximum number of Members a List can have, including the Owner.
  final int maxMembers;

  bool get isFull => members.length >= maxMembers;
}

/// What a Membership operation came to: [MembersDone] with its value, or a
/// [MembersFailure].
sealed class MembersResult<T> {
  const MembersResult();
}

final class MembersDone<T> extends MembersResult<T> {
  const MembersDone(this.value);

  final T value;
}

/// Why a Membership operation didn't go through.
sealed class MembersFailure extends MembersResult<Never> {
  const MembersFailure();
}

final class MembersOffline extends MembersFailure {
  const MembersOffline();
}

final class MembersRateLimited extends MembersFailure {
  const MembersRateLimited();
}

final class MembersFailed extends MembersFailure {
  const MembersFailed();
}

/// The List is gone, deleted, or the User is no longer a Member.
final class MembersListGone extends MembersFailure {
  const MembersListGone();
}

/// The User does not own the List.
final class MembersNotOwner extends MembersFailure {
  const MembersNotOwner();
}

/// The target User is no longer an active Member of the List.
final class MembersNotFound extends MembersFailure {
  const MembersNotFound();
}

/// The List's Owner cannot be removed.
final class MembersCannotRemoveOwner extends MembersFailure {
  const MembersCannotRemoveOwner();
}

/// The List's Owner cannot leave; they can only delete the List.
final class MembersOwnerCannotLeave extends MembersFailure {
  const MembersOwnerCannotLeave();
}

/// Manages the Members of Lists: loading active Members, removing an Editor
/// (Owner only), and leaving a List (Editor only). Writes need the network
/// (ADR-0001); cached Members in [_db] keep screens working offline.
class Members {
  Members({required this._api, required this._db, required this._outbox, required this._lists});

  final ApiClient _api;
  final AppDatabase _db;
  final ChangeOutbox _outbox;
  final ListsController _lists;

  final _maxMembers = ValueNotifier(defaultMaxMembersPerList);

  /// How many Members a List can have, the Owner included: the server's
  /// limit as it last reported it since the app started, else the server's
  /// default. A full List then still shows full when its Members can't load.
  ValueListenable<int> get maxMembers => _maxMembers;

  /// Watches the cached active Members of List [listId], Owner first and then
  /// Editors by joinedAt ascending.
  Stream<List<MemberSummary>> watch(String listId) => _db.watchKnownListMembers(listId);

  /// Loads the active Members of List [listId] and the Member limit from the
  /// server, updating the local cache and [ListsController].
  Future<MembersResult<ListMembers>> load(String listId) => _call(() async {
    return switch (await _api.listMembers(listId: listId)) {
      ListMembers200(:final value) => await _cacheMembers(listId, value),
      ListMembers404() || ListMembers409() => const MembersListGone(),
      ListMembers429() => const MembersRateLimited(),
      ListMembers400() || ListMembers401() => const MembersFailed(),
    };
  });

  /// Removes Editor [userId] from List [listId] (Owner only), updating the
  /// local cache and [ListsController].
  Future<MembersResult<void>> remove(String listId, String userId) => _call(() async {
    return switch (await _api.removeMember(listId: listId, userId: userId)) {
      RemoveMember204() => await _dropMember(listId, userId, const MembersDone<void>(null)),
      RemoveMember404(:final value) when value.code == ApiErrorCode.memberNotFound => await _dropMember(
        listId,
        userId,
        const MembersNotFound(),
      ),
      RemoveMember404() => const MembersListGone(),
      RemoveMember403() => const MembersNotOwner(),
      RemoveMember409(:final value) when value.code == ApiErrorCode.cannotRemoveOwner =>
        const MembersCannotRemoveOwner(),
      RemoveMember409() => const MembersListGone(),
      RemoveMember429() => const MembersRateLimited(),
      RemoveMember400() || RemoveMember401() => const MembersFailed(),
    };
  });

  /// Ends the signed-in Editor's membership on List [listId], forgetting the
  /// List and all of its local data (Items, history, Members, outbox, Share link).
  Future<MembersResult<void>> leave(String listId) => _call(() async {
    return switch (await _api.leaveList(listId: listId)) {
      LeaveList204() => await _forgetList(listId, const MembersDone<void>(null)),
      LeaveList404() => await _forgetList(listId, const MembersListGone()),
      LeaveList409(:final value) when value.code == ApiErrorCode.ownerCannotLeave => const MembersOwnerCannotLeave(),
      LeaveList409() => await _forgetList(listId, const MembersListGone()),
      LeaveList429() => const MembersRateLimited(),
      LeaveList400() || LeaveList401() => const MembersFailed(),
    };
  });

  Future<MembersResult<ListMembers>> _cacheMembers(String listId, ListMembersResponse response) async {
    await _db.saveKnownListMembers(listId, response.members);
    _lists.membersUpdated(listId, response.members);
    _maxMembers.value = response.maxMembers;
    return MembersDone(ListMembers(members: response.members, maxMembers: response.maxMembers));
  }

  Future<MembersResult<void>> _dropMember(String listId, String userId, MembersResult<void> result) async {
    final remaining = await _db.removeKnownListMember(listId, userId);
    _lists.membersUpdated(listId, remaining);
    return result;
  }

  Future<MembersResult<void>> _forgetList(String listId, MembersResult<void> result) async {
    await _db.transaction(() async {
      await _outbox.dropList(listId);
      await _db.forgetListData(listId);
    });
    _lists.changed(gone: {listId}, toBuy: const {});
    return result;
  }

  void dispose() => _maxMembers.dispose();

  Future<MembersResult<T>> _call<T>(Future<MembersResult<T>> Function() call) async {
    try {
      return await call();
    } on DioException catch (e) {
      return isOffline(e) ? const MembersOffline() : const MembersFailed();
    }
  }
}
