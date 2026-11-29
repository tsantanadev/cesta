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

/// A row under Share list's card (Figma "Member" 4:553): a 36 dp round
/// badge, the [label] with an optional muted [detail] under it, then a
/// [trailing] widget.
class CesPersonRow extends StatelessWidget {
  const CesPersonRow({super.key, required this.icon, required this.label, this.detail, this.trailing});

  final IconData icon;
  final String label;
  final String? detail;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: scheme.surfaceContainerLowest, shape: BoxShape.circle),
            child: Icon(icon, size: 18, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: CestaFonts.family,
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                    color: scheme.onSurface,
                  ),
                ),
                if (detail case final detail?)
                  Text(
                    detail,
                    style: TextStyle(fontFamily: CestaFonts.family, fontSize: 13, color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          ?trailing,
        ],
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

/// A round 36 dp avatar with a person's [initials] (Figma "Avatar" 3:62).
class CesAvatar extends StatelessWidget {
  const CesAvatar({super.key, required this.initials});

  final String initials;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ExcludeSemantics(
      child: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: palette.toBuy, shape: BoxShape.circle),
        child: Text(
          initials,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontFamily: CestaFonts.family,
            fontWeight: FontWeight.w700,
            fontSize: 12,
            color: palette.onToBuy,
          ),
        ),
      ),
    );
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
