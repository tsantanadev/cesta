import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../ui/components.dart';
import 'item_form.dart';
import 'items_store.dart';

/// Whether [userId] should be labelled as a former Member: true when the server
/// flagged [formerMember] or when local active Members for the List are loaded
/// and [userId] is not among them.
bool isFormerMember(String userId, {required bool formerMember, required Set<String> activeMemberIds}) =>
    formerMember || (activeMemberIds.isNotEmpty && !activeMemberIds.contains(userId));

/// Opens [item] to edit or remove it (Figma "12 Opened item" 38:2519), from a
/// List's screen or from Matches on Add items. Removing shows a Toast with
/// Undo (Figma "12b Item removed" 38:2667).
void showOpenedItem(
  BuildContext context, {
  required ItemsStore items,
  required ShownItem item,
  required Actor me,
  Set<String> activeMemberIds = const {},
}) {
  final l10n = AppLocalizations.of(context);
  final addedByFormer = isFormerMember(
    item.addedBy.id,
    formerMember: item.addedByFormerMember,
    activeMemberIds: activeMemberIds,
  );
  unawaited(
    showCesItemSheet(
      context,
      title: l10n.itemEditTitle,
      closeTooltip: l10n.sheetClose,
      child: ItemForm(
        submitLabel: l10n.itemSave,
        initial: item.details,
        details: [
          if (item.addedBy.id == me.id)
            l10n.itemAddedByYou
          else if (addedByFormer)
            l10n.itemAddedBy(l10n.formerMember)
          else
            l10n.itemAddedBy(item.addedBy.displayName),
          if (item.checkedBy case final checkedBy?)
            if (checkedBy.id == me.id)
              l10n.itemCheckedByYou
            else if (isFormerMember(
              checkedBy.id,
              formerMember: item.checkedByFormerMember,
              activeMemberIds: activeMemberIds,
            ))
              l10n.itemCheckedBy(l10n.formerMember)
            else
              l10n.itemCheckedBy(checkedBy.displayName),
        ],
        onSubmit: (draft) => unawaited(items.update(item, by: me, details: draft)),
        onRemove: () => unawaited(_remove(context, items, item, me)),
      ),
    ),
  );
}

/// Removes [item], with Undo. The removal syncs once the Toast closes, so
/// Undo never has to re-add it.
Future<void> _remove(BuildContext context, ItemsStore items, ShownItem item, Actor me) async {
  final undoWindow = Completer<void>();
  await items.remove(itemId: item.id, listId: item.listId, by: me, undoableUntil: undoWindow.future);
  if (!context.mounted) {
    undoWindow.complete();
    return;
  }
  final l10n = AppLocalizations.of(context);
  final toast = showCesToast(
    context,
    message: l10n.itemRemoved(item.name),
    actionLabel: l10n.itemUndo,
    onAction: () => unawaited(items.restore(item, by: me)),
  );
  unawaited(toast.closed.then((_) => undoWindow.complete()));
}
