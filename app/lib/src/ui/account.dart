import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'action_row.dart';
import 'icons.dart';
import 'items.dart';
import 'share.dart';
import 'tokens.dart';

/// A pushed page with a back bar and a Bricolage display heading (Figma "08
/// Account" 24:794, "21 Privacy policy" 55:6144). Content scrolls with
/// clamping physics so it never bounces on iOS when it fits the viewport.
class CesPageScaffold extends StatelessWidget {
  const CesPageScaffold({super.key, required this.title, this.subtitle, required this.onBack, required this.children});

  final String title;
  final String? subtitle;
  final VoidCallback onBack;
  final List<Widget> children;

  static const _gutter = 16.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 16, 0),
                  child: SizedBox(
                    height: 44,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: CesBackButton(onPressed: onBack),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    physics: const ClampingScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(_gutter, 12, _gutter, 24 + bottomInset),
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(title, style: CestaDisplayType.heading.copyWith(color: scheme.onSurface)),
                            ),
                            if (subtitle case final subtitle?) ...[
                              const SizedBox(height: 6),
                              Text(
                                subtitle,
                                style: TextStyle(
                                  fontFamily: CestaFonts.family,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      ...children,
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lays out [sections] of cards on a pushed settings page (Figma "08 Account"
/// 24:794): 10 dp between cards inside a section and 18 dp between sections.
class CesAccountSections extends StatelessWidget {
  const CesAccountSections({super.key, required this.sections});

  final List<List<Widget>> sections;

  static const _cardGap = 10.0;
  static const _groupGap = 18.0;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, section) in sections.indexed) ...[
        if (i > 0) const SizedBox(height: _groupGap),
        for (final (j, child) in section.indexed) ...[if (j > 0) const SizedBox(height: _cardGap), child],
      ],
    ],
  );
}

/// The User details card on Account (Figma "08 Account" 24:794): 56 dp Banana
/// [CesAvatar], "Display name" label, Bricolage display name, and an Alface
/// "Edit" pill.
class CesUserCard extends StatelessWidget {
  const CesUserCard({
    super.key,
    required this.label,
    required this.displayName,
    required this.editLabel,
    required this.onEdit,
  });

  final String label;
  final String displayName;
  final String editLabel;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 22;
    final editPill = Material(
      color: scheme.surface,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onEdit,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Center(
              widthFactor: 1,
              child: Text(
                editLabel,
                style: TextStyle(
                  fontFamily: CestaFonts.family,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: scheme.primary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final nameColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontFamily: CestaFonts.family,
            fontWeight: FontWeight.w600,
            fontSize: 13,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          displayName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: CestaDisplayType.listName.copyWith(color: scheme.onSurface),
        ),
      ],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(CestaRadii.listCard),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: largeText
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CesAvatar(initials: initialsOf(displayName), size: 56),
                      const SizedBox(width: 14),
                      Expanded(child: nameColumn),
                    ],
                  ),
                  const SizedBox(height: 12),
                  editPill,
                ],
              )
            : Row(
                children: [
                  CesAvatar(initials: initialsOf(displayName), size: 56),
                  const SizedBox(width: 14),
                  Expanded(child: nameColumn),
                  const SizedBox(width: 12),
                  editPill,
                ],
              ),
      ),
    );
  }
}

/// One action card on Account (Figma "08 Account" 24:794): Branco surface,
/// 20 dp radius, 56 dp minimum height, optional 24 dp icon and 16 dp SemiBold
/// label. Uses Beterraba when [destructive] is true.
class CesActionCard extends StatelessWidget {
  const CesActionCard({super.key, required this.label, required this.onPressed, this.icon, this.destructive = false});

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool destructive;

  @override
  Widget build(BuildContext context) => ActionRowSurface(
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
    borderRadius: CestaRadii.listCard,
    icon: icon,
    label: label,
    destructive: destructive,
    onTap: onPressed,
  );
}

/// A titled preference section on Account (Figma "08 Account" 24:794): 16 dp
/// Bold heading with a 12 dp gap above [child].
class CesPreferenceSection extends StatelessWidget {
  const CesPreferenceSection({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: TextStyle(
              fontFamily: CestaFonts.family,
              fontWeight: FontWeight.w700,
              fontSize: 16,
              color: scheme.onSurface,
            ),
          ),
        ),
        const SizedBox(height: 12),
        child,
      ],
    );
  }
}

/// A Branco dropdown card on Account (Figma "08 Account" 24:794, Language
/// row): 20 dp radius, 56 dp minimum height, 16 dp SemiBold active [value],
/// and a trailing 20 dp `caretDown` icon.
class CesDropdownCard extends StatelessWidget {
  const CesDropdownCard({super.key, required this.value, required this.onPressed});

  final String value;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(CestaRadii.listCard),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    value,
                    style: TextStyle(
                      fontFamily: CestaFonts.family,
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Icon(CesIcons.caretDown, size: 20, color: scheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Three Theme preview swatches on Account (Figma "08 Account" 24:794 &
/// 24:876): `Phone setting` (split light/dark), `Light`, and `Dark`.
class CesThemePicker extends StatelessWidget {
  const CesThemePicker({
    super.key,
    required this.selected,
    required this.onChanged,
    required this.systemLabel,
    required this.lightLabel,
    required this.darkLabel,
  });

  final ThemeMode selected;
  final ValueChanged<ThemeMode> onChanged;
  final String systemLabel;
  final String lightLabel;
  final String darkLabel;

  @override
  Widget build(BuildContext context) {
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 22;
    final system = _ThemeSwatchOption(
      mode: ThemeMode.system,
      label: systemLabel,
      selected: selected == ThemeMode.system,
      onTap: () => onChanged(ThemeMode.system),
    );
    final light = _ThemeSwatchOption(
      mode: ThemeMode.light,
      label: lightLabel,
      selected: selected == ThemeMode.light,
      onTap: () => onChanged(ThemeMode.light),
    );
    final dark = _ThemeSwatchOption(
      mode: ThemeMode.dark,
      label: darkLabel,
      selected: selected == ThemeMode.dark,
      onTap: () => onChanged(ThemeMode.dark),
    );
    if (largeText) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [system, const SizedBox(height: 12), light, const SizedBox(height: 12), dark],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: system),
        const SizedBox(width: 10),
        Expanded(child: light),
        const SizedBox(width: 10),
        Expanded(child: dark),
      ],
    );
  }
}

class _ThemeSwatchOption extends StatelessWidget {
  const _ThemeSwatchOption({required this.mode, required this.label, required this.selected, required this.onTap});

