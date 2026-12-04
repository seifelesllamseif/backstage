import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// Garden palette: deep-forest ink on warm cream, leaf green as the one loud
// colour. Matches the 3D scene's sky and lawn so the WebView never looks
// pasted in.
class Palette {
  static const paper = Color(0xFFF6F3EA);
  static const card = Color(0xFFFFFFFF);
  static const ink = Color(0xFF1E3A2B);
  static const muted = Color(0xFF7A877E);
  static const line = Color(0xFFE9E5D9);
  static const leaf = Color(0xFF3E9B4F);
  static const leafDark = Color(0xFF2C7A3B);
  static const leafSoft = Color(0xFFE3F1DD);
  static const sun = Color(0xFFF5A524);
  static const sunSoft = Color(0xFFFDF0D5);
  static const sky = Color(0xFFCFE7EF);
  static const skySoft = Color(0xFFE6F2F6);
}

const font = 'Nunito';

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    fontFamily: font,
    colorScheme: ColorScheme.fromSeed(
      seedColor: Palette.leaf,
      surface: Palette.paper,
      primary: Palette.leaf,
      onSurface: Palette.ink,
    ),
    scaffoldBackgroundColor: Palette.paper,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: Palette.ink, displayColor: Palette.ink, fontFamily: font),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: Palette.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Palette.paper,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
      hintStyle: const TextStyle(color: Palette.muted, fontWeight: FontWeight.w500),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Palette.leaf, width: 2),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Palette.ink,
      behavior: SnackBarBehavior.floating,
      contentTextStyle: const TextStyle(fontFamily: font, fontWeight: FontWeight.w700, color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Palette.card,
      showDragHandle: true,
      dragHandleColor: Palette.line,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.all(Colors.white),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Palette.leaf : Palette.line),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: Palette.muted,
        textStyle: const TextStyle(fontFamily: font, fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
  );
}

Color hexColor(String? hex, [Color fallback = Palette.leaf]) {
  if (hex == null || !hex.startsWith('#') || hex.length != 7) return fallback;
  return Color(int.parse('FF${hex.substring(1)}', radix: 16));
}

/// Darker shade of a colour, for the "3D" lip under chunky buttons.
Color shade(Color c, [double by = 0.18]) {
  final h = HSLColor.fromColor(c);
  return h.withLightness((h.lightness - by).clamp(0, 1)).toColor();
}

/// Shrinks a little under the finger, like a real button.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.scale = 0.96});
  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  void _set(bool v) => widget.onTap == null ? null : setState(() => _down = v);
  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap == null
            ? null
            : () {
                HapticFeedback.lightImpact();
                widget.onTap!();
              },
        child: AnimatedScale(
          scale: _down ? widget.scale : 1,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      );
}

/// The main call to action: a chunky pill with a darker lip that sinks
/// when pressed.
class BigButton extends StatefulWidget {
  const BigButton({super.key, required this.label, this.onTap, this.icon, this.busy = false});
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool busy;
  @override
  State<BigButton> createState() => _BigButtonState();
}

class _BigButtonState extends State<BigButton> {
  bool _down = false;
  @override
  Widget build(BuildContext context) {
    final on = widget.onTap != null && !widget.busy;
    final c = on ? Palette.leaf : Palette.line;
    const lip = 4.0;
    return Semantics(
      button: true,
      label: widget.label,
      child: GestureDetector(
        onTapDown: on ? (_) => setState(() => _down = true) : null,
        onTapUp: on ? (_) => setState(() => _down = false) : null,
        onTapCancel: () => setState(() => _down = false),
        onTap: on
            ? () {
                HapticFeedback.mediumImpact();
                widget.onTap!();
              }
            : null,
        child: SizedBox(
          height: 56 + lip,
          child: Stack(children: [
            Positioned.fill(
              top: lip,
              child: DecoratedBox(
                decoration: BoxDecoration(color: shade(c), borderRadius: BorderRadius.circular(18)),
              ),
            ),
            AnimatedPositioned(
              duration: const Duration(milliseconds: 80),
              left: 0,
              right: 0,
              top: _down ? lip : 0,
              height: 56,
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(18)),
                child: widget.busy
                    ? const CupertinoActivityIndicator(color: Colors.white)
                    : Row(mainAxisSize: MainAxisSize.min, children: [
                        if (widget.icon != null) ...[
                          Icon(widget.icon, color: on ? Colors.white : Palette.muted, size: 20),
                          const SizedBox(width: 8),
                        ],
                        Text(
                          widget.label,
                          style: TextStyle(
                            color: on ? Colors.white : Palette.muted,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Round frosted button that floats over the 3D scene.
class GlassButton extends StatelessWidget {
  const GlassButton({super.key, required this.icon, required this.label, this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: Pressable(
          onTap: onTap,
          scale: 0.9,
          child: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.78),
              shape: BoxShape.circle,
              boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 12, offset: Offset(0, 4))],
            ),
            child: Icon(icon, size: 21, color: Palette.ink),
          ),
        ),
      );
}

const h1 = TextStyle(fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: -0.6, height: 1.1);
const h2 = TextStyle(fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: -0.3);
const label = TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.1, color: Palette.muted);
const body = TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Palette.muted, height: 1.4);
