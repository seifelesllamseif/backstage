import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// Apple Fitness: true black, #1C1C1E cards, white type, and the bright
// ring colours as the only accents. The system font (SF Pro on iOS).
class Palette {
  static const bg = Color(0xFF000000);
  static const card = Color(0xFF1C1C1E);
  static const tile = Color(0xFF2C2C2E); // raised bits inside a card
  static const ink = Color(0xFFFFFFFF);
  static const muted = Color(0xFF8E8E93);
  static const line = Color(0xFF38383A);
  static const leaf = Color(0xFFA6FF00); // Fitness exercise green
  static const sprout = Color(0xFF3A4D1A); // dim green for past days
  static const forest = leaf; // primary buttons: green, black label
  static const flame = Color(0xFFFF9F0A);
  static const sky = Color(0xFF00E5FF);
  static const dusk = sky;
  static const plum = Color(0xFFBF5AF2);
  static const blossom = Color(0xFFFF2D6F); // Fitness move pink
  static const red = Color(0xFFFF453A);

  /// One per branch, outer ring first.
  static const rings = [leaf, sky, blossom, flame, plum, Color(0xFFFFD60A), Color(0xFF64D2FF)];
}

/// Rounded SF for numbers, as Fitness uses; falls back to SF Pro.
const rounded = '.SF Pro Rounded';

/// iOS 26+ draws Liquid Glass itself; everywhere else gets a Flutter
/// stand-in.
bool get nativeGlass => PlatformVersion.shouldUseNativeGlass;

/// Room the floating tab bar takes at the bottom of every tab.
const tabBarSpace = 104.0;

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: Palette.leaf,
      brightness: Brightness.dark,
      surface: Palette.bg,
      primary: Palette.leaf,
      onSurface: Palette.ink,
    ),
    scaffoldBackgroundColor: Palette.bg,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    cupertinoOverrideTheme: const CupertinoThemeData(primaryColor: Palette.forest, brightness: Brightness.dark),
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: Palette.ink, displayColor: Palette.ink),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Palette.tile,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      hintStyle: const TextStyle(color: Palette.muted, fontWeight: FontWeight.w400),
      prefixIconColor: Palette.muted,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Palette.leaf, width: 1.5),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Palette.tile,
      behavior: SnackBarBehavior.floating,
      contentTextStyle: const TextStyle(fontWeight: FontWeight.w600, color: Colors.white, fontSize: 15),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: Palette.forest,
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
      ),
    ),
  );
}

Color hexColor(String? hex, [Color fallback = Palette.leaf]) {
  if (hex == null || !hex.startsWith('#') || hex.length != 7) return fallback;
  return Color(int.parse('FF${hex.substring(1)}', radix: 16));
}

// ─── Type ──────────────────────────────────────────────────────────────

const largeTitle = TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: -1.1, height: 1.1);
const title = TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.5);
const section = TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.4);
const headline = TextStyle(fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: -0.2);
const body = TextStyle(fontSize: 15, color: Palette.muted, height: 1.35, letterSpacing: -0.1);
const caption = TextStyle(fontSize: 13, color: Palette.muted, fontWeight: FontWeight.w500);
const number = TextStyle(
  fontFamily: rounded,
  fontSize: 42,
  fontWeight: FontWeight.w700,
  letterSpacing: -1.2,
  height: 1,
  fontFeatures: [FontFeature.tabularFigures()],
);

// ─── Pieces ────────────────────────────────────────────────────────────

/// Shrinks a little under the finger, like a real button.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.scale = 0.97});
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
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOut,
      child: widget.child,
    ),
  );
}

/// The one call to action on a screen: a forest capsule.
class BigButton extends StatelessWidget {
  const BigButton({super.key, required this.label, this.onTap, this.icon, this.busy = false});
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool busy;
  @override
  Widget build(BuildContext context) {
    final on = onTap != null && !busy;
    return Semantics(
      button: true,
      label: label,
      child: Pressable(
        onTap: on ? onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: 54,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on || busy ? Palette.forest : Palette.line,
            borderRadius: BorderRadius.circular(27),
          ),
          child: busy
              ? const CupertinoActivityIndicator(color: Palette.bg)
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, color: on ? Palette.bg : Palette.muted, size: 19),
                      const SizedBox(width: 8),
                    ],
                    Text(
                      label,
                      style: TextStyle(
                        color: on ? Palette.bg : Palette.muted,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Round glass button over the scene: a native Liquid Glass button on iOS,
/// a frosted circle elsewhere.
class GlassButton extends StatelessWidget {
  const GlassButton({
    super.key,
    required this.symbol,
    required this.icon,
    required this.label,
    this.onTap,
    this.tint,
    this.dark = false,
  });
  final String symbol; // SF Symbol name, iOS
  final IconData icon; // everywhere else
  final String label;
  final VoidCallback? onTap;
  final Color? tint; // set for the prominent, coloured style
  final bool dark; // over a night sky: native glass goes dark, so the icon goes white
  @override
  Widget build(BuildContext context) {
    if (nativeGlass) {
      return CNButton.icon(
        icon: CNSymbol(symbol, size: 18, color: tint == null && !dark ? Palette.ink : Colors.white),
        tint: tint,
        semanticLabel: label,
        onPressed: onTap,
        config: CNButtonConfig(style: tint == null ? CNButtonStyle.glass : CNButtonStyle.prominentGlass),
      );
    }
    return Semantics(
      button: true,
      label: label,
      child: Pressable(
        onTap: onTap,
        scale: 0.9,
        child: Frosted(
          radius: 23,
          color: tint,
          child: SizedBox(
            width: 46,
            height: 46,
            child: Icon(icon, size: 20, color: tint == null ? Palette.ink : Colors.white),
          ),
        ),
      ),
    );
  }
}

/// Blurred translucent panel: the non-iOS stand-in for glass.
class Frosted extends StatelessWidget {
  const Frosted({super.key, required this.child, required this.radius, this.color});
  final Widget child;
  final double radius;
  final Color? color;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      boxShadow: const [BoxShadow(color: Color(0x1A15241B), blurRadius: 20, offset: Offset(0, 6))],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color ?? Palette.card.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08), width: 0.8),
          ),
          child: child,
        ),
      ),
    ),
  );
}

