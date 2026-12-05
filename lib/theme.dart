import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Tema AlergiQ — Light Mode default + live toggle ke Dark Mode.
class AppTheme {
  static final ValueNotifier<bool> isDarkNotifier = ValueNotifier<bool>(false);
  static bool get isDark => isDarkNotifier.value;

  static void setDark(bool dark) {
    if (isDarkNotifier.value != dark) {
      isDarkNotifier.value = dark;
    }
  }

  static void toggle() => setDark(!isDarkNotifier.value);

  static Color get bg =>
      isDark ? const Color(0xFF1A1721) : const Color(0xFFF6F5FA);
  static Color get surface =>
      isDark ? const Color(0xFF242030) : const Color(0xFFFFFFFF);
  static Color get surface2 =>
      isDark ? const Color(0xFF2A2633) : const Color(0xFFEEEBF6);
  static Color get accent =>
      isDark ? const Color(0xFFA78BFA) : const Color(0xFF7C3AED);
  static Color get accentDeep =>
      isDark ? const Color(0xFF8B5CF6) : const Color(0xFF6D28D9);
  static Color get bubble =>
      isDark ? const Color(0xFF3A2E5C) : const Color(0xFFEDE9FE);
  static Color get text =>
      isDark ? const Color(0xFFFFFFFF) : const Color(0xFF171324);
  static Color get muted =>
      isDark ? const Color(0xFF9CA3AF) : const Color(0xFF645E78);
  static Color get borderSubtle =>
      isDark ? const Color(0x18FFFFFF) : const Color(0x1A171324);
  static Color get success =>
      isDark ? const Color(0xFF34D399) : const Color(0xFF16A34A);
  static Color get warning =>
      isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
  static Color get danger =>
      isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
  static Color get onAccent =>
      isDark ? const Color(0xFF17131F) : Colors.white;
  static Color get floatingShadow =>
      isDark ? const Color(0x66000000) : const Color(0x18171324);

  /// Bottom clearance for screens hosted inside MainNav's floating pill bar.
  static const double navBarClearance = 108.0;

  static ThemeData get currentTheme => _buildTheme(isDark);
  static ThemeData get light => _buildTheme(false);
  static ThemeData get dark => _buildTheme(true);

  static ThemeData _buildTheme(bool dark) {
    final bgColor = dark ? const Color(0xFF1A1721) : const Color(0xFFF6F5FA);
    final surfaceColor =
        dark ? const Color(0xFF242030) : const Color(0xFFFFFFFF);
    final accentColor =
        dark ? const Color(0xFFA78BFA) : const Color(0xFF7C3AED);
    final accentDeepColor =
        dark ? const Color(0xFF8B5CF6) : const Color(0xFF6D28D9);
    final textColor = dark ? const Color(0xFFFFFFFF) : const Color(0xFF171324);
    final mutedColor =
        dark ? const Color(0xFF9CA3AF) : const Color(0xFF645E78);
    final borderColor =
        dark ? const Color(0x18FFFFFF) : const Color(0x1A171324);
    final onAccentColor = dark ? const Color(0xFF17131F) : Colors.white;

    return ThemeData(
      useMaterial3: true,
      brightness: dark ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor: bgColor,
      colorScheme: dark
          ? ColorScheme.dark(
              primary: accentColor,
              secondary: accentDeepColor,
              surface: surfaceColor,
              onPrimary: onAccentColor,
              onSurface: textColor,
            )
          : ColorScheme.light(
              primary: accentColor,
              secondary: accentDeepColor,
              surface: surfaceColor,
              onPrimary: onAccentColor,
              onSurface: textColor,
            ),
      appBarTheme: AppBarTheme(
        toolbarHeight: 68,
        backgroundColor: bgColor,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: false,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
          statusBarBrightness: dark ? Brightness.dark : Brightness.light,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarDividerColor: Colors.transparent,
          systemNavigationBarIconBrightness:
              dark ? Brightness.light : Brightness.dark,
        ),
        iconTheme: IconThemeData(color: textColor),
        titleTextStyle: TextStyle(
          color: textColor,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          fontStyle: FontStyle.italic,
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: accentColor,
          foregroundColor: onAccentColor,
          elevation: 0,
          minimumSize: const Size.fromHeight(52),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: accentColor,
          side: BorderSide(color: accentColor),
          minimumSize: const Size.fromHeight(52),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.selected)
                  ? accentColor
                  : surfaceColor),
          foregroundColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.selected)
                  ? onAccentColor
                  : textColor),
          side: WidgetStateProperty.all(BorderSide(color: borderColor)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceColor,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: accentColor, width: 1.5),
        ),
        hintStyle: TextStyle(color: mutedColor),
        labelStyle: TextStyle(color: mutedColor),
        prefixIconColor: mutedColor,
      ),
      cardTheme: CardThemeData(
        color: surfaceColor,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: borderColor),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
    );
  }
}

/// Editorial italic AppBar title: 2 baris (baris kedua warna ungu),
/// mulai besar saat awal load lalu mengecil halus.
class AnimatedItalicHeader extends StatefulWidget {
  final String title;
  final String? accentText;
  final Widget? trailing;
  final double startSize;
  final double endSize;

