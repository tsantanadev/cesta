import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../lists/lists_controller.dart';
import '../session/session_controller.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'item_form.dart';
import 'item_limit_sheet.dart';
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
    required this.itemLimit,
  });

  final String listId;
  final SessionController session;
  final ListsController lists;
  final ItemsStore items;

  /// How many Items a List can hold, as last known.
  final ValueListenable<int> itemLimit;

  /// The semantics identifier of the newest-Items row.
  static const newestRowId = 'add-items-newest';

  /// The semantics identifier of Matches, or of Bought before while nothing is typed.
  static const matchesOrBoughtBeforeId = 'add-items-matches';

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

  /// The Items that have just appeared, until the frame that first shows
  /// them: they swing into the row. The ones there when Add items opened,
  /// or coming back into the row later, don't.
  final _arrived = <String>{};

  /// The Items In the basket put back to buy since Add items opened, in
  /// that order: the row counts them as the newest, like an add.
  final _putBack = <String>[];

  /// The Items being put back to buy, until the List shows them to buy
  /// again: then they swing into the row like a new Item.
  final _puttingBack = <String>{};

  /// What's wrong with the typed name, shown under the field.
  String? _nameError;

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
      if (!item.checked && _puttingBack.remove(item.id)) _arrived.add(item.id);
    }
    if (_arrived.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _arrived.clear());
  });

  /// Opens [item], already on the List, instead of adding it again.
  void _openItem(ShownItem item) =>
      widget.session.asMe((me) => showOpenedItem(context, items: widget.items, item: item, me: me));

  /// Puts [item], In the basket, back to buy with its details, and clears
  /// the search for the next one.
  void _putBackToBuy(ShownItem item) => widget.session.asMe((me) {
    setState(() {
      _puttingBack.add(item.id);
      _putBack
        ..remove(item.id)
        ..add(item.id);
      _search.clear();
    });
    unawaited(widget.items.setChecked(item, checked: false, by: me));
  });

  /// Opens [item] when it's to buy, or puts it back to buy when it's In
  /// the basket: either way the Member doesn't add a duplicate.
  void _offerAgain(ShownItem item) => item.checked ? _putBackToBuy(item) : _openItem(item);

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

  /// The keyboard's add key: puts the typed name on the List, or offers
  /// again the Item already there by exactly that name.
  void _addTyped() {
    final name = _search.text.trim();
    if (name.isEmpty) return;
    if (sameName(_onList, name) case final item?) return _offerAgain(item);
    final error = itemNameError(AppLocalizations.of(context), name);
    if (error != null) return setState(() => _nameError = error);
    widget.session.asMe((me) => unawaited(_add(ItemDetails(name: name), me)));
  }

  /// Adds an Item with [details] and clears the search for the next one,
  /// unless the List is already full (Figma "14 Item limit").
  Future<void> _add(ItemDetails details, Actor me) async {
    final limit = widget.itemLimit.value;
    if (_onList.length >= limit) {
      return showItemLimitSheet(
        context,
        limit: limit,
        items: _onList,
        onClearChecked: () => unawaited(widget.items.clearChecked(listId: widget.listId, by: me)),
      );
    }
    await widget.items.add(listId: widget.listId, by: me, details: details);
    if (!mounted) return;
    _search.clear();
    setState(() {});
  }

  /// Adds [entry] of the Item history again, as it was last bought.
  void _addAgain(HistoryEntry entry) => widget.session.asMe((me) => unawaited(_add(entry.details, me)));

  Widget _section(String heading, List<Widget Function(double tileSize)> tiles) => Semantics(
    identifier: AddItemsScreen.matchesOrBoughtBeforeId,
    container: true,
    explicitChildNodes: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CesSectionHeading(heading),
          const SizedBox(height: 12),
          CesItemGrid(itemCount: tiles.length, itemBuilder: (context, index, tileSize) => tiles[index](tileSize)),
        ],
      ),
    ),
  );

  /// The newest Items to buy, oldest first so the newest is on the right.
  /// Items put back to buy count as the newest.
  List<ShownItem> get _newestToBuy {
    final toBuy = [
      for (final item in _onList)
        if (!item.checked && !_putBack.contains(item.id)) item,
      for (final id in _putBack) ?_onList.where((item) => item.id == id && !item.checked).firstOrNull,
    ];
    return toBuy.sublist(math.max(0, toBuy.length - AddItemsScreen.newestCount));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    return FractionallySizedBox(
      // Keeps a fixed height so the search field doesn't jump as Matches or
      // Bought before change, while leaving the dimmed List visible above.
      heightFactor: 0.9,
      child: Padding(
        // The keyboard sits under the sheet.
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        // The row on the List's ground, the sheet's corners over it.
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(CestaRadii.sheet)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _NewestItemsRow(items: _newestToBuy, arrived: _arrived, onTap: _openItem),
              Expanded(child: _sheet(l10n)),
            ],
          ),
        ),
      ),
    );
  }

  /// The sheet under the row: the search bar, then Matches or Bought before.
  Widget _sheet(AppLocalizations l10n) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(CestaRadii.sheet))),
    child: SafeArea(
      top: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(padding: EdgeInsets.only(top: 10), child: CesSheetGrabber()),
          _searchBar(l10n),
          Expanded(
            child: SingleChildScrollView(padding: const EdgeInsets.only(bottom: 16), child: _matchesAndAdd(l10n)),
          ),
        ],
      ),
    ),
  );

  /// The search field and Done (Figma 4:272).
  Widget _searchBar(AppLocalizations l10n) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: CesSearchField(
            controller: _search,
            label: l10n.addItemsSearch,
            placeholder: l10n.listAddAnItem,
            error: _nameError,
            autofocus: true,
            onChanged: (_) => setState(() => _nameError = null),
            onSubmitted: (_) => _addTyped(),
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          height: CesSearchField.fieldHeight,
          child: CesBarAction(label: l10n.addItemsDone, onPressed: () => context.pop()),
        ),
      ],
    ),
  );

  /// Matches (Figma 4:280): the List's Items, as on the List, then Items
  /// from the Item history; Bought before (Figma 4:311) while nothing is
  /// typed. Then "Add “…” as a new item" once something is.
  Widget _matchesAndAdd(AppLocalizations l10n) {
    final query = _search.text.trim();
    final matches = listMatches(_onList, query);
    final fromHistory = historyToOffer(_history, _onList, query);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (matches.isNotEmpty || fromHistory.isNotEmpty)
          _section(query.isEmpty ? l10n.addItemsBoughtBefore : l10n.addItemsMatches, [
            for (final item in matches)
              (tileSize) =>
                  _shownItemTile(l10n, item, key: ValueKey(item.id), size: tileSize, onTap: () => _offerAgain(item)),
            for (final item in fromHistory)
              (tileSize) => CesItemTile(
                key: ValueKey('history ${item.itemId}'),
                size: tileSize,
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
    );
  }
}

/// The List cut down to one row: its newest Items to buy, oldest first,
/// so the newest is on the right; or, with none, "Nothing to buy yet" in
/// the same space.
class _NewestItemsRow extends StatelessWidget {
  const _NewestItemsRow({required this.items, required this.arrived, required this.onTap});

  final List<ShownItem> items;
  final Set<String> arrived;
  final ValueChanged<ShownItem> onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      identifier: AddItemsScreen.newestRowId,
      container: true,
      explicitChildNodes: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const gap = CesItemGrid.gap;
            const count = AddItemsScreen.newestCount;
            final size = math.max(
              0.0,
              math.min(
                CesItemGrid.tileSizeFor(constraints.maxWidth),
                (constraints.maxWidth - gap * (count - 1)) / count,
              ),
            );
            return SizedBox(
              height: size,
              child: items.isEmpty
                  ? Center(
                      child: Text(
                        l10n.listNothingToBuyYet,
                        style: CestaTextType.summary.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        for (final (i, item) in items.indexed) ...[
                          if (i > 0) const SizedBox(width: gap),
                          CesSwingIn(
                            key: ValueKey(item.id),
                            swing: arrived.contains(item.id),
                            pivot: CesItemTile.holeOn(size),
                            child: _shownItemTile(l10n, item, size: size, onTap: () => onTap(item)),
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
}

CesItemTile _shownItemTile(
  AppLocalizations l10n,
  ShownItem item, {
  Key? key,
  double size = CesItemTile.defaultSize,
  required VoidCallback onTap,
}) => CesItemTile(
  key: key,
  size: size,
  name: item.name,
  quantity: tagQuantity(l10n, item.quantity, item.unit),
  semanticHint: item.checked ? l10n.itemAddAgain : l10n.itemOpen,
  onTap: onTap,
);
