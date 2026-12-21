import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Safe haptic feedback helpers that never throw on unsupported platforms.
abstract final class AppHaptics {
  static void selection() {
    _safeRun(HapticFeedback.selectionClick);
  }

  static void light() {
    _safeRun(HapticFeedback.lightImpact);
  }

  static void medium() {
    _safeRun(HapticFeedback.mediumImpact);
  }

  static void _safeRun(Future<void> Function() action) {
    try {
      unawaited(action().catchError((_) {}));
    } catch (_) {
      // Ignore on platforms/test harnesses without haptic channels.
    }
  }
}

/// 12-spoke transparent iOS-style activity indicator with zero background box.
class IosActivitySpinner extends StatefulWidget {
  const IosActivitySpinner({
    super.key,
    this.size = 22.0,
    this.color,
    this.duration = const Duration(milliseconds: 900),
  });

  final double size;
  final Color? color;
  final Duration duration;

  @override
  State<IosActivitySpinner> createState() => _IosActivitySpinnerState();
}

class _IosActivitySpinnerState extends State<IosActivitySpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    )..repeat();
  }

  @override
  void didUpdateWidget(covariant IosActivitySpinner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller
        ..duration = widget.duration
        ..repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final resolvedColor = widget.color ??
        (brightness == Brightness.dark
            ? const Color(0xFFE5E7EB)
            : const Color(0xFF4B5563));

    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final activeTick = (_controller.value * 12).floor() % 12;
            return CustomPaint(
              painter: _IosSpinnerPainter(
                activeTick: activeTick,
                color: resolvedColor,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _IosSpinnerPainter extends CustomPainter {
  const _IosSpinnerPainter({
    required this.activeTick,
    required this.color,
  });

  static const int _tickCount = 12;
  static const List<double> _alphaSteps = <double>[
    1.00,
    0.88,
    0.76,
    0.64,
    0.52,
    0.42,
    0.34,
    0.27,
    0.22,
    0.18,
    0.15,
    0.12,
  ];

  final int activeTick;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;
    final innerRadius = radius * 0.48;
    final outerRadius = radius * 0.92;
    final strokeWidth = math.max(1.4, radius * 0.17);

    final paint = Paint()
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    for (var i = 0; i < _tickCount; i++) {
      final angle = (i * 2 * math.pi) / _tickCount - (math.pi / 2);
      final distanceFromHead = (activeTick - i + _tickCount) % _tickCount;
      final opacity = _alphaSteps[distanceFromHead];
      paint.color = color.withValues(alpha: opacity * color.a);

      final cosA = math.cos(angle);
      final sinA = math.sin(angle);
      final start = Offset(
        center.dx + cosA * innerRadius,
        center.dy + sinA * innerRadius,
      );
      final end = Offset(
        center.dx + cosA * outerRadius,
        center.dy + sinA * outerRadius,
      );
      canvas.drawLine(start, end, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _IosSpinnerPainter oldDelegate) {
    return oldDelegate.activeTick != activeTick || oldDelegate.color != color;
  }
}

/// Subtle tactile press wrapper (0.97 scale on tap-down + haptic feedback).
class TactilePress extends StatefulWidget {
  const TactilePress({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.97,
    this.duration = const Duration(milliseconds: 105),
    this.enableHaptics = true,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final Duration duration;
  final bool enableHaptics;
  final HitTestBehavior behavior;

  @override
  State<TactilePress> createState() => _TactilePressState();
}

class _TactilePressState extends State<TactilePress> {
  bool _pressed = false;

  bool get _isInteractive => widget.onTap != null || widget.onLongPress != null;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: widget.behavior,
      onTapDown: _isInteractive ? (_) => _setPressed(true) : null,
      onTapUp: _isInteractive ? (_) => _setPressed(false) : null,
      onTapCancel: _isInteractive ? () => _setPressed(false) : null,
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.enableHaptics) {
                AppHaptics.selection();
              }
              widget.onTap?.call();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              _setPressed(false);
              if (widget.enableHaptics) {
                AppHaptics.medium();
              }
              widget.onLongPress?.call();
            },
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: widget.duration,
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// Platform-adaptive confirmation dialog:
/// CupertinoAlertDialog on iOS/macOS, clean rounded 1px-hairline AlertDialog on Android.
abstract final class NativeConfirmDialog {
  static Future<bool?> show(
    BuildContext context, {
    required String title,
    String? message,
    String confirmLabel = 'Lanjutkan',
    String cancelLabel = 'Batal',
    bool isDestructive = false,
  }) {
    final isApple = defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;

    if (isApple) {
      return showCupertinoDialog<bool>(
        context: context,
        builder: (dialogContext) {
          return CupertinoAlertDialog(
            title: Text(title),
            content: message == null || message.trim().isEmpty
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(message),
                  ),
            actions: <Widget>[
              CupertinoDialogAction(
                onPressed: () {
                  AppHaptics.selection();
                  Navigator.of(dialogContext).pop(false);
                },
                child: Text(cancelLabel),
              ),
              CupertinoDialogAction(
                isDestructiveAction: isDestructive,
                isDefaultAction: !isDestructive,
                onPressed: () {
                  if (isDestructive) {
                    AppHaptics.medium();
                  } else {
                    AppHaptics.light();
                  }
                  Navigator.of(dialogContext).pop(true);
                },
                child: Text(confirmLabel),
              ),
            ],
          );
        },
      );
    }

    return showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final isDark = theme.brightness == Brightness.dark;
        final surfaceColor =
            isDark ? const Color(0xFF1F1F1F) : const Color(0xFFFFFFFF);
        final hairlineColor = isDark
            ? Colors.white.withValues(alpha: 0.10)
            : const Color(0xFFE5E7EB);
        final titleColor =
            isDark ? const Color(0xFFF9FAFB) : const Color(0xFF111827);
        final bodyColor =
            isDark ? const Color(0xFF9CA3AF) : const Color(0xFF4B5563);
        final confirmColor = isDestructive
            ? const Color(0xFFDC2626)
            : theme.colorScheme.primary;

        return AlertDialog(
          backgroundColor: surfaceColor,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: hairlineColor, width: 1),
          ),
          titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 8),
          contentPadding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          title: Text(
            title,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
              color: titleColor,
            ),
          ),
          content: message == null || message.trim().isEmpty
              ? null
              : Text(
                  message,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.48,
                    color: bodyColor,
                  ),
                ),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                AppHaptics.selection();
                Navigator.of(dialogContext).pop(false);
              },
              style: TextButton.styleFrom(
                foregroundColor: bodyColor,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                cancelLabel,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            FilledButton(
              onPressed: () {
                if (isDestructive) {
                  AppHaptics.medium();
                } else {
                  AppHaptics.light();
                }
                Navigator.of(dialogContext).pop(true);
              },
              style: FilledButton.styleFrom(
                backgroundColor: confirmColor,
                foregroundColor: isDestructive
                    ? Colors.white
                    : theme.colorScheme.onPrimary,
                elevation: 0,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                confirmLabel,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        );
      },
    );
  }
}

