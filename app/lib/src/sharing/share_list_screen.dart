import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../l10n/app_localizations.dart';
import '../api/generated/cesta_api.dart';
import '../lists/lists_controller.dart';
import '../members/members.dart';
import '../members/members_messages.dart';
import '../session/session_controller.dart';
import '../ui/components.dart';
import 'sharing.dart';
import 'sharing_messages.dart';

/// Share list (Figma "06 Share list" 4:365), opened by the Owner from a List:
/// the List's Share link as a Share QR code with Share link (06); Turn on
/// link when none works (06b); or, for a link made on another phone, its
/// expiry and Make a new link (06c). Then the List's Members with Roles,
/// Turn off link while a link works, and the Owner delete-only note.
class ShareListScreen extends StatefulWidget {
  const ShareListScreen({
    super.key,
    required this.listId,
    required this.session,
    required this.lists,
    required this.sharing,
    required this.members,
  });

  final String listId;
  final SessionController session;
  final ListsController lists;
  final Sharing sharing;
  final Members members;

  @override
  State<ShareListScreen> createState() => _ShareListScreenState();
}

class _ShareListScreenState extends State<ShareListScreen> {
  /// Null while loading, or when loading failed ([_failure] says why).
  LinkState? _link;
  SharingFailure? _failure;
  List<MemberSummary> _members = const [];
  int? _maxMembers;
  StreamSubscription<List<MemberSummary>>? _membersSub;

  /// Whether a change to the link is on its way.
  bool _busy = false;

  /// The Member currently being removed, if any.
  String? _removingUserId;

  @override
  void initState() {
    super.initState();
    _membersSub = widget.members.watch(widget.listId).listen((ms) => setState(() => _members = ms));
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_membersSub?.cancel());
    super.dispose();
  }

  ListSummary? get _list => widget.lists.lists.where((l) => l.id == widget.listId).firstOrNull;

  List<MemberSummary> get _shownMembers => _members.isNotEmpty ? _members : (_list?.members ?? const []);

  Future<void> _load() async {
    final (sharingResult, membersResult) = await (
      widget.sharing.stateOf(widget.listId),
      widget.members.load(widget.listId),
    ).wait;
    if (!mounted) return;
    setState(() {
      switch (sharingResult) {
        case SharingDone(value: final link):
          _link = link;
          _failure = null;
        case final SharingFailure failure:
          _failure = failure;
      }
      if (membersResult case MembersDone(:final value)) {
        _members = value.members;
        _maxMembers = value.maxMembers;
      }
    });
  }

  Future<void> _retry() async {
    setState(() => _failure = null);
    await _load();
  }

  /// Runs [change] (turning the link on or off) and shows where the link stands after it.
  Future<void> _change(Future<SharingResult<LinkState>> Function(String listId) change) async {
    setState(() => _busy = true);
    final result = await change(widget.listId);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result case SharingDone(value: final link)) _link = link;
    });
    if (result case final SharingFailure failure) {
      showCesToast(context, message: sharingFailureMessage(AppLocalizations.of(context), failure));
    }
  }

  Future<void> _shareLink(String url) => SharePlus.instance.share(ShareParams(text: url));

  /// Opens "17 Remove member" and removes [member] if the Owner confirms.
  Future<void> _confirmRemove(MemberSummary member, String listName) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showCesConfirmSheet(
      context,
      title: l10n.removeMemberTitle(member.displayName),
      body: l10n.removeMemberBody(member.displayName, listName),
      confirmLabel: l10n.removeMemberConfirm(member.displayName),
      closeTooltip: l10n.sheetClose,
    );
    if (!confirmed || !mounted) return;
    setState(() => _removingUserId = member.id);
    final result = await widget.members.remove(widget.listId, member.id);
    if (!mounted) return;
    setState(() => _removingUserId = null);
    if (result case final MembersFailure failure when failure is! MembersNotFound) {
      showCesToast(context, message: membersFailureMessage(AppLocalizations.of(context), failure));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([widget.lists, widget.session]),
      builder: (context, _) {
        final list = _list;
        final link = _link;
        final members = _shownMembers;
        final myId = widget.session.user?.id;
        final memberCount = members.isNotEmpty ? members.length : list?.memberCount;
        final maxMembers = _maxMembers;
        final isFull = maxMembers != null && memberCount != null && memberCount >= maxMembers;
        return CesCloseScaffold(
          title: l10n.shareTitle,
          onClose: () => context.pop(),
          children: [
            if (_failure case final failure? when link == null) ...[
              CesMessage(tone: CesMessageTone.error, text: sharingFailureMessage(l10n, failure)),
              const CesGap.md(),
              CesButton(label: l10n.userLoadRetry, onPressed: () => unawaited(_retry())),
            ] else if (link == null)
              CesProgress(label: l10n.loading)
            else ...[
              if (isFull)
                CesShareCard(
                  title: l10n.shareListFullTitle,
                  body: l10n.shareListFullBody(maxMembers),
                  actions: const [],
                )
              else
                _card(l10n, link, list?.name ?? ''),
              if (memberCount != null)
                CesMembersHeader(
                  title: isFull
                      ? l10n.shareMemberCountOfLimit(memberCount, maxMembers)
                      : l10n.shareMemberCount(memberCount),
                  actionLabel: link is NoLink ? null : l10n.shareTurnOffLink,
                  onAction: _busy ? null : () => unawaited(_change(widget.sharing.turnOff)),
                ),
              for (final (i, member) in members.indexed)
                CesMemberRow(
                  key: ValueKey(member.id),
                  initials: initialsOf(member.displayName),
                  displayName: member.id == myId ? l10n.memberYou(member.displayName) : member.displayName,
                  roleLabel: member.role == Role.owner ? l10n.roleOwner : l10n.roleEditor,
                  colorIndex: i,
                  removeTooltip: member.role == Role.editor ? l10n.memberRemoveTooltip(member.displayName) : null,
                  onRemove: member.role == Role.editor && _removingUserId != member.id
                      ? () => unawaited(_confirmRemove(member, list?.name ?? ''))
                      : null,
                ),
              CesMembersNote(l10n.shareOwnerCannotLeaveNote),
            ],
          ],
        );
      },
    );
  }

  Widget _card(AppLocalizations l10n, LinkState link, String listName) {
    final locale = Localizations.localeOf(context);
    void turnOn() => unawaited(_change(widget.sharing.turnOn));
    return switch (link) {
      LinkHere(:final url, :final expiresAt) => CesShareCard(
        leading: CesShareQrCode(data: url, semanticLabel: l10n.shareQrLabel(listName)),
        title: l10n.shareScanToJoin(listName),
        body: l10n.shareLinkExplanation(linkDay(expiresAt, locale)),
        actions: [
          CesButton(label: l10n.shareLinkButton, icon: CesIcons.share, onPressed: () => unawaited(_shareLink(url))),
        ],
      ),
      LinkElsewhere(:final expiresAt) => CesShareCard(
        title: l10n.shareElsewhereTitle(linkDay(expiresAt, locale)),
        body: l10n.shareElsewhereExplanation,
        actions: [CesButton(label: l10n.shareMakeNewLink, icon: CesIcons.link, busy: _busy, onPressed: turnOn)],
      ),
      NoLink() => CesShareCard(
        title: l10n.shareTurnOnTitle(listName),
        body: l10n.shareTurnOnExplanation,
        actions: [CesButton(label: l10n.shareTurnOnLink, icon: CesIcons.link, busy: _busy, onPressed: turnOn)],
      ),
    };
  }
}
