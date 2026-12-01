import 'dart:async';
import 'dart:math' as math;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../lists/lists_controller.dart';
import '../session/session_controller.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'item_form.dart';
import 'item_text.dart';
import 'items_store.dart';
import 'matches.dart';
import 'opened_item.dart';

/// Add items (Figma "05 Add items v2"): a sheet over the List. Above it, the
/// List cut down to one row: its newest Items to buy, the newest on the
/// right; tapping one opens it. In the sheet, the search field: the
/// keyboard's add key puts the typed name on the List straight away (or opens
/// the Item already there by exactly that name), with no Toast, since the
/// Item showing in the row is the confirmation.
///
/// As the Member types, Matches shows the List's Items whose names match,
/// highlighted; tapping one opens that Item instead of adding a duplicate.
/// "Add “…” as a new item" opens the New item sheet, even when something
/// matches. Items from the List's Item history show white: as Bought
/// before while nothing is typed, and under Matches after the List's own as
/// the Member types. Tapping one adds it straight away as last bought.
class AddItemsScreen extends StatefulWidget {
  const AddItemsScreen({
    super.key,
    required this.listId,
    required this.session,
    required this.lists,
    required this.items,
  });

  final String listId;
  final SessionController session;
  final ListsController lists;
  final ItemsStore items;

  /// The semantics identifier of the newest-Items row.
  static const newestRowId = 'add-items-newest';

  /// The semantics identifier of Matches or Bought before.
  static const suggestionsId = 'add-items-suggestions';

  /// How many of the newest Items to buy the row shows.
  static const newestCount = 3;

  @override
  State<AddItemsScreen> createState() => _AddItemsScreenState();
}

class _AddItemsScreenState extends State<AddItemsScreen> {
  final _search = TextEditingController();
  List<ShownItem> _onList = const [];
  List<HistoryEntry> _history = const [];
  StreamSubscription<List<ShownItem>>? _itemsSub;
  StreamSubscription<List<HistoryEntry>>? _historySub;

  /// The Items seen on the List since Add items opened, null until it loads.
  Set<String>? _seen;

  /// The Items that appeared while Add items was open: they swing into the
  /// row, the ones there when it opened don't.
  final _arrived = <String>{};

  @override
  void initState() {
    super.initState();
    _itemsSub = widget.items.watchList(widget.listId).listen(_showList);
    _historySub = widget.items.watchHistory(widget.listId).listen((h) => setState(() => _history = h));
  }

  @override
  void dispose() {
    unawaited(_itemsSub?.cancel());
    unawaited(_historySub?.cancel());
    _search.dispose();
    super.dispose();
  }

  void _showList(List<ShownItem> items) => setState(() {
    _onList = items;
    final seen = _seen;
    if (seen == null) {
      _seen = {for (final item in items) item.id};
      return;
    }
    for (final item in items) {
      if (seen.add(item.id)) _arrived.add(item.id);
    }
  });

  /// Opens [item], already on the List, instead of adding it again.
  void _openItem(ShownItem item) =>
      widget.session.asMe((me) => showOpenedItem(context, items: widget.items, item: item, me: me));

  String get _listName => widget.lists.lists.where((l) => l.id == widget.listId).firstOrNull?.name ?? '';

  void _addAsNew() {
    final l10n = AppLocalizations.of(context);
    widget.session.asMe(
      (me) => unawaited(
        showCesItemSheet(
          context,
          title: l10n.newItemTitle,
          closeTooltip: l10n.sheetClose,
          child: ItemForm(
            submitLabel: l10n.newItemAddTo(_listName),
            submitIcon: CesIcons.plus,
            initial: ItemDetails(name: _search.text.trim()),
            onSubmit: (draft) => unawaited(_add(draft, me)),
          ),
        ),
      ),
    );
  }

  /// The keyboard's add key: puts the typed name on the List, or opens the
  /// Item already there by exactly that name.
  void _addTyped() {
    final name = _search.text.trim();
    if (name.isEmpty) return;
    if (sameName(_onList, name) case final item?) return _openItem(item);
    widget.session.asMe((me) => unawaited(_add(ItemDetails(name: name), me)));
  }

  /// Adds an Item with [details] and clears the search for the next one.
  Future<void> _add(ItemDetails details, Actor me) async {
    await widget.items.add(listId: widget.listId, by: me, details: details);
    if (!mounted) return;
    _search.clear();
    setState(() {});
  }

