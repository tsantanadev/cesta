import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'icons.dart';
import 'tokens.dart';

/// The white card of Share list (Figma "Share card" 4:373): an optional
/// [leading] (the Share QR code, or who shared the List), a centred [title] in
/// Bricolage, a muted [body] under it, then [actions], 16 dp apart.
class CesShareCard extends StatelessWidget {
  const CesShareCard({super.key, this.leading, required this.title, required this.body, required this.actions});

  final Widget? leading;
  final String title;
  final String body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(color: scheme.surfaceContainerLowest, borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (leading case final leading?) ...[Center(child: leading), const SizedBox(height: 16)],
            Semantics(
              header: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: CestaDisplayType.listName.copyWith(color: scheme.onSurface),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              body,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: CestaFonts.family,
                fontSize: 15,
                height: 1.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
            for (final action in actions) ...[const SizedBox(height: 16), action],
          ],
        ),
      ),
    );
  }
}

/// The Share QR code (Figma "Share QR code" 4:374): [data] as a QR code in
/// Tinta on Banana, 176 dp square, with the basket in a Folha badge in the middle.
class CesShareQrCode extends StatelessWidget {
  const CesShareQrCode({super.key, required this.data, required this.semanticLabel});

  final String data;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      image: true,
      label: semanticLabel,
      child: ExcludeSemantics(
        child: Container(
          width: 176,
          height: 176,
          decoration: BoxDecoration(color: palette.toBuy, borderRadius: BorderRadius.circular(CestaRadii.sign)),
          padding: const EdgeInsets.all(11),
          child: Stack(
            alignment: Alignment.center,
            children: [
              QrImageView(
                data: data,
                padding: EdgeInsets.zero,
                // High error correction, so the badge over the middle doesn't stop it scanning.
                errorCorrectionLevel: QrErrorCorrectLevel.H,
                eyeStyle: QrEyeStyle(eyeShape: QrEyeShape.square, color: palette.onToBuy),
                dataModuleStyle: QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: palette.onToBuy),
              ),
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: palette.brandSurface, shape: BoxShape.circle),
                child: Icon(CesIcons.basket, size: 20, color: palette.toBuy),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fill and ink colours for a Member avatar at [index] in display order
/// (Owner at 0 on Banana, then contrasting rotations in light and dark modes).
(Color, Color) _avatarColors(BuildContext context, int index) {
  final scheme = Theme.of(context).colorScheme;
  final palette = context.palette;
  final dark = scheme.brightness == Brightness.dark;
  return switch (index % 3) {
    0 => (palette.toBuy, palette.onToBuy),
    1 => dark ? (scheme.primary, scheme.onPrimary) : (scheme.onSurface, scheme.surfaceContainerLowest),
    _ => dark ? (scheme.onSurface, scheme.surface) : (scheme.primary, scheme.onPrimary),
  };
}

/// A round avatar with a person's [initials] (Figma "Avatar" 3:62).
class CesAvatar extends StatelessWidget {
  const CesAvatar({super.key, required this.initials, this.size = 36, this.colorIndex = 0, this.borderColor});

  final String initials;
  final double size;

  /// Position in the Member list (0 = Owner on Banana, then contrasting colours).
  final int colorIndex;

  /// Optional 2 dp ring colour to separate overlapping avatars cleanly.
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final (fill, ink) = _avatarColors(context, colorIndex);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: fill,
          shape: BoxShape.circle,
          border: borderColor == null ? null : Border.all(color: borderColor!, width: 2),
        ),
        child: Text(
          initials,
          textScaler: TextScaler.noScaling,
          style: TextStyle(fontFamily: CestaFonts.family, fontWeight: FontWeight.w700, fontSize: 12, color: ink),
        ),
      ),
    );
  }
}

/// Overlapping circular avatars for a List's Members (Figma "03 Lists" 4:75,
/// "04 List" 4:148): up to 3 avatars, plus a "+N" circle when more belong.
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

/// The initials an avatar shows for [name]: the first letter of its first two words.
String initialsOf(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2);
  return words.map((w) => String.fromCharCode(w.runes.first).toUpperCase()).join();
}

/// The heading over Share list's Members (Figma "Header" 4:550): the [title]
/// on the left and, when given, a destructive [actionLabel] in Beterraba on
/// the right ("Turn off link").
class CesMembersHeader extends StatelessWidget {
  const CesMembersHeader({super.key, required this.title, this.actionLabel, this.onAction});

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 0, 0),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: TextStyle(
                  fontFamily: CestaFonts.family,
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ),
          // Flexible, so at large text sizes the label wraps instead of overflowing.
          if (actionLabel case final label?)
            Flexible(
              child: TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(
                  foregroundColor: scheme.error,
                  minimumSize: const Size(44, 44),
                  textStyle: const TextStyle(fontFamily: CestaFonts.family, fontWeight: FontWeight.w700, fontSize: 15),
                ),
                child: Text(label, textAlign: TextAlign.end),
              ),
            ),
        ],
      ),
    );
  }
}

/// One Member row on Share list (06) or Members (18): 36 dp [CesAvatar],
/// [displayName], [roleLabel], and an optional subtle close remove button
/// (shown only on Editor rows for the Owner).
class CesMemberRow extends StatelessWidget {
  const CesMemberRow({
    super.key,
    required this.initials,
    required this.displayName,
    required this.roleLabel,
    this.colorIndex = 0,
    this.removeTooltip,
    this.onRemove,
  });

  final String initials;
  final String displayName;
  final String roleLabel;
  final int colorIndex;

  /// Tooltip of the remove button; shown when [onRemove] is non-null.
  final String? removeTooltip;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        child: Row(
          children: [
            CesAvatar(initials: initials, colorIndex: colorIndex),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                displayName,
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
              roleLabel,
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
              ),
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
