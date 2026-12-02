import 'package:dio/dio.dart';

import '../api/generated/cesta_api.dart';
import '../api/network.dart';
import '../db/app_database.dart';

/// What an operation on Share links came to: [SharingDone] with its value, or
/// a [SharingFailure].
sealed class SharingResult<T> {
  const SharingResult();
}

final class SharingDone<T> extends SharingResult<T> {
  const SharingDone(this.value);

  final T value;
}

/// Why a Share link operation didn't go through.
sealed class SharingFailure extends SharingResult<Never> {
  const SharingFailure();
}

final class SharingOffline extends SharingFailure {
  const SharingOffline();
}

final class SharingRateLimited extends SharingFailure {
  const SharingRateLimited();
}

final class SharingFailed extends SharingFailure {
  const SharingFailed();
}

/// The List is gone, deleted, or the User no longer owns it.
final class SharingListGone extends SharingFailure {
  const SharingListGone();
}

/// The Share link can't be used to join: [reason] says why.
final class ShareLinkUnusable extends SharingFailure {
  const ShareLinkUnusable(this.reason, {this.owner, this.list, this.limit});

  final ShareLinkProblem reason;

  /// Who made the link and its List, when known.
  final String? owner;
  final String? list;

  /// The most Members a List can have, when [reason] is [ShareLinkProblem.listFull].
  final int? limit;
}

/// Why a Share link can't be used to join.
enum ShareLinkProblem { notFound, listDeleted, listFull, expired, revoked, replaced }

/// What a usable Share link opens: the List and its Owner.
final class LinkPreview {
  const LinkPreview({
    required this.listId,
    required this.listName,
    required this.ownerName,
    required this.alreadyMember,
  });

  final String listId;
  final String listName;
  final String ownerName;
  final bool alreadyMember;
}

/// Where a List's Share link stands, as Share list shows it.
sealed class LinkState {
  const LinkState();
}

/// No link works now (06b).
final class NoLink extends LinkState {
  const NoLink();
}

/// A link made on this phone works until [expiresAt] (06).
final class LinkHere extends LinkState {
  const LinkHere({required this.url, required this.expiresAt});

  final String url;
  final DateTime expiresAt;
}

/// A link made on another phone works until [expiresAt]: its URL isn't known
/// here, because the server keeps only its hash (06c).
final class LinkElsewhere extends LinkState {
  const LinkElsewhere({required this.expiresAt});

  final DateTime expiresAt;
}

/// Share links: the Owner makes, shows and turns off a List's link; anyone
/// signed in looks one up and joins its List. They need the network
/// (ADR-0001). The URL of a link this phone made is kept in [_db], since the
/// server can't give it back.
class Sharing {
  Sharing({required this._api, required this._db});

  final ApiClient _api;
  final AppDatabase _db;

  /// Where List [listId]'s Share link stands. Owner only.
  Future<SharingResult<LinkState>> stateOf(String listId) => _load(() async {
    return switch (await _api.getShareLink(listId: listId)) {
      GetShareLink200(value: ShareLinkState(active: true, :final expiresAt?)) => SharingDone(
        await _here(listId, expiresAt),
      ),
      GetShareLink200() => SharingDone(await _none(listId)),
      GetShareLink404() || GetShareLink403() || GetShareLink409() => const SharingListGone(),
      GetShareLink429() => const SharingRateLimited(),
      GetShareLink400() || GetShareLink401() => const SharingFailed(),
    };
  });

  /// The link this phone made, if it is the one active until [expiresAt].
  Future<LinkState> _here(String listId, DateTime expiresAt) async {
    final made = await _db.readMadeShareLink(listId);
    // The local database keeps times to the second; the server's are finer.
    if (made != null && made.expiresAt.difference(expiresAt).abs() < const Duration(seconds: 1)) {
      return LinkHere(url: made.url, expiresAt: expiresAt);
    }
    return LinkElsewhere(expiresAt: expiresAt);
  }

  Future<LinkState> _none(String listId) async {
    await _db.forgetMadeShareLink(listId);
    return const NoLink();
  }