OverlayEntry? _activeToastEntry;
Timer? _activeToastTimer;

/// Displays a floating pill toast overlay positioned above the bottom bar.
void showFloatingToast(
  BuildContext context,
  String message, {
  bool isError = false,
  Duration duration = const Duration(milliseconds: 2400),
  double bottomOffset = 88.0,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;

  _activeToastTimer?.cancel();
  _activeToastTimer = null;
  _activeToastEntry?.remove();
  _activeToastEntry = null;

  if (isError) {
    AppHaptics.medium();
  } else {
    AppHaptics.light();
  }

  final key = GlobalKey<_FloatingToastPillState>();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (overlayContext) {
      final safeBottom = MediaQuery.viewPaddingOf(overlayContext).bottom;
      return Positioned(
        left: 20,
        right: 20,
        bottom: safeBottom + bottomOffset,
        child: IgnorePointer(
          child: Center(
            child: _FloatingToastPill(
              key: key,
              message: message,
              isError: isError,
            ),
          ),
        ),
      );
    },
  );

  _activeToastEntry = entry;
  overlay.insert(entry);

  _activeToastTimer = Timer(duration, () async {
    final state = key.currentState;
    if (state != null && state.mounted) {
      await state.dismiss();
    }
    if (_activeToastEntry == entry) {
      entry.remove();
      _activeToastEntry = null;
    }
  });
}

class _FloatingToastPill extends StatefulWidget {
  const _FloatingToastPill({
    super.key,
    required this.message,
    required this.isError,
  });

  final String message;
  final bool isError;

