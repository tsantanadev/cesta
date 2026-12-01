import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Shared 56 dp tappable action row surface used by `CesActionCard`,
/// `CesSheetActionRow`, and `CesSheetItem`.
class ActionRowSurface extends StatelessWidget {
  const ActionRowSurface({
    super.key,
    required this.backgroundColor,
    required this.borderRadius,
    required this.label,
    required this.onTap,
    this.icon,
    this.iconGap = 12,
    this.destructive = false,
    this.busy = false,
  });

  final Color backgroundColor;
  final double borderRadius;
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final double iconGap;
  final bool destructive;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = destructive ? scheme.error : scheme.onSurface;
    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(borderRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: busy ? null : onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(
              children: [
                if (busy) ...[
                  SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator.adaptive(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation(foreground),
                    ),
                  ),
                  const SizedBox(width: 14),
                ] else if (icon case final icon?) ...[
                  Icon(icon, size: 24, color: foreground),
                  SizedBox(width: iconGap),
                ],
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