  /// Makes a new Share link for List [listId], turning off the previous one.
  Future<SharingResult<LinkState>> turnOn(String listId) => _load(() async {
    switch (await _api.createShareLink(listId: listId)) {
      case CreateShareLink201(value: ShareLink(:final url, :final expiresAt)):
        await _db.saveMadeShareLink(listId, url: url, expiresAt: expiresAt);
        return SharingDone(LinkHere(url: url, expiresAt: expiresAt));
      case CreateShareLink404() || CreateShareLink403() || CreateShareLink409():
        return const SharingListGone();
      case CreateShareLink429():
        return const SharingRateLimited();
      case CreateShareLink400() || CreateShareLink401():
        return const SharingFailed();
    }
  });

  /// Turns off List [listId]'s Share link.
  Future<SharingResult<LinkState>> turnOff(String listId) => _load(() async {
    return switch (await _api.revokeShareLink(listId: listId)) {
      RevokeShareLink200() => SharingDone(await _none(listId)),
      RevokeShareLink404() || RevokeShareLink403() || RevokeShareLink409() => const SharingListGone(),
      RevokeShareLink429() => const SharingRateLimited(),
      RevokeShareLink400() || RevokeShareLink401() => const SharingFailed(),
    };
  });

  /// The List the Share link with [token] is for, or [ShareLinkUnusable] when
  /// the link can't be used to join.
  Future<SharingResult<LinkPreview>> lookup(String token) => _load(() async {
    return switch (await _api.lookupShareLink(body: ShareLinkToken(token: token))) {
      LookupShareLink200(:final value) => _previewResult(value),
      LookupShareLink404() || LookupShareLink400() => const ShareLinkUnusable(ShareLinkProblem.notFound),
      LookupShareLink409() => const ShareLinkUnusable(ShareLinkProblem.listDeleted),
      LookupShareLink429() => const SharingRateLimited(),
      LookupShareLink401() => const SharingFailed(),
    };
  });

  static SharingResult<LinkPreview> _previewResult(ShareLinkPreview preview) {
    if (!preview.alreadyMember) {
      final stopped = switch (preview.state) {
        ShareLinkPreviewState.works => null,
        ShareLinkPreviewState.expired => ShareLinkProblem.expired,
        ShareLinkPreviewState.revoked => ShareLinkProblem.revoked,
        ShareLinkPreviewState.replaced => ShareLinkProblem.replaced,
      };
      if (stopped != null) {
        return ShareLinkUnusable(stopped, owner: preview.owner.displayName, list: preview.listName);
      }
    }
    return SharingDone(
      LinkPreview(
        listId: preview.listId,
        listName: preview.listName,
        ownerName: preview.owner.displayName,
        alreadyMember: preview.alreadyMember,
      ),
    );
  }

  /// Makes the User an Editor of the List the Share link with [token] is for,
  /// and returns it.
  Future<SharingResult<ListSummary>> join(String token) => _load(() async {
    return switch (await _api.joinShareLink(body: ShareLinkToken(token: token))) {
      JoinShareLink200(:final value) => SharingDone(value),
      JoinShareLink404() || JoinShareLink400() => const ShareLinkUnusable(ShareLinkProblem.notFound),
      JoinShareLink409(:final value) => ShareLinkUnusable(switch (value.code) {
        ApiErrorCode.listFull => ShareLinkProblem.listFull,
        ApiErrorCode.shareLinkExpired => ShareLinkProblem.expired,
        ApiErrorCode.shareLinkRevoked => ShareLinkProblem.revoked,
        ApiErrorCode.shareLinkReplaced => ShareLinkProblem.replaced,
        _ => ShareLinkProblem.listDeleted,
      }, limit: value.limit),
      JoinShareLink429() => const SharingRateLimited(),
      JoinShareLink401() => const SharingFailed(),
    };
  });

  Future<SharingResult<T>> _load<T>(Future<SharingResult<T>> Function() call) async {
    try {
      return await call();
    } on DioException catch (e) {
      return isOffline(e) ? const SharingOffline() : const SharingFailed();
    }
  }
}