/// White rounded card of rows with hairlines between, iOS Settings style.
class Group extends StatelessWidget {
  const Group({super.key, required this.children, this.indent = 60});
  final List<Widget> children;
  final double indent; // hairlines start after the row's icon
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(color: Palette.card, borderRadius: BorderRadius.circular(24)),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, c) in children.indexed) ...[
          if (i > 0) Divider(height: 1, thickness: 0.6, indent: indent, color: Palette.line),
          c,
        ],
      ],
    ),
  );
}

/// Tinted square holding a glyph in [color], like Fitness's metric icons.
class IconTile extends StatelessWidget {
  const IconTile(this.icon, this.color, {super.key, this.size = 32});
  final IconData icon;
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(size * 0.3), color: color.withValues(alpha: 0.18)),
    child: Icon(icon, color: color, size: size * 0.54),
  );
}

/// Progress ring with a rounded cap, drawn in from zero.
class Ring extends StatelessWidget {
  const Ring({super.key, required this.value, required this.color, this.size = 44, this.stroke = 5, this.child});
  final double value;
  final Color color;
  final double size, stroke;
  final Widget? child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: value.clamp(0, 1)),
    duration: const Duration(milliseconds: 900),
    curve: Curves.easeOutCubic,
    builder: (_, v, _) => CustomPaint(
      painter: _RingPainter(v, color, stroke),
      child: SizedBox(
        width: size,
        height: size,
        child: Center(child: child),
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.color, this.stroke);
  final double value, stroke;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, p..color = color.withValues(alpha: 0.22));
    if (value > 0) canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * value, false, p..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value || old.color != color;
}

/// iOS 26 style sheet: floats off the screen edges with big round corners.
Future<T?> showSheet<T>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  elevation: 0,
  builder: (c) => Padding(
    padding: EdgeInsets.fromLTRB(
      8,
      0,
      8,
      math.max(8.0, MediaQuery.paddingOf(c).bottom - 14) + MediaQuery.viewInsetsOf(c).bottom,
    ),
    child: Container(
      decoration: BoxDecoration(color: Palette.bg, borderRadius: BorderRadius.circular(38)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 5,
              margin: const EdgeInsets.only(top: 8, bottom: 12),
              decoration: BoxDecoration(color: Palette.line, borderRadius: BorderRadius.circular(3)),
            ),
          ),
          Flexible(child: builder(c)),
        ],
      ),
    ),
  ),
);

// ─── Motion ────────────────────────────────────────────────────────────

/// Fades and rises into place once, [index] steps after its siblings.
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.child, this.index = 0});
  final Widget child;
  final int index;
  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  late final _t = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
  @override
  void initState() {
    super.initState();
    Future.delayed(Duration(milliseconds: 45 * widget.index.clamp(0, 10)), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _t,
    child: SlideTransition(
      position: Tween(begin: const Offset(0, 0.12), end: Offset.zero).animate(_t),
      child: widget.child,
    ),
  );
}

/// Text that rolls up to its new value instead of jumping.
class Rolling extends StatelessWidget {
  const Rolling(this.text, {super.key, this.style});
  final String text;
  final TextStyle? style;
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 320),
    switchInCurve: Curves.easeOutBack,
    switchOutCurve: Curves.easeIn,
    layoutBuilder: (cur, prev) => Stack(alignment: Alignment.centerRight, children: [...prev, ?cur]),
    transitionBuilder: (child, a) {
      final incoming = child.key == ValueKey(text);
      return ClipRect(
        child: SlideTransition(
          position: Tween(begin: Offset(0, incoming ? 0.8 : -0.8), end: Offset.zero).animate(a),
          child: FadeTransition(opacity: a, child: child),
        ),
      );
    },
    child: Text(text, key: ValueKey(text), style: style),
  );
}

/// Replays a short fade-and-settle every time [active] turns on.
class TabEntrance extends StatefulWidget {
  const TabEntrance({super.key, required this.active, required this.child});
  final bool active;
  final Widget child;
  @override
  State<TabEntrance> createState() => _TabEntranceState();
}

class _TabEntranceState extends State<TabEntrance> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 300), value: 1);
  late final _t = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
  @override
  void didUpdateWidget(TabEntrance old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: 0.0, end: 1.0).animate(_t),
    child: ScaleTransition(scale: Tween(begin: 0.97, end: 1.0).animate(_t), child: widget.child),
  );
}