  /// Adds [entry] of the Item history again, as it was last bought.
  void _addAgain(HistoryEntry entry) => widget.session.asMe((me) => unawaited(_add(entry.details, me)));

  Widget _section(String heading, List<Widget> tiles) => Semantics(
    identifier: AddItemsScreen.suggestionsId,
    container: true,
    explicitChildNodes: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CesSectionHeading(heading),
          const SizedBox(height: 12),
          Wrap(spacing: 11, runSpacing: 11, children: tiles),
        ],
      ),
    ),
  );

  /// The List cut down to one row: its newest Items to buy, oldest first,
  /// so the newest is on the right; or, with none, "Nothing to buy yet" in
  /// the same space.
  Widget _newestRow(AppLocalizations l10n) {
    final toBuy = [
      for (final item in _onList)
        if (!item.checked) item,
    ];
    final newest = toBuy.sublist(math.max(0, toBuy.length - AddItemsScreen.newestCount));
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      identifier: AddItemsScreen.newestRowId,
      container: true,
      explicitChildNodes: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const gap = 11.0;
            const count = AddItemsScreen.newestCount;
            final size = math.min(CesItemTile.defaultSize, (constraints.maxWidth - gap * (count - 1)) / count);
            return SizedBox(
              height: size,
              child: newest.isEmpty
                  ? Center(
                      child: Text(
                        l10n.listNothingToBuyYet,
                        style: TextStyle(
                          fontFamily: CestaFonts.family,
                          fontWeight: FontWeight.w500,
                          fontSize: 15,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        for (final (i, item) in newest.indexed) ...[
                          if (i > 0) const SizedBox(width: gap),
                          CesSwingIn(
                            key: ValueKey(item.id),
                            swing: _arrived.contains(item.id),
                            pivot: Offset(size / 2, CesItemTile.holeCentre.dy),
                            child: CesItemTile(
                              size: size,
                              name: item.name,
                              quantity: tagQuantity(l10n, item.quantity, item.unit),
                              semanticHint: l10n.itemOpen,
                              onTap: () => _openItem(item),
                            ),
                          ),
                        ],
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final query = _search.text.trim();
    final matches = listMatches(_onList, query);
    final fromHistory = historyToOffer(_history, _onList, query);
    return Padding(
      // The keyboard sits under the sheet.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      // The row on the List's ground, the sheet's corners over it.
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(CestaRadii.sheet)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _newestRow(l10n),
            Flexible(
              child: Material(
                color: scheme.surfaceContainerLow,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(top: Radius.circular(CestaRadii.sheet)),
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          margin: const EdgeInsets.only(top: 10),
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: scheme.outlineVariant,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      // Search bar (Figma 4:272).
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                        child: Row(
                          children: [
                            Expanded(
                              child: CesSearchField(
                                controller: _search,
                                label: l10n.addItemsSearch,
                                placeholder: l10n.listAddAnItem,
                                autofocus: true,
                                onChanged: (_) => setState(() {}),
                                onSubmitted: (_) => _addTyped(),
                              ),
                            ),
                            const SizedBox(width: 12),
                            CesBarAction(label: l10n.addItemsDone, onPressed: () => context.pop()),
                          ],
                        ),
                      ),
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // Matches (Figma 4:280): the List's Items, as on the
                              // List, then Items from the Item history; Bought
                              // before (Figma 4:311) while nothing is typed.
                              if (matches.isNotEmpty || fromHistory.isNotEmpty)
                                _section(query.isEmpty ? l10n.addItemsBoughtBefore : l10n.addItemsMatches, [
                                  for (final item in matches)
                                    CesItemTile(
                                      key: ValueKey(item.id),
                                      name: item.name,
                                      quantity: tagQuantity(l10n, item.quantity, item.unit),
                                      semanticHint: l10n.itemOpen,
                                      onTap: () => _openItem(item),
                                    ),
                                  for (final item in fromHistory)
                                    CesItemTile(
                                      key: ValueKey('history ${item.itemId}'),
                                      name: item.name,
                                      quantity: tagQuantity(l10n, item.quantity, item.unit),
                                      semanticHint: l10n.itemAddAgain,
                                      toAdd: true,
                                      onTap: () => _addAgain(item),
                                    ),
                                ]),
                              if (query.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 16),
                                  child: CesAddAsNew(label: l10n.addItemsAddAsNew(query), onTap: _addAsNew),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
