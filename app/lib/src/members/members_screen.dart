import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../api/generated/cesta_api.dart';
import '../lists/lists_controller.dart';
import '../routes.dart';
import '../session/session_controller.dart';
import '../ui/components.dart';
import 'members.dart';
import 'members_messages.dart';

/// Read-only Members screen for an Editor (Figma "18 Members" 51:4859):
/// shows the List's Members and Roles, and lets the Editor leave the List.
class MembersScreen extends StatefulWidget {
  const MembersScreen({
    super.key,
    required this.listId,
    required this.session,
    required this.lists,
    required this.members,
  });

  final String listId;
  final SessionController session;
  final ListsController lists;
  final Members members;

  @override
  State<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<MembersScreen> {
  List<MemberSummary> _members = const [];
  MembersFailure? _failure;
  bool _leaving = false;
  StreamSubscription<List<MemberSummary>>? _membersSub;

  @override
  void initState() {
    super.initState();
    _members = _list?.members ?? const [];
    _membersSub = widget.members.watch(widget.listId).listen((ms) {
      if (ms.isNotEmpty) {
        setState(() {
          _members = ms;
          _failure = null;
        });
      }
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_membersSub?.cancel());
    super.dispose();
  }

  ListSummary? get _list => widget.lists.lists.where((l) => l.id == widget.listId).firstOrNull;

  Future<void> _load() async {
    final result = await widget.members.load(widget.listId);
    if (!mounted) return;
    setState(() {
      switch (result) {
        case MembersDone(value: final loaded):
          _members = loaded.members;
          _failure = null;
        case final MembersFailure failure:
          _failure = failure;
      }
    });
  }

  Future<void> _retry() async {
    setState(() => _failure = null);
    await _load();
  }

  /// Opens the Leave list confirmation sheet (Figma "18b Leave list" 53:5313).
  void _confirmLeave(String listName) {
    final l10n = AppLocalizations.of(context);
    unawaited(
      showCesItemSheet(
        context,
        title: l10n.membersLeaveTitle(listName),
        closeTooltip: l10n.sheetClose,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CesSheetText(l10n.membersLeaveBody),
            const CesItemSheetGap(),
            CesSheetItem(
              icon: CesIcons.signOut,
              label: l10n.membersLeaveList,
              destructive: true,
              onTap: () => unawaited(_leave()),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _leave() async {
    setState(() => _leaving = true);
    final result = await widget.members.leave(widget.listId);
    if (!mounted) return;
    switch (result) {
      case MembersDone() || MembersListGone():
        context.go(Routes.home);
      case final MembersFailure failure:
        setState(() => _leaving = false);
        showCesToast(context, message: membersFailureMessage(AppLocalizations.of(context), failure));
    }
  }

  String _roleLabel(AppLocalizations l10n, Role role) => switch (role) {
    Role.owner => l10n.roleOwner,
    Role.editor => l10n.roleEditor,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final myId = widget.session.user?.id;
    return ListenableBuilder(
      listenable: widget.lists,
      builder: (context, _) {
        final listName = _list?.name ?? '';
        final shown = _members.isNotEmpty ? _members : (_list?.members ?? const <MemberSummary>[]);
        return CesCloseScaffold(
          title: l10n.membersTitle,
          onClose: () => context.canPop() ? context.pop() : context.go(Routes.list(widget.listId)),
          children: [
            if (_failure case final failure? when shown.isEmpty) ...[
              const CesGap.sm(),
              CesMessage(tone: CesMessageTone.error, text: membersFailureMessage(l10n, failure)),
              const CesGap.md(),
              CesButton(label: l10n.userLoadRetry, onPressed: () => unawaited(_retry())),
            ] else if (shown.isEmpty)
              CesProgress(label: l10n.loading)
            else ...[
              CesMembersHeader(
                title: listName.isNotEmpty
                    ? l10n.membersListHeader(listName, shown.length)
                    : l10n.shareMemberCount(shown.length),
              ),
              const CesGap.sm(),
              for (final (index, member) in shown.indexed)
                CesMemberRow(
                  key: ValueKey(member.id),
                  initials: initialsOf(member.displayName),
                  name: member.id == myId ? l10n.memberYou(member.displayName) : member.displayName,
                  role: _roleLabel(l10n, member.role),
                  avatarIndex: index,
                ),
              const CesGap.lg(),
              CesDestructiveCard(
                label: l10n.membersLeaveList,
                icon: CesIcons.signOut,
                busy: _leaving,
                onPressed: () => _confirmLeave(listName),
              ),
            ],
          ],
        );
      },
    );
  }
}