  @override
  State<_FloatingToastPill> createState() => _FloatingToastPillState();
}

class _FloatingToastPillState extends State<_FloatingToastPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 210),
      reverseDuration: const Duration(milliseconds: 160),
    );
    final curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _opacity = curved;
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.24),
      end: Offset.zero,
    ).animate(curved);
    _controller.forward();
  }

  Future<void> dismiss() async {
    if (!mounted) return;
    await _controller.reverse();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bgColor =
        widget.isError ? const Color(0xFF991B1B) : const Color(0xFF111827);
    final borderColor = widget.isError
        ? const Color(0xFFFCA5A5).withValues(alpha: 0.28)
        : Colors.white.withValues(alpha: 0.12);
    final dotColor =
        widget.isError ? const Color(0xFFFCA5A5) : const Color(0xFF34D399);

    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(
        position: _slide,
        child: Material(
          color: Colors.transparent,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 360),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: borderColor, width: 1),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.18),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 9),
                Flexible(
                  child: Text(
                    widget.message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      height: 1.3,
                      color: Colors.white,
                      letterSpacing: -0.1,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Zero-markdown-slop editorial answer renderer:
/// - Semibold section headings ending with ':'
/// - Accent-dot bullet lists with bold titles, subtle category tags, and softer descriptions
/// - Clean paragraphs with inline bold stripped of raw markdown tokens
class RichAnswerText extends StatelessWidget {
  const RichAnswerText({
    super.key,
    required this.text,
    this.textColor,
    this.secondaryColor,
    this.accentColor,
    this.fontSize = 14.5,
  });

  final String text;
  final Color? textColor;
  final Color? secondaryColor;
  final Color? accentColor;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primaryText = textColor ??
        (isDark ? const Color(0xFFF3F4F6) : const Color(0xFF111827));
    final mutedText = secondaryColor ??
        (isDark ? const Color(0xFF9CA3AF) : const Color(0xFF4B5563));
    final accent = accentColor ?? primaryText;
    final tagBg = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFF3F4F6);
    final tagBorder = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : const Color(0xFFE5E7EB);

    final blocks = _parseBlocks(text);
    if (blocks.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (var i = 0; i < blocks.length; i++) ...<Widget>[
          _buildBlock(
            blocks[i],
            isFirst: i == 0,
            primaryText: primaryText,
            mutedText: mutedText,
            accent: accent,
            tagBg: tagBg,
            tagBorder: tagBorder,
          ),
          if (i < blocks.length - 1)
            SizedBox(
              height: blocks[i].type == _BlockType.bullet &&
                      blocks[i + 1].type == _BlockType.bullet
                  ? 8
                  : 10,
            ),
        ],
      ],
    );
  }

  Widget _buildBlock(
    _EditorialBlock block, {
    required bool isFirst,
    required Color primaryText,
    required Color mutedText,
    required Color accent,
    required Color tagBg,
    required Color tagBorder,
  }) {
    switch (block.type) {
      case _BlockType.heading:
        return Padding(
          padding: EdgeInsets.only(top: isFirst ? 0 : 6),
          child: Text(
            block.title,
            style: TextStyle(
              fontSize: fontSize + 0.5,
              fontWeight: FontWeight.w600,
              height: 1.35,
              letterSpacing: -0.2,
              color: primaryText,
            ),
          ),
        );

      case _BlockType.bullet:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: EdgeInsets.only(top: fontSize * 0.44, right: 10),
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Text(
                        block.title,
                        style: TextStyle(
                          fontSize: fontSize,
                          fontWeight: FontWeight.w600,
                          height: 1.4,
                          letterSpacing: -0.1,
                          color: primaryText,
                        ),
                      ),
                      if (block.tag != null && block.tag!.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: tagBg,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: tagBorder, width: 1),
                          ),
                          child: Text(
                            block.tag!,
                            style: TextStyle(
                              fontSize: math.max(11, fontSize - 3),
                              fontWeight: FontWeight.w500,
                              height: 1.2,
                              color: mutedText,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (block.description != null &&
                      block.description!.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      block.description!,
                      style: TextStyle(
                        fontSize: fontSize - 0.5,
                        fontWeight: FontWeight.w400,
                        height: 1.48,
                        color: mutedText,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );

      case _BlockType.paragraph:
        return Text.rich(
          TextSpan(
            children: _parseInlineSpans(
              block.title,
              baseStyle: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w400,
                height: 1.52,
                color: primaryText,
              ),
            ),
          ),
        );
    }
  }

  List<_EditorialBlock> _parseBlocks(String raw) {
    final lines = raw.replaceAll('\r\n', '\n').split('\n');
    final result = <_EditorialBlock>[];

    for (final rawLine in lines) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) continue;

      // Strip leading markdown heading markers (#, ##, ###)
      final noHash = trimmed.replaceFirst(RegExp(r'^#{1,6}\s+'), '');

      // Check bullet line: -, *, •, or numbered "1." / "1)"
      final bulletMatch =
          RegExp(r'^(?:[-*•]|(?:\d+[.)]))\s+(.*)$').firstMatch(noHash);
      if (bulletMatch != null) {
        final content = bulletMatch.group(1)!.trim();
        if (content.isNotEmpty) {
          result.add(_parseBullet(content));
        }
        continue;
      }

      final cleanHeading = _stripMarkdownTokens(noHash);
      final isHeading = cleanHeading.endsWith(':') && cleanHeading.length <= 72;
      if (isHeading) {
        result.add(_EditorialBlock(
          type: _BlockType.heading,
          title: cleanHeading,
        ));
        continue;
      }

      result.add(_EditorialBlock(
        type: _BlockType.paragraph,
        title: noHash,
      ));
    }

    return result;
  }

  _EditorialBlock _parseBullet(String content) {
    final cleaned = _stripMarkdownTokens(content);

    // Split into title + description on " — ", " – ", " - ", or ": "
    String head = cleaned;
    String? description;

    final splitMatch =
        RegExp(r'^(.+?)(?:\s+[—–-]\s+|:\s+)(.+)$').firstMatch(cleaned);
    if (splitMatch != null) {
      head = splitMatch.group(1)!.trim();
      description = splitMatch.group(2)!.trim();
    }

    // Extract optional short category tag at end of title: "[Tag]" or "(Tag)"
    String title = head;
    String? tag;
    final tagMatch =
        RegExp(r'^(.*?)\s*(?:\[([^\]]{2,24})\]|\(([^)]{2,24})\))$')
            .firstMatch(head);
    if (tagMatch != null && tagMatch.group(1)!.trim().isNotEmpty) {
      title = tagMatch.group(1)!.trim();
      tag = (tagMatch.group(2) ?? tagMatch.group(3))?.trim();
    }

    return _EditorialBlock(
      type: _BlockType.bullet,
      title: title,
      tag: tag,
      description: description,
    );
  }

  String _stripMarkdownTokens(String input) {
    return input
        .replaceAll(RegExp(r'\*\*(.*?)\*\*'), r'$1')
        .replaceAll(RegExp(r'__(.*?)__'), r'$1')
        .replaceAll('`', '')
        .trim();
  }

  List<InlineSpan> _parseInlineSpans(
    String input, {
    required TextStyle baseStyle,
  }) {
    final spans = <InlineSpan>[];
    final pattern = RegExp(r'\*\*(.+?)\*\*|__(.+?)__|`(.+?)`');
    var cursor = 0;

    for (final match in pattern.allMatches(input)) {
      if (match.start > cursor) {
        spans.add(TextSpan(
          text: input.substring(cursor, match.start),
          style: baseStyle,
        ));
      }
      final boldText = match.group(1) ?? match.group(2);
      final codeText = match.group(3);
      if (boldText != null) {
        spans.add(TextSpan(
          text: boldText,
          style: baseStyle.copyWith(fontWeight: FontWeight.w600),
        ));
      } else if (codeText != null) {
        spans.add(TextSpan(
          text: codeText,
          style: baseStyle.copyWith(fontWeight: FontWeight.w500),
        ));
      }
      cursor = match.end;
    }

    if (cursor < input.length) {
      spans.add(TextSpan(
        text: input.substring(cursor),
        style: baseStyle,
      ));
    }

    return spans.isEmpty
        ? <InlineSpan>[TextSpan(text: input, style: baseStyle)]
        : spans;
  }
}

enum _BlockType { heading, bullet, paragraph }

class _EditorialBlock {
  const _EditorialBlock({
    required this.type,
    required this.title,
    this.tag,
    this.description,
  });

  final _BlockType type;
  final String title;
  final String? tag;
  final String? description;
}
