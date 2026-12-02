import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../api/generated/cesta_api.dart';
import '../routes.dart';
import '../session/session_controller.dart';
import '../ui/components.dart';
import 'list_messages.dart';
import 'list_name_form.dart';
import 'lists_controller.dart';

/// Home: the Lists the User owns or was shared, and the User menu.
class ListsScreen extends StatefulWidget {
  const ListsScreen({super.key, required this.session, required this.lists});

  final SessionController session;
  final ListsController lists;

  @override
  State<ListsScreen> createState() => _ListsScreenState();
}

class _ListsScreenState extends State<ListsScreen> {
  ListsController get _lists => widget.lists;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  /// Reloads the Lists. Offline the cached ones just stay; any other failure
  /// is shown, as the session's own requests do.
  Future<void> _refresh() async {
    final failure = await _lists.refresh();
    if (!mounted || failure == null || failure == ListFailure.offline) return;
    showCesToast(context, message: listFailureMessage(AppLocalizations.of(context), failure));
  }

  void _openAccount() => unawaited(context.push(Routes.account));

  void _create() {
    final l10n = AppLocalizations.of(context);
    final id = ListsController.newListId(); // one per sheet, so retries don't duplicate
    unawaited(
      showCesFormSheet(
        context,
        title: l10n.listsNewSheetTitle,
        closeTooltip: l10n.sheetClose,
        child: ListNameForm(submitLabel: l10n.listsCreate, onSubmit: (name) => _lists.create(id, name)),
      ),
    );
  }

  void _openOptions(ListSummary list) {
    final l10n = AppLocalizations.of(context);
    unawaited(
      showCesSheet(
        context,
        title: list.name,
        closeTooltip: l10n.sheetClose,
        items: [
          CesSheetItem(icon: CesIcons.edit, label: l10n.listsRename, onTap: () => _rename(list)),
          CesSheetItem(
            icon: CesIcons.delete,
            label: l10n.listsDelete,
            destructive: true,
            onTap: () => unawaited(_delete(list)),
          ),
        ],
      ),
    );
  }

  void _rename(ListSummary list) {
    final l10n = AppLocalizations.of(context);
    unawaited(
      showCesFormSheet(
        context,
        title: l10n.listsRenameSheetTitle,
        closeTooltip: l10n.sheetClose,
        child: ListNameForm(
          initialName: list.name,
          submitLabel: l10n.listsSave,
          onSubmit: (name) => _lists.rename(list, name),
        ),
      ),
    );
  }

  Future<void> _delete(ListSummary list) async {
    final failure = await _lists.delete(list);
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    if (failure != null) {
      showCesToast(context, message: listFailureMessage(l10n, failure));
      return;
    }
    showCesToast(
      context,
      message: l10n.listsDeleted(list.name),
      actionLabel: l10n.listsUndo,
      onAction: () => unawaited(_undoDelete(list)),
    );
  }

  Future<void> _undoDelete(ListSummary list) async {
    final failure = await _lists.restore(list.id);
    if (!mounted || failure == null) return;
    showCesToast(context, message: listFailureMessage(AppLocalizations.of(context), failure));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([_lists, widget.session]),
      builder: (context, _) {
        final myId = widget.session.user?.id;
        return CesHomeScaffold(
          brand: l10n.appTitle,
          title: l10n.listsTitle,
          actions: [
            CesAvatarButton(
              initials: initialsOf(widget.session.user?.displayName ?? ''),
              tooltip: l10n.accountTitle,
              onPressed: _openAccount,
            ),
          ],
          empty: _lists.loaded
              ? CesEmptyState(icon: CesIcons.basket, title: l10n.listsEmptyTitle, body: l10n.listsEmptyBody)
              : const SizedBox.shrink(),
          items: [
            for (final list in _lists.lists)
              CesListCard(
                key: ValueKey(list.id),
                name: list.name,
                subtitle: listSharingSummary(l10n, list, myId),
                footer: list.members.isNotEmpty
                    ? CesAvatarStack(
                        names: [for (final m in list.members) m.displayName],
                        totalCount: list.memberCount,
                        onCard: true,
                      )
                    : null,
                onTap: () => unawaited(context.push(Routes.list(list.id))),
                action: list.role == Role.owner
                    ? CesIconButton(
                        icon: CesIcons.more,
                        tooltip: l10n.listsOptions(list.name),
                        compact: true,
                        onPressed: () => _openOptions(list),
                      )
                    : null,
                trailing: [
                  CesCountSign(
                    count: list.uncheckedItemCount,
                    caption: l10n.listsToBuy,
                    nothingLabel: l10n.listsNothingToBuy,
                  ),
                ],
              ),
          ],
          floatingAction: CesFab(label: l10n.listsNew, icon: CesIcons.plus, onPressed: _create),
        );
      },
    );
  }
}
