import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../api/generated/cesta_api.dart';
import '../lists/list_messages.dart';
import '../lists/lists_controller.dart';
import '../session/session_controller.dart';
import '../ui/components.dart';

/// Opens the Delete account confirmation bottom sheet (Figma "20 Delete
/// account" 55:6024).
Future<void> showDeleteAccountSheet(
  BuildContext context, {
  required SessionController session,
  required ListsController lists,
}) {
  final l10n = AppLocalizations.of(context);
  return showCesItemSheet(
    context,
    title: l10n.deleteAccountTitle,
    closeTooltip: l10n.sheetClose,
    child: DeleteAccountSheet(session: session, lists: lists),
  );
}

/// Confirmation content for Delete account (Figma "20 Delete account" 55:6024):
/// warns about permanent deletion and owned Lists, shows inline errors on
/// failure so the User can retry, and closes on success.
class DeleteAccountSheet extends StatefulWidget {
  const DeleteAccountSheet({super.key, required this.session, required this.lists});

  final SessionController session;
  final ListsController lists;

  @override
  State<DeleteAccountSheet> createState() => _DeleteAccountSheetState();
}

class _DeleteAccountSheetState extends State<DeleteAccountSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final failure = await widget.session.deleteAccount();
    if (!mounted) return;
    if (failure == null) {
      Navigator.of(context).pop();
      return;
    }
    final l10n = AppLocalizations.of(context);
    setState(() {
      _busy = false;
      _error = switch (failure) {
        DeleteAccountFailure.offline => l10n.errorOffline,
        DeleteAccountFailure.rateLimited => l10n.errorTooManyAttempts,
        DeleteAccountFailure.unauthenticated => l10n.errorDeleteAccountUnauthenticated,
        DeleteAccountFailure.failed => l10n.errorUnknown,
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final myId = widget.session.user?.id;
    final owned = [
      for (final list in widget.lists.lists)
        if (list.role == Role.owner)
          CesOwnedListEntry(name: list.name, sharingSummary: listSharingSummary(l10n, list, myId)),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CesSheetText(l10n.deleteAccountBody),
        if (owned.isNotEmpty) ...[
          const CesItemSheetGap(),
          CesOwnedListsCard(heading: l10n.deleteAccountOwnedListsHeading, entries: owned),
        ],
        if (_error case final error?) ...[const CesItemSheetGap(), CesMessage(tone: CesMessageTone.error, text: error)],
        const CesItemSheetGap(),
        CesSheetActionRow(
          icon: CesIcons.delete,
          label: l10n.accountDelete,
          destructive: true,
          busy: _busy,
          onTap: () => unawaited(_confirm()),
        ),
      ],
    );
  }
}
