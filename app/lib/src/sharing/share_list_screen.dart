import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../l10n/app_localizations.dart';
import '../api/generated/cesta_api.dart';
import '../lists/lists_controller.dart';
import '../ui/components.dart';
import 'sharing.dart';
import 'sharing_messages.dart';

/// Share list (Figma "06 Share list" 4:365), opened by the Owner from a List:
/// the List's Share link as a Share QR code with Share link (06); Turn on
/// link when none works (06b); or, for a link made on another phone, its
/// expiry and Make a new link (06c). Then how many Members the List has, and
/// Turn off link while a link works.
class ShareListScreen extends StatefulWidget {
  const ShareListScreen({super.key, required this.listId, required this.lists, required this.sharing});

  final String listId;
  final ListsController lists;
  final Sharing sharing;

  @override
  State<ShareListScreen> createState() => _ShareListScreenState();
}

class _ShareListScreenState extends State<ShareListScreen> {
  /// Null while loading, or when loading failed ([_failure] says why).
  LinkState? _link;
  SharingFailure? _failure;

  /// Whether a change to the link is on its way.
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  ListSummary? get _list => widget.lists.lists.where((l) => l.id == widget.listId).firstOrNull;

  Future<void> _load() async {
    final result = await widget.sharing.stateOf(widget.listId);
    if (!mounted) return;
    setState(() {
      switch (result) {
        case SharingDone(value: final link):
          _link = link;
          _failure = null;
        case final SharingFailure failure:
          _failure = failure;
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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: widget.lists,
      builder: (context, _) {
        final list = _list;
        final link = _link;
        return Scaffold(
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              children: [
                CesCloseBar(title: l10n.shareTitle, onClose: () => context.pop()),
                if (_failure case final failure? when link == null) ...[
                  CesMessage(tone: CesMessageTone.error, text: sharingFailureMessage(l10n, failure)),
                  const SizedBox(height: 16),
                  CesButton(label: l10n.userLoadRetry, onPressed: () => unawaited(_retry())),
                ] else if (link == null)
                  CesProgress(label: l10n.loading)
                else ...[
                  _card(l10n, link, list?.name ?? ''),
                  if (list != null)
                    CesMembersHeader(
                      title: l10n.shareMemberCount(list.memberCount),
                      actionLabel: link is NoLink ? null : l10n.shareTurnOffLink,
                      onAction: _busy ? null : () => unawaited(_change(widget.sharing.turnOff)),
                    ),
                ],
              ],
            ),
          ),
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
