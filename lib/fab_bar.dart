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
/// powered by `shaders/liquid_glass_fabbar.frag`:
/// - Extra canvas padding (`_padX`, `_padY`) so the active glass bubble
///   protrudes vertically & horizontally ("offside") outside the pill bounds
/// - Entire frosted pill bar shrinks (`1.0 - 0.065 * u_press`) when pressed
/// - Convex magnification + horizontal edge pinch + RGB chromatic aberration
/// - `Ticker` 60–120fps spring-lag jelly stretch + rubber-band edge drag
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
  static const double _pillHeight = 58;
  static const double _pillPad = 5;
  static const double _padX = 18;
  static const double _padY = 12;
  static const double _canvasHeight = _pillHeight + (_padY * 2);
  static const double _fabSize = 56;

  ui.FragmentProgram? _program;
  ui.FragmentShader? _shader;
  ui.Image? _texImage;
  double _texPillWidth = 0;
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
  double _pillWidth = 0;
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
    } catch (_) {}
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

  double _centerXForIndex(int idx, double pillW) {
    if (pillW <= 0 || widget.items.isEmpty) return _padX;
    final innerW = pillW - (_pillPad * 2);
    final slotW = innerW / widget.items.length;
    return _padX + _pillPad + (idx + 0.5) * slotW;
  }

  void _syncTargetToIndex(int idx, {bool withPulse = false}) {
    if (_pillWidth <= 0) return;
    _targetX = _centerXForIndex(idx, _pillWidth);
    if (withPulse) {
      _targetPress = 1.0;
      Future.delayed(const Duration(milliseconds: 210), () {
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
    if (_pillWidth <= 0) return;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final activeIdx = _hoverIdx ?? widget.currentIndex;
    if (_texImage != null &&
        (_texPillWidth - _pillWidth).abs() < 0.5 &&
        (_texDpr - dpr).abs() < 0.05 &&
        _texActiveIdx == activeIdx &&
        _texIsDark == widget.isDark &&
        _texAccent == widget.accentColor) {
      return;
    }
    if (_buildingTexture) return;
    _buildingTexture = true;

    _rasterizePillTexture(_pillWidth, dpr, activeIdx).then((img) {
      _buildingTexture = false;
      if (!mounted) {
        img.dispose();
        return;
      }
      final old = _texImage;
      setState(() {
        _texImage = img;
        _texPillWidth = _pillWidth;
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
      double pillW, double dpr, int activeIdx) async {
    final canvasW = pillW + (_padX * 2);
    final physW = math.max(1, (canvasW * dpr).round());
    final physH = math.max(1, (_canvasHeight * dpr).round());

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(dpr, dpr);

    // Draw ONLY crisp vector icons and labels on transparent canvas
    // (outer container color lives in the shrinking frosted BackdropFilter behind it)
    final isDark = widget.isDark;
    final accent = widget.accentColor;
    final count = widget.items.length;
    final innerW = pillW - (_pillPad * 2);
    final slotW = innerW / count;
    final inactiveColor = isDark
        ? Colors.white.withValues(alpha: 0.68)
        : const Color(0xFF4C485C);

    for (var i = 0; i < count; i++) {
      final item = widget.items[i];
      final selected = i == activeIdx;
      final color = selected ? accent : inactiveColor;
      final cx = _padX + _pillPad + (i + 0.5) * slotW;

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
      iconPainter.paint(canvas, Offset(cx - iconPainter.width / 2, _padY + 10));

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
      labelPainter.paint(
          canvas, Offset(cx - labelPainter.width / 2, _padY + 34));
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(physW, physH);
    picture.dispose();
    return image;
  }

  double _applyRubberBand(double rawCanvasX, double pillW) {
    final minX = _centerXForIndex(0, pillW);
    final maxX = _centerXForIndex(widget.items.length - 1, pillW);
    if (rawCanvasX < minX) return minX + (rawCanvasX - minX) * 0.34;
    if (rawCanvasX > maxX) return maxX + (rawCanvasX - maxX) * 0.34;
    return rawCanvasX;
  }

  int _indexAtCanvasX(double canvasX, double pillW) {
    final innerW = pillW - (_pillPad * 2);
    if (innerW <= 0) return widget.currentIndex;
    final rel = (canvasX - _padX - _pillPad).clamp(0.0, innerW - 0.1);
    return (rel / (innerW / widget.items.length))
        .floor()
        .clamp(0, widget.items.length - 1);
  }

  void _onPointerDown(double localCanvasX, double pillW) {
    _isDragging = true;
    _targetPress = 1.0;
    _targetX = _applyRubberBand(localCanvasX, pillW);
    final idx = _indexAtCanvasX(localCanvasX, pillW);
    if (idx != _hoverIdx) {
      _hoverIdx = idx;
      _scheduleTextureRebuild();
    }
    _ensureTicking();
  }

  void _onPointerMove(double localCanvasX, double pillW) {
    if (!_isDragging) return;
    _targetX = _applyRubberBand(localCanvasX, pillW);
    final idx = _indexAtCanvasX(localCanvasX, pillW);
    if (idx != _hoverIdx) {
      AppHaptics.selection();
      _hoverIdx = idx;
      widget.onSelect(idx);
      _scheduleTextureRebuild();
    }
    _ensureTicking();
  }

  void _onPointerUp(double localCanvasX, double pillW) {
    if (!_isDragging) return;
    _isDragging = false;
    final idx = _indexAtCanvasX(localCanvasX, pillW);
    _hoverIdx = null;
    _targetPress = 0.0;
    _targetX = _centerXForIndex(idx, pillW);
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
    // Muted frosted container surface (swapped: dimmer/cooler than the bright active bubble)
    final containerTop =
        isDark ? const Color(0xD4101119) : const Color(0xCCE5E6EE);
    final containerBot =
        isDark ? const Color(0xCC0A0B11) : const Color(0xC2DBDCE6);
    final containerRim = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.07);
    final fabFill = isDark
        ? const Color(0x9E14151F)
        : const Color(0xB8FFFFFF);
    final fabOutline = isDark
        ? accent.withValues(alpha: 0.36)
        : Colors.black.withValues(alpha: 0.06);

    final shrinkScale = 1.0 - (0.065 * _press);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 12, 2),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Padded WebGL/GLSL Liquid Glass Tab Bar (allows offside lens & outer bar shrink)
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 292 + (_padX * 2)),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final canvasW = constraints.maxWidth;
                    final pillW = math.max(120.0, canvasW - (_padX * 2));

                    if ((_pillWidth - pillW).abs() > 0.5) {
                      _pillWidth = pillW;
                      if (_currentX == 0) {
                        _currentX = _centerXForIndex(widget.currentIndex, pillW);
                        _targetX = _currentX;
                      } else {
                        _targetX = _centerXForIndex(
                            _hoverIdx ?? widget.currentIndex, pillW);
                      }
                      WidgetsBinding.instance
                          .addPostFrameCallback((_) => _scheduleTextureRebuild());
                    }

                    final count = math.max(1, widget.items.length);
                    final slotW = (pillW - (_pillPad * 2)) / count;
                    // Wider horizontal pill bubble (elongated capsule at rest & while dragging)
                    final halfW = (slotW * 0.58) + (_press * 9.0) + _stretch;
                    // At press = 1.0: halfH = 35 -> 70px vs shrunken 54px pill (protrudes offside top & bottom)
                    final halfH = 23.0 + (_press * 12.0) - (_stretch * 0.15);

                    return SizedBox(
                      width: canvasW,
                      height: _canvasHeight,
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          // Shrinking muted frosted outer container behind the bright lens
                          Transform.scale(
                            scale: shrinkScale,
                            child: Container(
                              width: pillW,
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
                                  filter: ui.ImageFilter.blur(
                                      sigmaX: 24, sigmaY: 24),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: containerRim,
                                        width: 1,
                                      ),
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [containerTop, containerBot],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // Unclipped GLSL Fragment Shader canvas (lens can bulge offside!)
                          Listener(
                            behavior: HitTestBehavior.opaque,
                            onPointerDown: (e) =>
                                _onPointerDown(e.localPosition.dx, pillW),
                            onPointerMove: (e) =>
                                _onPointerMove(e.localPosition.dx, pillW),
                            onPointerUp: (e) =>
                                _onPointerUp(e.localPosition.dx, pillW),
                            onPointerCancel: (e) =>
                                _onPointerUp(e.localPosition.dx, pillW),
                            child: (_program != null &&
                                    _shader != null &&
                                    _texImage != null)
                                ? CustomPaint(
                                    size: Size(canvasW, _canvasHeight),
                                    painter: _LiquidGlassShaderPainter(
                                      shader: _shader!,
                                      texImage: _texImage!,
                                      lensCenter: Offset(
                                          _currentX, _canvasHeight * 0.5),
                                      lensHalf: Offset(halfW, halfH),
                                      press: _press,
                                      isDark: isDark,
                                    ),
                                  )
                                : Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: _padX, vertical: _padY),
                                    child: _buildFallbackPill(pillW),
                                  ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),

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
                  scale: _fabPressed ? 0.90 : 1.0,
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

  Widget _buildFallbackPill(double pillW) {
    final isDark = widget.isDark;
    final accent = widget.accentColor;
    final inactiveColor = isDark
        ? Colors.white.withValues(alpha: 0.65)
        : const Color(0xFF5A566B);
    return Container(
      width: pillW,
      height: _pillHeight,
      padding: const EdgeInsets.all(_pillPad),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: isDark ? const Color(0x9E14151F) : const Color(0xB8FFFFFF),
      ),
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
