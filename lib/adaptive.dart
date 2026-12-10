import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// True on iOS / macOS (Cupertino look & feel), based on the active theme
/// platform so it also follows `debugDefaultTargetPlatformOverride`.
bool isCupertino(BuildContext context) {
  final p = Theme.of(context).platform;
  return p == TargetPlatform.iOS || p == TargetPlatform.macOS;
}

/// Dialog action that renders as [CupertinoDialogAction] on iOS and as a
/// [TextButton] on Android. [isDestructive] paints the label red.
Widget adaptiveAction({
  required BuildContext context,
  required VoidCallback? onPressed,
  required Widget child,
  bool isDestructive = false,
  bool isDefault = false,
}) {
  if (isCupertino(context)) {
    return CupertinoDialogAction(
      onPressed: onPressed,
      isDestructiveAction: isDestructive,
      isDefaultAction: isDefault,
      child: child,
    );
  }
  return TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      foregroundColor: isDestructive ? AppTheme.danger : AppTheme.accent,
      minimumSize: const Size(64, AppTheme.minTouch),
      textStyle: TextStyle(
        fontWeight: isDefault || isDestructive
            ? FontWeight.w700
            : FontWeight.w600,
      ),
    ),
    child: child,
  );
}

/// Single-button information dialog (adaptive). Keeps the mascot as header.
Future<void> showAdaptiveInfo(
  BuildContext context, {
  required String title,
  required String message,
  String buttonLabel = 'Mengerti',
  Widget? header,
}) {
  return showAdaptiveDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog.adaptive(
      title: SizedBox(
        width: double.infinity,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (header != null) ...[
              header,
              const SizedBox(height: AppSpacing.md),
            ],
            Text(title, textAlign: TextAlign.center),
          ],
        ),
      ),
      content: Text(message, textAlign: TextAlign.center),
      actions: [
        adaptiveAction(
          context: ctx,
          isDefault: true,
          onPressed: () {
            HapticFeedback.selectionClick();
            Navigator.of(ctx).pop();
          },
          child: Text(buttonLabel),
        ),
      ],
    ),
  );
}

/// Two-button confirm dialog (adaptive). Returns true when confirmed.
/// Destructive confirms are painted red and fire a heavy haptic.
Future<bool> showAdaptiveConfirm(
  BuildContext context, {
  required String title,
  String? message,
  required String confirmLabel,
  String cancelLabel = 'Batal',
  bool destructive = false,
}) async {
  final ok = await showAdaptiveDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog.adaptive(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        adaptiveAction(
          context: ctx,
          isDefault: !destructive,
          onPressed: () {
            HapticFeedback.selectionClick();
            Navigator.of(ctx).pop(false);
          },
          child: Text(cancelLabel),
        ),
        adaptiveAction(
          context: ctx,
          isDestructive: destructive,
          isDefault: !destructive,
          onPressed: () {
            if (destructive) {
              HapticFeedback.heavyImpact();
            } else {
              HapticFeedback.lightImpact();
            }
            Navigator.of(ctx).pop(true);
          },
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Bottom sheet with the AlergiQ defaults: safe area, drag handle, 28pt top
/// corners. Pass [isScrollControlled] when the content can be tall.
Future<T?> showAppSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool isScrollControlled = false,
}) {
  return showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    isScrollControlled: isScrollControlled,
    backgroundColor: AppTheme.surface,
    clipBehavior: Clip.antiAlias,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppRadius.sheet),
      ),
    ),
    builder: builder,
  );
}

/// Floating SnackBar. The root Scaffold (MainNav) lays floating snack bars
/// out above its bottom navigation bar, so they never cover the pill.
void showAppSnack(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.of(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
}

/// Small spinner for inline use (buttons, rows). Cupertino activity indicator
/// on iOS, Material circular indicator elsewhere.
class AdaptiveSpinner extends StatelessWidget {
  final double size;
  final Color? color;
  const AdaptiveSpinner({super.key, this.size = 18, this.color});

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppTheme.accent;
    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: isCupertino(context)
            ? CupertinoActivityIndicator(radius: size / 2, color: c)
            : SizedBox(
                width: size,
                height: size,
                child: CircularProgressIndicator(strokeWidth: 2, color: c),
              ),
      ),
    );
  }
}

/// Application chrome applied above the Navigator (MaterialApp.builder):
///  - clamped text scaling so accessibility sizes do not overflow,
///  - system bar icon brightness that follows the active theme on every
///    screen (also after a live dark-mode toggle),
///  - tap on any non-interactive area dismisses the keyboard.
class AppChrome extends StatelessWidget {
  final bool dark;
  final Widget child;
  const AppChrome({super.key, required this.dark, required this.child});

  @override
  Widget build(BuildContext context) {
    return MediaQuery.withClampedTextScaling(
      minScaleFactor: 0.85,
      maxScaleFactor: 1.3,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppTheme.overlayStyle(dark),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
          child: child,
        ),
      ),
    );
  }
}

/// Wraps [child] so its hit area is at least [AppTheme.minTouch] square while
/// the visual stays unchanged.
class MinTouch extends StatelessWidget {
  final Widget child;
  final double size;
  const MinTouch({super.key, required this.child, this.size = AppTheme.minTouch});

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: size, minHeight: size),
      child: Center(widthFactor: 1, heightFactor: 1, child: child),
    );
  }
}
