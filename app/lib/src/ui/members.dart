import 'package:material_ui/material_ui.dart';

import 'share.dart';
import 'tokens.dart';

/// Avatar background and foreground colour for position [index] in a List's
/// Members (Owner is index 0, then Editors by join order), matching Figma
/// "04 List", "06 Share list" and "18 Members" in light and dark themes.
(Color background, Color foreground) _memberAvatarColors(BuildContext context, int index) {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final palette = context.palette;
  final isDark = theme.brightness == Brightness.dark;
  return switch (index % 3) {
    0 => (palette.toBuy, palette.onToBuy),
    1 => isDark ? (scheme.primary, scheme.onPrimary) : (scheme.onSurface, scheme.surfaceContainerLowest),
    _ => isDark ? (scheme.onSurface, scheme.surface) : (scheme.primary, scheme.onPrimary),
  };
}

/// One Member row on Members (18) or Share list (06): a 36 dp avatar, the
/// Member's [name], their [role] label on the right, and an optional [trailing]
/// action.
class CesMemberRow extends StatelessWidget {
  const CesMemberRow({
    super.key,
    required this.initials,
    required this.name,
    required this.role,
    this.avatarIndex = 0,
    this.trailing,
  });

  final String initials;
  final String name;
  final String role;
  final int avatarIndex;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (avatarBackground, avatarForeground) = _memberAvatarColors(context, avatarIndex);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: avatarBackground, shape: BoxShape.circle),
                child: Text(
                  initials,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontFamily: CestaFonts.family,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    color: avatarForeground,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                name,
                style: TextStyle(
                  fontFamily: CestaFonts.family,
                  fontWeight: FontWeight.w600,
                  fontSize: 16,
                  color: scheme.onSurface,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              role,
              style: TextStyle(
                fontFamily: CestaFonts.family,
                fontWeight: FontWeight.w500,
                fontSize: 14,
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (trailing case final trailing?) ...[const SizedBox(width: 4), trailing],
          ],
        ),
      ),
    );
  }
}

/// Standalone destructive action card (Figma "18 Members" Leave list card,
/// matching Sign out on "08 Account"): Branco surface, 20 dp radius, 56 dp
/// minimum height, Beterraba SemiBold 16 label.
class CesDestructiveCard extends StatelessWidget {
  const CesDestructiveCard({super.key, required this.label, required this.onPressed, this.icon, this.busy = false});

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = scheme.error;
    final radius = BorderRadius.circular(CestaRadii.listCard);
    return Material(
      color: scheme.surfaceContainerLowest,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: busy ? null : onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(
              children: [
                if (busy)
                  SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator.adaptive(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation(foreground),
                    ),
                  )
                else if (icon case final icon?)
                  Icon(icon, size: 22, color: foreground),
                if (busy || icon != null) const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontFamily: CestaFonts.family,
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                      color: foreground,
                    ),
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

/// Tappable overlapping Member avatars in the top bar of a List (Figma "04 List"):
/// up to 3 overlapping 32 dp circles separated by a 2 dp background ring, plus
/// a `+<N>` circle when more than 3 Members are on the List.
class CesMemberAvatarsButton extends StatelessWidget {
  const CesMemberAvatarsButton({
    super.key,
    required this.names,
    required this.totalCount,
    required this.tooltip,
    required this.onPressed,
  });

  /// Display names of active Members, Owner first.
  final List<String> names;

  /// Total Member count (used for the `+<N>` overflow circle when > 3).
  final int totalCount;

  final String tooltip;
  final VoidCallback onPressed;

  static const _diameter = 32.0;
  static const _step = 24.0;
  static const _maxShown = 3;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final visible = names.take(_maxShown).toList();
    final overflow = totalCount > _maxShown ? totalCount - _maxShown : 0;
    final slots = visible.length + (overflow > 0 ? 1 : 0);
    final stackWidth = slots == 0 ? _diameter : _diameter + (slots - 1) * _step;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Center(
                  child: SizedBox(
                    width: stackWidth,
                    height: _diameter,
                    child: Stack(
                      children: [
                        for (var i = 0; i < visible.length; i++)
                          Positioned(
                            left: i * _step,
                            child: _ringedCircle(
                              context,
                              label: initialsOf(visible[i]),
                              colors: _memberAvatarColors(context, i),
                              ringColor: scheme.surface,
                            ),
                          ),
                        if (overflow > 0)
                          Positioned(
                            left: visible.length * _step,
                            child: _ringedCircle(
                              context,
                              label: '+$overflow',
                              colors: (scheme.outlineVariant, scheme.onSurface),
                              ringColor: scheme.surface,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _ringedCircle(
    BuildContext context, {
    required String label,
    required (Color, Color) colors,
    required Color ringColor,
  }) => Container(
    width: _diameter,
    height: _diameter,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: colors.$1,
      shape: BoxShape.circle,
      border: Border.all(color: ringColor, width: 2),
    ),
    child: Text(
      label,
      textScaler: TextScaler.noScaling,
      style: TextStyle(fontFamily: CestaFonts.family, fontWeight: FontWeight.w700, fontSize: 11, color: colors.$2),
    ),
  );
}
