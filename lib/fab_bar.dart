import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'native_ui.dart';

/// Data model for each tab inside [LiquidGlassFabBar].
class FabBarItem {
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  const FabBarItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });
}

/// Faithful Flutter implementation of iOS 26 Liquid Glass FabBar
/// powered by `shaders/liquid_glass_fabbar.frag` (FragmentProgram):
/// - Offscreen 2D Canvas texture (`ui.Image` at devicePixelRatio)
/// - `sdRoundedBox` SDF lens with `rAF`/Ticker spring-lag jelly stretch
/// - Convex magnification + horizontal edge pinch + horizontal RGB chromatic aberration
/// - Outer bar shrink (`1.0 - 0.035 * u_press`) & specular rim reflection
/// - Zero full-width background bar + detached 1:1 tinted Liquid Glass FAB
class LiquidGlassFabBar extends StatefulWidget {
  final List<FabBarItem> items;
  final int currentIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onFabTap;
  final Widget fabChild;
  final String fabLabel;
  final Color accentColor;
  final bool isDark;

  const LiquidGlassFabBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onSelect,
    required this.onFabTap,
    required this.fabChild,
    required this.fabLabel,
    required this.accentColor,
    required this.isDark,
  });

  @override
  State<LiquidGlassFabBar> createState() => _LiquidGlassFabBarState();
}

