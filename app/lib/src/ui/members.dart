import 'package:material_ui/material_ui.dart';

import 'icons.dart';
import 'share.dart';
import 'tokens.dart';

/// Overlapping circular avatars for a List's Members (Figma "03 Lists" 4:75,
/// "04 List" 4:148): up to 3 avatars separated by a 2 dp ring, plus a "+N"
/// circle when more belong. Becomes tappable when [onTap] is provided.
class CesAvatarStack extends StatelessWidget {
  const CesAvatarStack({
    super.key,
    required this.names,
    this.totalCount,
    this.avatarSize = 32,
    this.borderColor,
    this.tooltip,
    this.onTap,
  });

  final List<String> names;

  /// Total Member count when larger than [names].
  final int? totalCount;
  final double avatarSize;

  /// Ring colour around each circle; defaults to the screen background (`surface`).
  final Color? borderColor;

  /// Accessible label and tooltip when interactive ([onTap] != null).
  final String? tooltip;
  final VoidCallback? onTap;

  static const _maxShown = 3;

  @override
  Widget build(BuildContext context) {
    final total = totalCount != null && totalCount! > names.length ? totalCount! : names.length;
    if (total == 0) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final ring = borderColor ?? scheme.surface;
    final shown = names.take(_maxShown).toList();
    final overflow = total > _maxShown ? total - _maxShown : 0;
    final circleCount = shown.length + (overflow > 0 ? 1 : 0);
    final step = avatarSize * 0.75; // 24 dp step for 32 dp avatars (-8 dp overlap)
    final width = avatarSize + (circleCount - 1) * step;

    final stack = SizedBox(
      width: width,
      height: avatarSize,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < shown.length; i++)
            Positioned(
              left: i * step,
              child: CesAvatar(initials: initialsOf(shown[i]), size: avatarSize, colorIndex: i, borderColor: ring),
            ),
          if (overflow > 0)
            Positioned(
              left: shown.length * step,
              child: ExcludeSemantics(
                child: Container(
                  width: avatarSize,
                  height: avatarSize,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: scheme.outlineVariant,
                    shape: BoxShape.circle,
                    border: Border.all(color: ring, width: 2),
                  ),
                  child: Text(
                    '+$overflow',
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontFamily: CestaFonts.family,
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    if (onTap == null) return stack;

    final button = Semantics(
      button: true,
      label: tooltip,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            child: Center(widthFactor: 1, child: stack),
          ),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// One Member row on Members (18) or Share list (06): a 36 dp [CesAvatar], the
/// Member's [name], their [role] label on the right, and an optional subtle
/// remove button ([removeTooltip]/[onRemove]) or custom [trailing] widget.
class CesMemberRow extends StatelessWidget {
  const CesMemberRow({
    super.key,
    required this.initials,
    required this.name,
    required this.role,
    this.avatarIndex = 0,
    this.removeTooltip,
    this.onRemove,
    this.trailing,
  });

  final String initials;
  final String name;
  final String role;
  final int avatarIndex;

  /// Tooltip of the subtle remove button; shown on Editor rows for the Owner.
  final String? removeTooltip;
  final VoidCallback? onRemove;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        child: Row(
          children: [
            CesAvatar(initials: initials, colorIndex: avatarIndex),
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
            const SizedBox(width: 8),
            Text(
              role,
              style: TextStyle(
                fontFamily: CestaFonts.family,
                fontWeight: FontWeight.w500,
                fontSize: 14,
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (onRemove != null || removeTooltip != null)
              IconButton(
                tooltip: removeTooltip,
                onPressed: onRemove,
                icon: Icon(CesIcons.close, size: 16, color: scheme.onSurfaceVariant),
                style: IconButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
              )
            else if (trailing case final trailing?) ...[
              const SizedBox(width: 4),
              trailing,
            ],
          ],
        ),
      ),
    );
  }
}

/// Calm explanatory caption beneath the Member rows on Share list (06).
class CesMembersNote extends StatelessWidget {
  const CesMembersNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
    child: Text(
      text,
      style: TextStyle(
        fontFamily: CestaFonts.family,
        fontWeight: FontWeight.w500,
        fontSize: 13,
        height: 1.4,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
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
