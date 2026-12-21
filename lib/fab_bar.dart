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
/// - Symmetrical elongated outer pill bar (zero outline border)
/// - Wide horizontal active bubble that fits cleanly inside at rest and
///   protrudes offside when pressed/dragged
/// - Outer bar shrinks (`1.0 - 0.065 * u_press`) when lens is active
/// - Detached 1:1 Circular Tinted Liquid Glass FAB also driven by the GLSL shader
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
  static const double _pillHeight = 68;
  static const double _pillPad = 10;
  static const double _padX = 16;
  static const double _padY = 12;
  static const double _canvasHeight = _pillHeight + (_padY * 2);

  static const double _fabSize = 68;
  static const double _fabPad = 10;
  static const double _fabCanvasSize = _fabSize + (_fabPad * 2);

  ui.FragmentProgram? _program;
  ui.FragmentShader? _tabShader;
  ui.FragmentShader? _fabShader;
  ui.FragmentProgram? _refractProgram;
  ui.FragmentShader? _pillRefractShader;
  ui.FragmentShader? _fabRefractShader;

  ui.Image? _tabTexImage;
  double _texPillWidth = 0;
  double _texDpr = 0;
  int _texActiveIdx = -1;
  bool? _texIsDark;
  Color? _texAccent;
  bool _buildingTabTex = false;

  ui.Image? _fabTexImage;
  double _fabTexDpr = 0;
  bool? _fabTexIsDark;
  Color? _fabTexAccent;
  bool _buildingFabTex = false;

  late final Ticker _ticker;
  double _currentX = 0;
  double _targetX = 0;
  double _press = 0;
  double _targetPress = 0;
  double _stretch = 0;
  double _pillWidth = 0;
  bool _isDragging = false;
  int? _hoverIdx;

  double _fabPress = 0;
  double _targetFabPress = 0;
  bool _fabDown = false;

  double _energy = 0;
  double _vel = 0;
  double _fabEnergy = 0;
  double _elapsedSec = 0;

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
      ui.FragmentProgram? refractProg;
      try {
        refractProg = await ui.FragmentProgram.fromAsset(
            'shaders/backdrop_refract.frag');
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _program = prog;
        _tabShader = prog.fragmentShader();
        _fabShader = prog.fragmentShader();
        if (refractProg != null) {
          _refractProgram = refractProg;
          _pillRefractShader = refractProg.fragmentShader();
          _fabRefractShader = refractProg.fragmentShader();
        }
      });
    } catch (_) {}
  }

  final GlobalKey _pillBgKey = GlobalKey();
  final GlobalKey _fabBgKey = GlobalKey();

  ui.ImageFilter _buildRefractFilter(
    ui.FragmentShader? shader,
    GlobalKey key,
    double w,
    double h,
    double strength,
  ) {
    if (shader == null || _refractProgram == null) {
      return ui.ImageFilter.blur(sigmaX: 0, sigmaY: 0);
    }
    final dpr = MediaQuery.devicePixelRatioOf(context);
    Offset origin = Offset.zero;
    final ro = key.currentContext?.findRenderObject();
    if (ro is RenderBox && ro.hasSize) {
      origin = ro.localToGlobal(Offset.zero) * dpr;
    }
    // u_size (0,1) is auto-populated by Flutter ImageFilter.shader
    shader
      ..setFloat(2, origin.dx)
      ..setFloat(3, origin.dy)
      ..setFloat(4, w * dpr)
      ..setFloat(5, h * dpr)
      ..setFloat(6, strength * dpr);
    return ui.ImageFilter.shader(shader);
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
      _scheduleTabTextureRebuild();
      _scheduleFabTextureRebuild();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _tabShader?.dispose();
    _fabShader?.dispose();
    _tabTexImage?.dispose();
    _fabTexImage?.dispose();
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

  void _onTick(Duration elapsed) {
    _elapsedSec = elapsed.inMilliseconds / 1000.0;
    final diff = _targetX - _currentX;
    final step = diff * 0.24;
    _currentX += step;
    _press += (_targetPress - _press) * 0.24;
    _stretch = math.min(14.0, diff.abs() * 0.3);
    _fabPress += (_targetFabPress - _fabPress) * 0.24;

    final velTarget = (step / 6.0).clamp(-1.0, 1.0);
    _vel += (velTarget - _vel) * 0.2;
    final targetEnergy = math.min(1.3, _press * 0.7 + step.abs() * 0.09);
    _energy += (targetEnergy - _energy) * (targetEnergy > _energy ? 0.3 : 0.08);
    final targetFabEnergy = math.min(1.3, _fabPress * 0.8);
    _fabEnergy += (targetFabEnergy - _fabEnergy) * 0.15;

    final tabSettled = diff.abs() < 0.08 &&
        (_targetPress - _press).abs() < 0.004 &&
        _stretch < 0.08 &&
        _energy < 0.005 &&
        !_isDragging;
    final fabSettled = (_targetFabPress - _fabPress).abs() < 0.004 &&
        _fabEnergy < 0.005 &&
        !_fabDown;

    if (tabSettled && fabSettled) {
      _currentX = _targetX;
      _press = _targetPress;
      _stretch = 0;
      _energy = 0;
      _vel = 0;
      _fabPress = _targetFabPress;
      _fabEnergy = 0;
      _ticker.stop();
    }

    if (mounted) setState(() {});
  }

  void _scheduleTabTextureRebuild() {
    if (_pillWidth <= 0) return;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final activeIdx = _hoverIdx ?? widget.currentIndex;
    if (_tabTexImage != null &&
        (_texPillWidth - _pillWidth).abs() < 0.5 &&
        (_texDpr - dpr).abs() < 0.05 &&
        _texActiveIdx == activeIdx &&
        _texIsDark == widget.isDark &&
        _texAccent == widget.accentColor) {
      return;
    }
    if (_buildingTabTex) return;
    _buildingTabTex = true;

    _rasterizeTabTexture(_pillWidth, dpr, activeIdx).then((img) {
      _buildingTabTex = false;
      if (!mounted) {
        img.dispose();
        return;
      }
      final old = _tabTexImage;
      setState(() {
        _tabTexImage = img;
        _texPillWidth = _pillWidth;
        _texDpr = dpr;
        _texActiveIdx = activeIdx;
        _texIsDark = widget.isDark;
        _texAccent = widget.accentColor;
      });
      old?.dispose();
    }).catchError((_) {
      _buildingTabTex = false;
    });
  }

  void _scheduleFabTextureRebuild() {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    if (_fabTexImage != null &&
        (_fabTexDpr - dpr).abs() < 0.05 &&
        _fabTexIsDark == widget.isDark &&
        _fabTexAccent == widget.accentColor) {
      return;
    }
    if (_buildingFabTex) return;
    _buildingFabTex = true;

    _rasterizeFabTexture(dpr).then((img) {
      _buildingFabTex = false;
      if (!mounted) {
        img.dispose();
        return;
      }
      final old = _fabTexImage;
      setState(() {
        _fabTexImage = img;
        _fabTexDpr = dpr;
        _fabTexIsDark = widget.isDark;
        _fabTexAccent = widget.accentColor;
      });
      old?.dispose();
    }).catchError((_) {
      _buildingFabTex = false;
    });
  }

  Future<ui.Image> _rasterizeTabTexture(
      double pillW, double dpr, int activeIdx) async {
    final canvasW = pillW + (_padX * 2);
    final physW = math.max(1, (canvasW * dpr).round());
    final physH = math.max(1, (_canvasHeight * dpr).round());

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(dpr, dpr);

    final isDark = widget.isDark;
    final accent = widget.accentColor;
    final count = widget.items.length;
    final innerW = pillW - (_pillPad * 2);
    final slotW = innerW / count;
    final inactiveColor = isDark
        ? Colors.white.withValues(alpha: 0.74)
        : const Color(0xFF555555);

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
            fontSize: 25,
            fontFamily: iconData.fontFamily,
            package: iconData.fontPackage,
            color: color,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      iconPainter.paint(canvas, Offset(cx - iconPainter.width / 2, _padY + 11));

      final labelPainter = TextPainter(
        text: TextSpan(
          text: item.label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: color,
            letterSpacing: -0.2,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: slotW - 4);
      labelPainter.paint(
          canvas, Offset(cx - labelPainter.width / 2, _padY + 41));
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(physW, physH);
    picture.dispose();
    return image;
  }

  Future<ui.Image> _rasterizeFabTexture(double dpr) async {
    final phys = math.max(1, (_fabCanvasSize * dpr).round());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(dpr, dpr);

    final iconData = widget.isDark
        ? Icons.light_mode_rounded
        : Icons.dark_mode_rounded;
    final iconColor =
        widget.isDark ? Colors.white : const Color(0xFF111111);

    final iconPainter = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(iconData.codePoint),
        style: TextStyle(
          fontSize: 27,
          fontFamily: iconData.fontFamily,
          package: iconData.fontPackage,
          color: iconColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    const center = _fabCanvasSize * 0.5;
    iconPainter.paint(
      canvas,
      Offset(center - iconPainter.width / 2, center - iconPainter.height / 2),
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(phys, phys);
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
    _targetX = _applyRubberBand(localCanvasX, pillW).clamp(
      _centerXForIndex(0, pillW) - 4.0,
      _centerXForIndex(widget.items.length - 1, pillW) + 4.0,
    );
    final idx = _indexAtCanvasX(localCanvasX, pillW);
    if (idx != _hoverIdx) {
      _hoverIdx = idx;
      _scheduleTabTextureRebuild();
    }
    _ensureTicking();
  }

  void _onPointerMove(double localCanvasX, double pillW) {
    if (!_isDragging) return;
    _targetX = _applyRubberBand(localCanvasX, pillW).clamp(
      _centerXForIndex(0, pillW) - 4.0,
      _centerXForIndex(widget.items.length - 1, pillW) + 4.0,
    );
    final idx = _indexAtCanvasX(localCanvasX, pillW);
    if (idx != _hoverIdx) {
      AppHaptics.selection();
      _hoverIdx = idx;
      widget.onSelect(idx);
      _scheduleTabTextureRebuild();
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
    _scheduleTabTextureRebuild();
    _ensureTicking();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final accent = widget.accentColor;
    // Tanpa shadow / fade — kaca bening.
    const shadowColor = Colors.transparent;

    // Muted frosted container (borderless, dimmer than bright active bubble)
    final containerTop =
        isDark ? const Color(0xD4161616) : const Color(0xCCEDEDED);
    final containerBot =
        isDark ? const Color(0xCC0A0A0A) : const Color(0xC2E0E0E0);

    final shrinkScale = 1.0 - (0.065 * _press);

    WidgetsBinding.instance
        .addPostFrameCallback((_) => _scheduleFabTextureRebuild());

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 6, 2),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Main WebGL/GLSL Liquid Glass Tab Bar (extended horizontal pill, zero border)
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380 + (_padX * 2)),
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
                      WidgetsBinding.instance.addPostFrameCallback(
                          (_) => _scheduleTabTextureRebuild());
                    }

                    final count = math.max(1, widget.items.length);
                    final slotW = (pillW - (_pillPad * 2)) / count;
                    // Symmetrical wide horizontal bubble: fits 6px inside outer bar at rest,
                    // expands wider + offside vertically when pressed/dragged
                    // Lensa pas di dalam bar saat diam (inset 5px), saat
                    // ditekan/digeser membesar & menonjol keluar bar.
                    final halfW =
                        (slotW * 0.5) + 6.0 + (_press * 12.0) + _stretch;
                    final halfH = (_pillHeight * 0.5 - 5.0) +
                        (_press * 13.0) -
                        (_stretch * 0.15);

                    return SizedBox(
                      width: canvasW,
                      height: _canvasHeight,
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          // Borderless shrinking frosted container behind the bright lens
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
                                key: _pillBgKey,
                                borderRadius: BorderRadius.circular(999),
                                child: BackdropFilter(
                                  filter: _buildRefractFilter(
                                    _pillRefractShader,
                                    _pillBgKey,
                                    pillW,
                                    _pillHeight,
                                    18.0 + _press * 12.0,
                                  ),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(999),
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          containerTop.withValues(alpha: 0.06),
                                          containerBot.withValues(alpha: 0.03),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // Unclipped GLSL Fragment Shader canvas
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
                                    _tabShader != null &&
                                    _tabTexImage != null)
                                ? CustomPaint(
                                    size: Size(canvasW, _canvasHeight),
                                    painter: _LiquidGlassShaderPainter(
                                      shader: _tabShader!,
                                      texImage: _tabTexImage!,
                                      lensCenter: Offset(
                                          _currentX, _canvasHeight * 0.5),
                                      lensHalf: Offset(halfW, halfH),
                                      press: math.max(0.18, _press),
                                      isDark: isDark,
                                      hideOuter: false,
                                      barHalf: Offset(
                                          pillW * 0.5, _pillHeight * 0.5),
                                      time: _elapsedSec,
                                      energy: _energy,
                                      vel: _vel,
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

            // Detached 1:1 Circular Tinted Liquid Glass Theme Toggle FAB (GLSL Shader, borderless)
            Semantics(
              button: true,
              label: widget.fabLabel,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) {
                  _fabDown = true;
                  _targetFabPress = 1.0;
                  _ensureTicking();
                },
                onPointerUp: (_) {
                  _fabDown = false;
                  _targetFabPress = 0.0;
                  _ensureTicking();
                  AppHaptics.medium();
                  widget.onFabTap();
                },
                onPointerCancel: (_) {
                  _fabDown = false;
                  _targetFabPress = 0.0;
                  _ensureTicking();
                },
                child: SizedBox(
                  width: _fabCanvasSize,
                  height: _fabCanvasSize,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Soft drop shadow + frosted blur orb behind shader (no outline border)
                      Container(
                        width: _fabSize + (_fabPress * 6.0),
                        height: _fabSize + (_fabPress * 6.0),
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
                          key: _fabBgKey,
                          child: BackdropFilter(
                            filter: _buildRefractFilter(
                              _fabRefractShader,
                              _fabBgKey,
                              _fabSize,
                              _fabSize,
                              16.0 + _fabPress * 10.0,
                            ),
                            child: Container(
                              color: Colors.white
                                  .withValues(alpha: isDark ? 0.03 : 0.08),
                            ),
                          ),
                        ),
                      ),
                      if (_program != null &&
                          _fabShader != null &&
                          _fabTexImage != null)
                        CustomPaint(
                          size: const Size(_fabCanvasSize, _fabCanvasSize),
                          painter: _LiquidGlassShaderPainter(
                            shader: _fabShader!,
                            texImage: _fabTexImage!,
                            lensCenter: const Offset(
                                _fabCanvasSize * 0.5, _fabCanvasSize * 0.5),
                            lensHalf: Offset(
                              (_fabSize * 0.5) - 4.0 + (_fabPress * 9.0),
                              (_fabSize * 0.5) - 4.0 + (_fabPress * 9.0),
                            ),
                            press: math.max(0.18, _fabPress),
                            isDark: isDark,
                            hideOuter: true,
                            barHalf:
                                const Offset(_fabSize * 0.5, _fabSize * 0.5),
                            time: _elapsedSec,
                            energy: _fabEnergy,
                            vel: 0.0,
                          ),
                        )
                      else
                        Container(
                          width: _fabSize,
                          height: _fabSize,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isDark
                                ? accent.withValues(alpha: 0.24)
                                : const Color(0xE8F2F2F2),
                          ),
                          child: widget.fabChild,
                        ),
                    ],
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
        ? Colors.white.withValues(alpha: 0.74)
        : const Color(0xFF555555);
    return Container(
      width: pillW,
      height: _pillHeight,
      padding: const EdgeInsets.all(_pillPad),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: isDark ? const Color(0xCC161616) : const Color(0xCCEDEDED),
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
                  size: 25,
                  color: selected ? accent : inactiveColor,
                ),
                const SizedBox(height: 2),
                Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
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
  final bool hideOuter;
  final Offset barHalf;
  final double time;
  final double energy;
  final double vel;

  _LiquidGlassShaderPainter({
    required this.shader,
    required this.texImage,
    required this.lensCenter,
    required this.lensHalf,
    required this.press,
    required this.isDark,
    required this.hideOuter,
    required this.barHalf,
    required this.time,
    required this.energy,
    required this.vel,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 0,1: u_res | 2,3: u_lensCenter | 4,5: u_lensHalf | 6: u_press | 7: u_dark | 8: u_hideOuter
    // 9,10: u_barHalf | 11: u_time | 12: u_energy | 13: u_vel | 14: u_dpr
    shader.setFloat(0, size.width);
    shader.setFloat(1, size.height);
    shader.setFloat(2, lensCenter.dx);
    shader.setFloat(3, lensCenter.dy);
    shader.setFloat(4, lensHalf.dx);
    shader.setFloat(5, lensHalf.dy);
    shader.setFloat(6, press);
    shader.setFloat(7, isDark ? 1.0 : 0.0);
    shader.setFloat(8, hideOuter ? 1.0 : 0.0);
    shader.setFloat(9, barHalf.dx);
    shader.setFloat(10, barHalf.dy);
    shader.setFloat(11, time);
    shader.setFloat(12, energy);
    shader.setFloat(13, vel);
    shader.setFloat(14, 1.0);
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
        oldDelegate.hideOuter != hideOuter ||
        oldDelegate.barHalf != barHalf ||
        oldDelegate.time != time ||
        oldDelegate.energy != energy ||
        oldDelegate.vel != vel ||
        oldDelegate.texImage != texImage;
  }
}