  const AnimatedItalicHeader({
    super.key,
    required this.title,
    this.accentText,
    this.trailing,
    this.startSize = 23.0,
    this.endSize = 17.5,
  });

  @override
  State<AnimatedItalicHeader> createState() => _AnimatedItalicHeaderState();
}

class _AnimatedItalicHeaderState extends State<AnimatedItalicHeader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 820),
  )..forward();

  late final Animation<double> _progress = CurvedAnimation(
    parent: _ctrl,
    curve: const Cubic(0.16, 1.0, 0.3, 1.0),
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final String line1;
    final String? line2;
    if (widget.accentText != null && widget.accentText!.trim().isNotEmpty) {
      line1 = widget.title.trim();
      line2 = widget.accentText!.trim();
    } else {
      final words = widget.title
          .trim()
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      if (words.length >= 2) {
        final splitIdx = words.length == 2 ? 1 : words.length - 1;
        line1 = words.sublist(0, splitIdx).join(' ');
        line2 = words.sublist(splitIdx).join(' ');
      } else {
        line1 = widget.title.trim();
        line2 = null;
      }
    }

    final initialRatio = widget.startSize / widget.endSize;
    final headerContent = RepaintBoundary(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Flexible(
            child: Text.rich(
              TextSpan(
                text: line1,
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: widget.endSize,
                  fontStyle: FontStyle.italic,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  height: 1.08,
                ),
                children: [
                  if (line2 != null)
                    TextSpan(
                      text: '\n$line2',
                      style: TextStyle(
                        color: AppTheme.accent,
                        fontSize: widget.endSize,
                        fontStyle: FontStyle.italic,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                        height: 1.08,
                      ),
                    ),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (widget.trailing != null) ...[
            const SizedBox(width: 8),
            widget.trailing!,
          ],
        ],
      ),
    );

    return AnimatedBuilder(
      animation: _progress,
      child: headerContent,
      builder: (_, child) {
        final t = _progress.value;
        final scale = 1.0 + (initialRatio - 1.0) * (1.0 - t);
        final dy = 4.0 * (1.0 - t);
        final opacity = (0.6 + 0.4 * t).clamp(0.0, 1.0);
        return Opacity(
          opacity: opacity,
          child: Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.centerLeft,
              filterQuality: FilterQuality.medium,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// Progress bar tersegmen ala design (2/5, 3/5, dst)
class StepProgress extends StatelessWidget {
  final int step; // 1..5
  final int total;
  const StepProgress({super.key, required this.step, this.total = 5});

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: List.generate(total, (i) {
            final active = i < step;
            return Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                height: 5,
                decoration: BoxDecoration(
                  color: active ? AppTheme.accent : AppTheme.surface2,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 6),
        Text(
          'Langkah $step dari $total',
          style: TextStyle(
            color: AppTheme.muted,
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

/// Native overscroll stretch on Android + smooth scroll physics across menus.
class NativeScrollBehavior extends MaterialScrollBehavior {
  const NativeScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
      BuildContext context, Widget child, ScrollableDetails details) {
    final platform = getPlatform(context);
    if (platform == TargetPlatform.android ||
        platform == TargetPlatform.fuchsia) {
      return StretchingOverscrollIndicator(
        axisDirection: details.direction,
        child: child,
      );
    }
    return child;
  }
}

/// Tactile press scale (97%) replacing flat web-like taps.
class TapScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final bool haptic;

  const TapScale({
    super.key,
    required this.child,
    this.onTap,
    this.haptic = true,
  });

  @override
  State<TapScale> createState() => _TapScaleState();
}

class _TapScaleState extends State<TapScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.haptic) HapticFeedback.lightImpact();
              widget.onTap!();
            },
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// Lightweight shimmer placeholder card replacing generic spinners.
class SkeletonCard extends StatefulWidget {
  final double height;
  final double radius;
  const SkeletonCard({super.key, this.height = 84, this.radius = 16});

  @override
  State<SkeletonCard> createState() => _SkeletonCardState();
}

class _SkeletonCardState extends State<SkeletonCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        final v = _ctrl.value * 2 - 0.5;
        return Container(
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            border: Border.all(color: AppTheme.borderSubtle),
            gradient: LinearGradient(
              begin: Alignment(v - 0.6, -0.2),
              end: Alignment(v + 0.6, 0.2),
              colors: [
                AppTheme.surface,
                AppTheme.surface2,
                AppTheme.surface,
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Collapsing SliverAppBar wrapper with italic 2-line header.
class NativeSliverHeader extends StatelessWidget {
  final String title;
  final String? accentText;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;

  const NativeSliverHeader({
    super.key,
    required this.title,
    this.accentText,
    this.actions,
    this.bottom,
  });

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    return SliverAppBar(
      pinned: true,
      stretch: true,
      expandedHeight: 92,
      toolbarHeight: 68,
      backgroundColor: AppTheme.bg,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      actions: actions,
      bottom: bottom,
      flexibleSpace: FlexibleSpaceBar(
        titlePadding: const EdgeInsetsDirectional.only(start: 20, bottom: 12),
        title: AnimatedItalicHeader(
          title: title,
          accentText: accentText,
          startSize: 22.0,
          endSize: 17.5,
        ),
      ),
    );
  }
}