class _LiquidGlassFabBarState extends State<LiquidGlassFabBar>
    with SingleTickerProviderStateMixin {
  static const double _pillHeight = 60;
  static const double _pillPad = 5;
  static const double _fabSize = 58;

  ui.FragmentProgram? _program;
  ui.FragmentShader? _shader;
  ui.Image? _texImage;
  double _texWidth = 0;
  double _texDpr = 0;
  int _texActiveIdx = -1;
  bool? _texIsDark;
  Color? _texAccent;
  bool _buildingTexture = false;

  late final Ticker _ticker;
  double _currentX = 0;
  double _targetX = 0;
  double _press = 0;
  double _targetPress = 0;
  double _stretch = 0;
  double _barWidth = 0;
  bool _isDragging = false;
  bool _fabPressed = false;
  int? _hoverIdx;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _loadShader();
  }

  Future<void> _loadShader() async {
    try {
      final prog = await ui.FragmentProgram.fromAsset(
          'shaders/liquid_glass_fabbar.frag');
      if (!mounted) return;
      setState(() {
        _program = prog;
        _shader = prog.fragmentShader();
      });
    } catch (_) {
      // Graceful fallback handled in build if shader cannot load
    }
  }

  @override
  void didUpdateWidget(covariant LiquidGlassFabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex && !_isDragging) {
      _syncTargetToIndex(widget.currentIndex, withPulse: true);
    }
    if (oldWidget.isDark != widget.isDark ||
        oldWidget.accentColor != widget.accentColor ||
        oldWidget.currentIndex != widget.currentIndex) {
      _scheduleTextureRebuild();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _shader?.dispose();
    _texImage?.dispose();
    super.dispose();
  }

  double _centerXForIndex(int idx, double width) {
    if (width <= 0 || widget.items.isEmpty) return 0;
    final innerW = width - (_pillPad * 2);
    final slotW = innerW / widget.items.length;
    return _pillPad + (idx + 0.5) * slotW;
  }

  void _syncTargetToIndex(int idx, {bool withPulse = false}) {
    if (_barWidth <= 0) return;
    _targetX = _centerXForIndex(idx, _barWidth);
    if (withPulse) {
      _targetPress = 0.85;
      Future.delayed(const Duration(milliseconds: 170), () {
        if (mounted && !_isDragging) {
          _targetPress = 0.0;
          _ensureTicking();
        }
      });
    }
    _ensureTicking();
  }

  void _ensureTicking() {
    if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  void _onTick(Duration _) {
    final diff = _targetX - _currentX;
    _currentX += diff * 0.24;
    _press += (_targetPress - _press) * 0.24;
    _stretch = math.min(14.0, diff.abs() * 0.3);

    final settled = diff.abs() < 0.08 &&
        (_targetPress - _press).abs() < 0.004 &&
        _stretch < 0.08 &&
        !_isDragging;

    if (settled) {
      _currentX = _targetX;
      _press = _targetPress;
      _stretch = 0;
      _ticker.stop();
    }

    if (mounted) setState(() {});
  }

  void _scheduleTextureRebuild() {
    if (_barWidth <= 0) return;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final activeIdx = _hoverIdx ?? widget.currentIndex;
    if (_texImage != null &&
        (_texWidth - _barWidth).abs() < 0.5 &&
        (_texDpr - dpr).abs() < 0.05 &&
        _texActiveIdx == activeIdx &&
        _texIsDark == widget.isDark &&
        _texAccent == widget.accentColor) {
      return;
    }
    if (_buildingTexture) return;
    _buildingTexture = true;

    _rasterizePillTexture(_barWidth, dpr, activeIdx).then((img) {
      _buildingTexture = false;
      if (!mounted) {
        img.dispose();
        return;
      }
      final old = _texImage;
      setState(() {
        _texImage = img;
        _texWidth = _barWidth;
        _texDpr = dpr;
        _texActiveIdx = activeIdx;
        _texIsDark = widget.isDark;
        _texAccent = widget.accentColor;
      });
      old?.dispose();
    }).catchError((_) {
      _buildingTexture = false;
    });
  }

  Future<ui.Image> _rasterizePillTexture(
      double width, double dpr, int activeIdx) async {
    final physW = math.max(1, (width * dpr).round());
    final physH = math.max(1, (_pillHeight * dpr).round());

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(dpr, dpr);

    final isDark = widget.isDark;
    final accent = widget.accentColor;
    final pillRect = Rect.fromLTWH(0, 0, width, _pillHeight);
    final pillRRect = RRect.fromRectAndRadius(
      pillRect,
      const Radius.circular(_pillHeight / 2),
    );

    // Translucent glass pill body (alpha < 1 so BackdropFilter shows through)
    final fillPaint = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 0),
        const Offset(0, _pillHeight),
        [
          isDark ? const Color(0xBD1D1F2C) : const Color(0xDBFFFFFF),
          isDark ? const Color(0xAD11121B) : const Color(0xC2F4F5F9),
        ],
      );
    canvas.drawRRect(pillRRect, fillPaint);

    // Crisp inner glass rim border
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = isDark
          ? Colors.white.withValues(alpha: 0.14)
          : Colors.white.withValues(alpha: 0.85);
    canvas.drawRRect(pillRRect.deflate(0.5), rimPaint);

    // Draw vector icons and labels for each tab
    final count = widget.items.length;
    final innerW = width - (_pillPad * 2);
    final slotW = innerW / count;
    final inactiveColor = isDark
        ? Colors.white.withValues(alpha: 0.62)
        : const Color(0xFF5A566B);

    for (var i = 0; i < count; i++) {
      final item = widget.items[i];
      final selected = i == activeIdx;
      final color = selected ? accent : inactiveColor;
      final cx = _pillPad + (i + 0.5) * slotW;

      final iconData = selected ? item.selectedIcon : item.icon;
      final iconPainter = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(iconData.codePoint),
          style: TextStyle(
            fontSize: 21,
            fontFamily: iconData.fontFamily,
            package: iconData.fontPackage,
            color: color,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      iconPainter.paint(canvas, Offset(cx - iconPainter.width / 2, 11));

      final labelPainter = TextPainter(
        text: TextSpan(
          text: item.label,
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: color,
            letterSpacing: -0.1,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: slotW - 4);
      labelPainter.paint(canvas, Offset(cx - labelPainter.width / 2, 35));
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(physW, physH);
    picture.dispose();
    return image;
  }

  double _applyRubberBand(double x, double width) {
    final minX = _centerXForIndex(0, width);
    final maxX = _centerXForIndex(widget.items.length - 1, width);
    if (x < minX) return minX + (x - minX) * 0.28;
    if (x > maxX) return maxX + (x - maxX) * 0.28;
    return x;
  }

  int _indexAtX(double x, double width) {
    final innerW = width - (_pillPad * 2);
    if (innerW <= 0) return widget.currentIndex;
    final rel = (x - _pillPad).clamp(0.0, innerW - 0.1);
    return (rel / (innerW / widget.items.length))
        .floor()
        .clamp(0, widget.items.length - 1);
  }

  void _onPointerDown(double localX, double width) {
    _isDragging = true;
    _targetPress = 1.0;
    _targetX = _applyRubberBand(localX, width);
    final idx = _indexAtX(localX, width);
    if (idx != _hoverIdx) {
      _hoverIdx = idx;
      _scheduleTextureRebuild();
    }
    _ensureTicking();
  }

  void _onPointerMove(double localX, double width) {
    if (!_isDragging) return;
    _targetX = _applyRubberBand(localX, width);
    final idx = _indexAtX(localX, width);
    if (idx != _hoverIdx) {
      AppHaptics.selection();
      _hoverIdx = idx;
      widget.onSelect(idx);
      _scheduleTextureRebuild();
    }
    _ensureTicking();
  }

  void _onPointerUp(double localX, double width) {
    if (!_isDragging) return;
    _isDragging = false;
    final idx = _indexAtX(localX, width);
    _hoverIdx = null;
    _targetPress = 0.0;
    _targetX = _centerXForIndex(idx, width);
    if (idx != widget.currentIndex) {
      AppHaptics.selection();
      widget.onSelect(idx);
    }
    _scheduleTextureRebuild();
    _ensureTicking();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final accent = widget.accentColor;
    final shadowColor = isDark
        ? Colors.black.withValues(alpha: 0.44)
        : Colors.black.withValues(alpha: 0.11);
    final fabFill = isDark
        ? const Color(0x9E14151F)
        : const Color(0xB8FFFFFF);
    final fabOutline = isDark
        ? accent.withValues(alpha: 0.36)
        : Colors.black.withValues(alpha: 0.06);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Main WebGL2/GLSL Liquid Glass Tab Bar Pill
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 296),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final totalW = constraints.maxWidth;
                    if ((_barWidth - totalW).abs() > 0.5) {
                      _barWidth = totalW;
                      if (_currentX == 0) {
                        _currentX = _centerXForIndex(widget.currentIndex, totalW);
                        _targetX = _currentX;
                      } else {
                        _targetX = _centerXForIndex(
                            _hoverIdx ?? widget.currentIndex, totalW);
                      }
                      WidgetsBinding.instance
                          .addPostFrameCallback((_) => _scheduleTextureRebuild());
                    }

                    final count = math.max(1, widget.items.length);
                    final baseHalfW =
                        (totalW - (_pillPad * 2)) / (count * 2.0);
                    final halfW = baseHalfW + _press * 4.0 + _stretch;
                    final halfH = 25.0 + _press * 6.5 - _stretch * 0.15;

                    return Container(
                      height: _pillHeight,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: [
                          BoxShadow(
                            color: shadowColor,
                            blurRadius: 24,
                            offset: const Offset(0, 8),
                            spreadRadius: -4,
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: BackdropFilter(
                          filter: ui.ImageFilter.blur(sigmaX: 26, sigmaY: 26),
                          child: Listener(
                            behavior: HitTestBehavior.opaque,
                            onPointerDown: (e) =>
                                _onPointerDown(e.localPosition.dx, totalW),
                            onPointerMove: (e) =>
                                _onPointerMove(e.localPosition.dx, totalW),
                            onPointerUp: (e) =>
                                _onPointerUp(e.localPosition.dx, totalW),
                            onPointerCancel: (e) =>
                                _onPointerUp(e.localPosition.dx, totalW),
                            child: (_program != null && _shader != null && _texImage != null)
                                ? CustomPaint(
                                    size: Size(totalW, _pillHeight),
                                    painter: _LiquidGlassShaderPainter(
                                      shader: _shader!,
                                      texImage: _texImage!,
                                      lensCenter:
                                          Offset(_currentX, _pillHeight * 0.5),
                                      lensHalf: Offset(halfW, halfH),
                                      press: _press,
                                      isDark: isDark,
                                    ),
                                  )
                                : _buildFallbackPill(totalW),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),

            const SizedBox(width: 10),

            // Detached 1:1 Circular Tinted Liquid Glass FAB
            Semantics(
              button: true,
              label: widget.fabLabel,
              child: GestureDetector(
                onTapDown: (_) => setState(() => _fabPressed = true),
                onTapUp: (_) => setState(() => _fabPressed = false),
                onTapCancel: () => setState(() => _fabPressed = false),
                onTap: () {
                  AppHaptics.medium();
                  widget.onFabTap();
                },
                child: AnimatedScale(
                  scale: _fabPressed ? 0.92 : 1.0,
                  duration: const Duration(milliseconds: 120),
                  curve: Curves.easeOutCubic,
                  child: Container(
                    width: _fabSize,
                    height: _fabSize,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: shadowColor,
                          blurRadius: 22,
                          offset: const Offset(0, 8),
                          spreadRadius: -4,
                        ),
                      ],
                    ),
                    child: ClipOval(
                      child: BackdropFilter(
                        filter: ui.ImageFilter.blur(sigmaX: 26, sigmaY: 26),
                        child: Container(
                          width: _fabSize,
                          height: _fabSize,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isDark
                                ? accent.withValues(alpha: 0.22)
                                : fabFill,
                            border: Border.all(color: fabOutline, width: 1),
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                accent.withValues(alpha: isDark ? 0.30 : 0.16),
                                fabFill,
                              ],
                            ),
                          ),
                          child: widget.fabChild,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFallbackPill(double totalW) {
    final isDark = widget.isDark;
    final accent = widget.accentColor;
    final inactiveColor = isDark
        ? Colors.white.withValues(alpha: 0.62)
        : const Color(0xFF5A566B);
    return Container(
      padding: const EdgeInsets.all(_pillPad),
      color: isDark ? const Color(0x9E14151F) : const Color(0xB8FFFFFF),
      child: Row(
        children: List.generate(widget.items.length, (i) {
          final item = widget.items[i];
          final selected = i == widget.currentIndex;
          return Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  selected ? item.selectedIcon : item.icon,
                  size: 21,
                  color: selected ? accent : inactiveColor,
                ),
                const SizedBox(height: 2),
                Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? accent : inactiveColor,
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }
}

class _LiquidGlassShaderPainter extends CustomPainter {
  final ui.FragmentShader shader;
  final ui.Image texImage;
  final Offset lensCenter;
  final Offset lensHalf;
  final double press;
  final bool isDark;

  _LiquidGlassShaderPainter({
    required this.shader,
    required this.texImage,
    required this.lensCenter,
    required this.lensHalf,
    required this.press,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Uniform order matches shaders/liquid_glass_fabbar.frag:
    // 0,1: u_res | 2,3: u_lensCenter | 4,5: u_lensHalf | 6: u_press | 7: u_dark
    shader.setFloat(0, size.width);
    shader.setFloat(1, size.height);
    shader.setFloat(2, lensCenter.dx);
    shader.setFloat(3, lensCenter.dy);
    shader.setFloat(4, lensHalf.dx);
    shader.setFloat(5, lensHalf.dy);
    shader.setFloat(6, press);
    shader.setFloat(7, isDark ? 1.0 : 0.0);
    shader.setImageSampler(0, texImage);

    final paint = Paint()..shader = shader;
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _LiquidGlassShaderPainter oldDelegate) {
    return oldDelegate.lensCenter != lensCenter ||
        oldDelegate.lensHalf != lensHalf ||
        oldDelegate.press != press ||
        oldDelegate.isDark != isDark ||
        oldDelegate.texImage != texImage;
  }
}
