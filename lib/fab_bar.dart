import 'dart:ui';

import 'package:flutter/material.dart';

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

/// Faithful Flutter recreation of iOS 26 Liquid Glass FabBar
/// (inspired by ryanashcraft/FabBar):
/// - Zero full-width background bar (floats directly over content)
/// - Translucent Liquid Glass pill with specular rim & blur
/// - Fluid sliding glass selection pill with tap + horizontal drag scrubbing
/// - Detached 1:1 circular tinted Liquid Glass floating action button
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

class _LiquidGlassFabBarState extends State<LiquidGlassFabBar> {
  static const double _pillHeight = 60;
  static const double _pillPad = 5;
  static const double _fabSize = 58;
  bool _fabPressed = false;
  int? _dragIndex;

  int get _activeIdx => _dragIndex ?? widget.currentIndex;

  void _handleDragUpdate(DragUpdateDetails details, double totalWidth) {
    final innerW = totalWidth - (_pillPad * 2);
    if (innerW <= 0) return;
    final x = (details.localPosition.dx - _pillPad).clamp(0.0, innerW - 0.1);
    final idx = (x / (innerW / widget.items.length))
        .floor()
        .clamp(0, widget.items.length - 1);
    if (idx != _activeIdx) {
      AppHaptics.selection();
      setState(() => _dragIndex = idx);
      widget.onSelect(idx);
    }
  }

  void _handleDragEnd(_) {
    if (_dragIndex != null) {
      setState(() => _dragIndex = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final accent = widget.accentColor;

    final glassFill = isDark
        ? const Color(0x9E14151F)
        : const Color(0xB8FFFFFF);
    final glassRim = isDark
        ? Colors.white.withValues(alpha: 0.16)
        : Colors.white.withValues(alpha: 0.85);
    final outerOutline = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);
    final activePillColor = isDark
        ? Colors.white.withValues(alpha: 0.13)
        : accent.withValues(alpha: 0.13);
    final inactiveColor = isDark
        ? Colors.white.withValues(alpha: 0.62)
        : const Color(0xFF5A566B);
    final shadowColor = isDark
        ? Colors.black.withValues(alpha: 0.42)
        : Colors.black.withValues(alpha: 0.10);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Main Liquid Glass Tab Pill
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 296),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final totalW = constraints.maxWidth;
                    final count = widget.items.length;
                    final slotW = (totalW - (_pillPad * 2)) / count;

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
                          filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragUpdate: (d) =>
                                _handleDragUpdate(d, totalW),
                            onHorizontalDragEnd: _handleDragEnd,
                            onHorizontalDragCancel: () =>
                                setState(() => _dragIndex = null),
                            child: Container(
                              padding: const EdgeInsets.all(_pillPad),
                              decoration: BoxDecoration(
                                color: glassFill,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: outerOutline,
                                  width: 1,
                                ),
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    glassRim.withValues(
                                        alpha: isDark ? 0.14 : 0.72),
                                    glassFill,
                                  ],
                                ),
                              ),
                              child: Stack(
                                children: [
                                  // Sliding Liquid Glass Selection Capsule
                                  AnimatedPositioned(
                                    duration:
                                        const Duration(milliseconds: 280),
                                    curve: Curves.easeOutCubic,
                                    left: _activeIdx * slotW,
                                    top: 0,
                                    bottom: 0,
                                    width: slotW,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: activePillColor,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        border: Border.all(
                                          color: isDark
                                              ? Colors.white
                                                  .withValues(alpha: 0.14)
                                              : accent.withValues(alpha: 0.20),
                                          width: 0.8,
                                        ),
                                      ),
                                    ),
                                  ),
                                  // Tab Items
                                  Row(
                                    children: List.generate(count, (i) {
                                      final item = widget.items[i];
                                      final selected = _activeIdx == i;
                                      return Expanded(
                                        child: Semantics(
                                          button: true,
                                          selected: selected,
                                          label: item.label,
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onTap: () {
                                              AppHaptics.selection();
                                              widget.onSelect(i);
                                            },
                                            child: SizedBox(
                                              height: double.infinity,
                                              child: Column(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: [
                                                  AnimatedScale(
                                                    scale:
                                                        selected ? 1.08 : 1.0,
                                                    duration: const Duration(
                                                        milliseconds: 200),
                                                    curve: Curves.easeOutCubic,
                                                    child: Icon(
                                                      selected
                                                          ? item.selectedIcon
                                                          : item.icon,
                                                      size: 21,
                                                      color: selected
                                                          ? accent
                                                          : inactiveColor,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    item.label,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 9.5,
                                                      fontWeight: selected
                                                          ? FontWeight.w700
                                                          : FontWeight.w500,
                                                      color: selected
                                                          ? accent
                                                          : inactiveColor,
                                                      letterSpacing: -0.1,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    }),
                                  ),
                                ],
                              ),
                            ),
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
                        filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
                        child: Container(
                          width: _fabSize,
                          height: _fabSize,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isDark
                                ? accent.withValues(alpha: 0.22)
                                : glassFill,
                            border: Border.all(
                              color: isDark
                                  ? accent.withValues(alpha: 0.35)
                                  : outerOutline,
                              width: 1,
                            ),
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                accent.withValues(
                                    alpha: isDark ? 0.28 : 0.14),
                                glassFill,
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
}
