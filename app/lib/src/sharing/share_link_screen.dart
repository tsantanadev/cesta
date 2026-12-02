import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../lists/lists_controller.dart';
import '../routes.dart';
import '../ui/components.dart';
import 'sharing.dart';
import 'sharing_messages.dart';

/// The Share link landing (Figma "16 Share link landing"), opened from a
/// Share link: who shared which List, with Join and Not now. A link that
/// stopped working says why and leads to the Lists (16b). A Member of the
/// List goes straight to it.
class ShareLinkScreen extends StatefulWidget {
  const ShareLinkScreen({super.key, required this.token, required this.lists, required this.sharing});

  final String token;
  final ListsController lists;
  final Sharing sharing;

  @override
  State<ShareLinkScreen> createState() => _ShareLinkScreenState();
}

class _ShareLinkScreenState extends State<ShareLinkScreen> {
  LinkPreview? _preview;

  /// Why the link can't be looked up or joined, if it can't.
  SharingFailure? _failure;
  bool _loading = true;
  bool _joining = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failure = null;
    });
    final result = await widget.sharing.lookup(widget.token);
    if (!mounted) return;
    if (result case SharingDone(value: LinkPreview(alreadyMember: true, :final listId))) {
      final failure = await widget.lists.ensureLoaded(listId);
      if (!mounted) return;
      if (failure == null) {
        context.go(Routes.list(listId));
        return;
      }
      setState(() {
        _loading = false;
        _failure = switch (failure) {
          ListOffline() => const SharingOffline(),
          ListRateLimited() => const SharingRateLimited(),
          _ => const SharingFailed(),
        };
      });
      return;
    }
    setState(() {
      _loading = false;
      switch (result) {
        case SharingDone(value: final preview):
          _preview = preview;
        case final SharingFailure failure:
          _failure = failure;
      }
    });
  }

  Future<void> _join() async {
    setState(() {
      _joining = true;
      _failure = null;
    });
    final result = await widget.sharing.join(widget.token);
    if (result case SharingDone(value: final list)) await widget.lists.joined(list);
    if (!mounted) return;
    switch (result) {
      case SharingDone(value: final list):
        showCesToast(context, message: AppLocalizations.of(context).shareLinkJoined(list.name));
        context.go(Routes.list(list.id));
      case final SharingFailure failure:
        setState(() {
          _joining = false;
          _failure = failure;
        });
    }
  }

  void _goToLists() => context.go(Routes.home);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return CesCloseScaffold(
      title: l10n.shareLinkTitle,
      onClose: _goToLists,
      children: [if (_loading) CesProgress(label: l10n.loading) else _card(l10n)],
    );
  }

  Widget _card(AppLocalizations l10n) {
    final preview = _preview;
    final failure = _failure;
    final goToLists = CesButton(label: l10n.shareGoToLists, onPressed: _goToLists);

    // The link can't be used: it stopped working, or its List is gone or full.
    if (failure case final ShareLinkUnusable unusable) {
      return CesShareCard(
        title: l10n.shareLinkStoppedTitle,
        body: shareLinkProblemMessage(l10n, unusable, preview: preview),
        actions: [goToLists],
      );
    }

    // Couldn't be looked up (offline, rate limited, ...): say so and offer to retry.
    if (preview == null) {
      return CesShareCard(
        title: l10n.shareLinkTitle,
        body: sharingFailureMessage(l10n, failure ?? const SharingFailed()),
        actions: [
          CesButton(label: l10n.userLoadRetry, onPressed: () => unawaited(_load())),
          CesButton.outline(label: l10n.shareGoToLists, onPressed: _goToLists),
        ],
      );
    }

    return CesShareCard(
      leading: CesAvatar(initials: initialsOf(preview.ownerName)),
      title: l10n.shareLinkHeading(preview.ownerName, preview.listName),
      body: l10n.shareLinkBody,
      actions: [
        if (failure != null) CesMessage(tone: CesMessageTone.error, text: sharingFailureMessage(l10n, failure)),
        CesButton(label: l10n.shareLinkJoin, icon: CesIcons.check, busy: _joining, onPressed: () => unawaited(_join())),
        CesButton.outline(label: l10n.shareLinkNotNow, onPressed: _goToLists),
      ],
    );
  }
}
