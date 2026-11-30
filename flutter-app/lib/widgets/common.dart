// Shared pieces: the blue header with the pigeon, the orange main button,
// info / success boxes and section cards.
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// The blue header at the top of each screen: club name, title and a pigeon.
class AvHeader extends StatelessWidget {
  const AvHeader({super.key, required this.title, this.club, this.pigeon = 'pigeon-front', this.subtitle});
  final String title;
  final String? club;
  final String? subtitle;
  final String pigeon;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      decoration: const BoxDecoration(gradient: headerGradient),
      padding: EdgeInsets.fromLTRB(20, top + 14, 120, 16),
      constraints: BoxConstraints(minHeight: top + 96),
      child: Stack(clipBehavior: Clip.none, children: [
        Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (club != null && club!.isNotEmpty)
            Text(club!.toUpperCase(), style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
          const SizedBox(height: 2),
          Text(title, style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.4)),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(subtitle!, style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 14)),
          ],
        ]),
        Positioned(
          right: -112,
          bottom: -16,
          top: -6,
          child: Image.asset('assets/images/$pigeon.webp', fit: BoxFit.contain, alignment: Alignment.bottomRight, width: 110, excludeFromSemantics: true),
        ),
      ]),
    );
  }
}

/// The orange pill button for a screen's main action.
class MainButton extends StatelessWidget {
  const MainButton({super.key, required this.label, required this.onPressed, this.icon, this.busy = false});
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: Opacity(
        opacity: enabled ? 1 : 0.6,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: orangeGradient,
            borderRadius: BorderRadius.circular(999),
            boxShadow: const [BoxShadow(color: Color(0x55FF5E1A), blurRadius: 18, offset: Offset(0, 8))],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: enabled ? onPressed : null,
              child: SizedBox(
                height: 56,
                child: Center(
                  child: busy
                      ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                      : Row(mainAxisSize: MainAxisSize.min, children: [
                          if (icon != null) ...[Icon(icon, color: Colors.white), const SizedBox(width: 10)],
                          Text(label, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
                        ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum NoteKind { info, ok, warn, bad }

/// A light coloured box with an icon and text.
class Note extends StatelessWidget {
  const Note(this.text, {super.key, this.kind = NoteKind.info});
  final String text;
  final NoteKind kind;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon) = switch (kind) {
      NoteKind.info => (AvColors.blueLight, const Color(0xFF123B7A), Icons.info_outline),
      NoteKind.ok => (AvColors.okBg, AvColors.ok, Icons.check_circle_outline),
      NoteKind.warn => (AvColors.warnBg, AvColors.warn, Icons.error_outline),
      NoteKind.bad => (AvColors.badBg, AvColors.bad, Icons.cancel_outlined),
    };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: fg, size: 22),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: TextStyle(color: fg, fontSize: 14, height: 1.4))),
      ]),
    );
  }
}

/// A white rounded card with an optional icon tile and heading.
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, this.title, this.subtitle, this.icon, required this.child});
  final String? title;
  final String? subtitle;
  final IconData? icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title != null) ...[
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (icon != null) ...[
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(color: AvColors.blueLight, borderRadius: BorderRadius.circular(14)),
                  child: Icon(icon, color: AvColors.blue),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title!, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AvColors.ink)),
                  if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(subtitle!, style: const TextStyle(color: AvColors.muted, fontSize: 14))),
                ]),
              ),
            ]),
            const SizedBox(height: 14),
          ],
          child,
        ]),
      ),
    );
  }
}

/// A small coloured pill (Open, Verified, DQ…).
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.kind = NoteKind.info});
  final String text;
  final NoteKind kind;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (kind) {
      NoteKind.info => (const Color(0xFFEEF3FB), const Color(0xFF334155)),
      NoteKind.ok => (AvColors.okBg, AvColors.ok),
      NoteKind.warn => (AvColors.warnBg, AvColors.warn),
      NoteKind.bad => (AvColors.badBg, AvColors.bad),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(text, style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}

void showMessage(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), backgroundColor: error ? AvColors.bad : AvColors.ink, behavior: SnackBarBehavior.floating));
}