  final ThemeMode mode;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  static const _tagAngle = 6 * math.pi / 180;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(CestaRadii.card);
    final background = switch (mode) {
      ThemeMode.system => const Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: ColoredBox(color: CestaColors.alface)),
          Expanded(child: ColoredBox(color: CestaColors.alfaceDark)),
        ],
      ),
      ThemeMode.light => const ColoredBox(color: CestaColors.alface),
      ThemeMode.dark => const ColoredBox(color: CestaColors.alfaceDark),
    };
    final tagColor = mode == ThemeMode.dark ? CestaColors.bananaDark : CestaColors.banana;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExcludeSemantics(
                child: SizedBox(
                  height: 84,
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(
                        color: selected ? scheme.primary : scheme.outlineVariant,
                        width: selected ? 2.5 : 1.5,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: radius,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          background,
                          Center(
                            child: Transform.rotate(
                              angle: _tagAngle,
                              child: Container(
                                width: 28,
                                height: 32,
                                decoration: BoxDecoration(color: tagColor, borderRadius: BorderRadius.circular(3)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: CestaFonts.family,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  fontSize: 13,
                  color: selected ? scheme.primary : scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One titled section inside a [CesDocumentCard] (Figma "21 Privacy policy"
/// 55:6144).
class CesDocumentSection {
  const CesDocumentSection({required this.title, required this.body});

  final String title;
  final String body;
}

/// A Branco card displaying long-form text [sections] (Figma "21 Privacy
/// policy" 55:6144): 20 dp radius, 20 dp padding, 18 dp gap between sections.
class CesDocumentCard extends StatelessWidget {
  const CesDocumentCard({super.key, required this.sections});

  final List<CesDocumentSection> sections;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(CestaRadii.listCard),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, section) in sections.indexed) ...[
              if (i > 0) const SizedBox(height: 18),
              Semantics(
                header: true,
                child: Text(
                  section.title,
                  style: TextStyle(
                    fontFamily: CestaFonts.family,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                section.body,
                style: TextStyle(
                  fontFamily: CestaFonts.family,
                  fontWeight: FontWeight.w500,
                  fontSize: 15,
                  height: 1.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One row inside [CesOwnedListsCard]: the owned List's [name] and its
/// [sharingSummary] (e.g. "Only you", "Shared with Ana").
class CesOwnedListEntry {
  const CesOwnedListEntry({required this.name, required this.sharingSummary});

  final String name;
  final String sharingSummary;
}

/// Warning card inside Delete account (Figma "20 Delete account" 55:6024):
/// Alface fill, 16 dp radius, 14×16 padding, 10 dp gap under [heading], and
/// stacked rows (6 dp gap) that scroll when the User owns many Lists.
class CesOwnedListsCard extends StatelessWidget {
  const CesOwnedListsCard({super.key, required this.heading, required this.entries});

  final String heading;
  final List<CesOwnedListEntry> entries;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 22;
    final nameStyle = TextStyle(
      fontFamily: CestaFonts.family,
      fontWeight: FontWeight.w600,
      fontSize: 14,
      color: scheme.onSurface,
    );
    final summaryStyle = TextStyle(
      fontFamily: CestaFonts.family,
      fontWeight: FontWeight.w500,
      fontSize: 13,
      color: scheme.onSurfaceVariant,
    );
    return DecoratedBox(
      decoration: BoxDecoration(color: scheme.surface, borderRadius: BorderRadius.circular(CestaRadii.card)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              heading,
              style: TextStyle(
                fontFamily: CestaFonts.family,
                fontWeight: FontWeight.w700,
                fontSize: 14,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, entry) in entries.indexed) ...[
                      if (i > 0) const SizedBox(height: 6),
                      if (largeText)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(entry.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: nameStyle),
                            Text(entry.sharingSummary, style: summaryStyle),
                          ],
                        )
                      else
                        Row(
                          children: [
                            Expanded(
                              child: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: nameStyle),
                            ),
                            const SizedBox(width: 12),
                            Flexible(
                              child: Text(
                                entry.sharingSummary,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.end,
                                style: summaryStyle,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// An async action row inside a bottom sheet (Figma "20 Delete account"
/// 55:6024): Alface fill, 16 dp radius, 56 dp minimum height, optional 24 dp
/// icon or spinner while [busy], and 16 dp SemiBold label. Unlike
/// [CesSheetItem], it does not auto-close the sheet on tap.
class CesSheetActionRow extends StatelessWidget {
  const CesSheetActionRow({
    super.key,
    this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
    this.busy = false,
  });

  final IconData? icon;
  final String label;
  final VoidCallback? onTap;
  final bool destructive;
  final bool busy;

  @override
  Widget build(BuildContext context) => ActionRowSurface(
    backgroundColor: Theme.of(context).colorScheme.surface,
    borderRadius: CestaRadii.card,
    icon: icon,
    label: label,
    destructive: destructive,
    busy: busy,
    onTap: onTap,
  );
}
