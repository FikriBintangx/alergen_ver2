import 'package:flutter/cupertino.dart' show CupertinoButton;
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'cat_mascot.dart';
import 'theme.dart';

/// Komponen UI gaya "Dot": hitam-putih, bentuk pill/bulat besar,
/// aksen ungu cuma di maskot & item aktif.

/// Tombol kaca bulat untuk aksi di header.
class DotCircleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final String? tooltip;

  const DotCircleButton({
    super.key,
    required this.icon,
    this.onTap,
    this.size = 52,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final btn = GlassIconButton(
      useOwnLayer: true,
      onPressed: onTap,
      size: size,
      icon: Icon(icon, size: size * 0.44, color: AppTheme.text),
    );
    return tooltip == null ? btn : Tooltip(message: tooltip!, child: btn);
  }
}

/// Area scroll memenuhi layar sampai tepi atas. Jarak awal untuk maskot dan
/// pil harus berada di dalam konten yang di-scroll, bukan di luar viewport.
class DotChatViewport extends StatelessWidget {
  const DotChatViewport({
    super.key,
    required this.header,
    required this.contentBuilder,
    this.onHistory,
    this.onNew,
  });

  final DotHeader header;
  final VoidCallback? onHistory;
  final VoidCallback? onNew;
  final Widget Function(double topInset) contentBuilder;

  @override
  Widget build(BuildContext context) {
    final safeTop = MediaQuery.paddingOf(context).top;
    final topInset = safeTop + DotHeader.extentOf(context) + 6;
    return Stack(
      alignment: Alignment.topCenter,
      children: [
        Positioned.fill(
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Colors.white],
            ).createShader(Rect.fromLTWH(0, safeTop * .6, bounds.width,
                safeTop * .4 + DotHeader._pillTop)),
            child: contentBuilder(topInset),
          ),
        ),
        Positioned(top: safeTop, child: IgnorePointer(child: header)),
        if (onHistory != null)
          Positioned(
            top: safeTop + 6,
            left: 16,
            child: DotCircleButton(
                icon: Icons.history_rounded,
                tooltip: 'Riwayat chat',
                size: AppTheme.minTouch,
                onTap: onHistory),
          ),
        if (onNew != null)
          Positioned(
            top: safeTop + 6,
            right: 16,
            child: DotCircleButton(
                icon: Icons.edit_square,
                tooltip: 'Chat baru',
                size: AppTheme.minTouch,
                onTap: onNew),
          ),
      ],
    );
  }
}

/// Hanya area di sekitar nama dan status yang memakai kaca.
class DotHeader extends StatelessWidget {
  final String name;
  final String? status;
  final Widget? mascot;

  const DotHeader({
    super.key,
    required this.name,
    this.status,
    this.mascot,
  });

  static const mascotSize = 54.0;
  static const _pillTop = 43.0;
  static const _padding = EdgeInsets.fromLTRB(14, 10, 14, 7);
  static const _titleSize = 14.0;
  static const _statusSize = 10.5;

  static double extentOf(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return _pillTop +
        _padding.vertical +
        2 +
        1.2 * (scaler.scale(_titleSize) + scaler.scale(_statusSize));
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.topCenter,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: _pillTop),
          child: GlassContainer(
            useOwnLayer: true,
            settings: LiquidGlassSettings.ios27(context).copyWith(
              frost: 12,
              frostOpacity: 0.92,
              backerColor: AppTheme.bg.withValues(alpha: .32),
            ),
            shape: const LiquidRoundedRectangle(borderRadius: 22),
            padding: _padding,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 94, maxWidth: 194),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppTheme.text,
                      fontSize: _titleSize,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                  if (status != null) ...[
                    const SizedBox(height: 2),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: Text(
                        status!,
                        key: ValueKey(status),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppTheme.text.withValues(alpha: .78),
                          fontSize: _statusSize,
                          height: 1.2,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        Positioned(
          top: 0,
          child:
              mascot ?? const CatMascot(size: mascotSize, withMagnifier: false),
        ),
      ],
    );
  }
}

/// Navigasi AlergiQ. Satu lapisan kaca untuk tab dan tombol tema.
class DotNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onToggleTheme;
  final Widget themeIcon;

  const DotNavBar({
    super.key,
    required this.currentIndex,
    required this.onSelect,
    required this.onToggleTheme,
    required this.themeIcon,
  });

  static const _tabs = [
    GlassTab(
      icon: Icon(Icons.home_outlined),
      activeIcon: Icon(Icons.home_rounded),
      label: 'Mulai',
    ),
    GlassTab(
      icon: Icon(Icons.document_scanner_outlined),
      activeIcon: Icon(Icons.document_scanner_rounded),
      label: 'Scan Label',
    ),
    GlassTab(
      icon: Icon(Icons.chat_bubble_outline_rounded),
      activeIcon: Icon(Icons.chat_bubble_rounded),
      label: 'Tanya AI',
    ),
    GlassTab(
      icon: Icon(Icons.history),
      activeIcon: Icon(Icons.history_rounded),
      label: 'Riwayat',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 360;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 12),
      child: Align(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: GlassTabBar.bottom(
            tabs: _tabs,
            selectedIndex: currentIndex,
            onTabSelected: onSelect,
            barHeight: AppTheme.navBarHeight,
            verticalPadding: 0,
            horizontalPadding: narrow ? 12 : 22,
            iconSize: 20,
            labelFontSize: 10,
            iconLabelSpacing: 1,
            selectedIconColor: AppTheme.brand,
            selectedLabelColor: AppTheme.brand,
            unselectedIconColor: AppTheme.text,
            unselectedLabelColor: AppTheme.text,
            extraButton: GlassTabBarExtraButton(
              label: AppTheme.isDark ? 'Mode Terang' : 'Mode Gelap',
              icon: themeIcon,
              size: AppTheme.navBarHeight,
              onTap: onToggleTheme,
            ),
          ),
        ),
      ),
    );
  }
}

/// Pemilih dua mode yang bisa diketuk atau digeser.
class DotModePicker extends StatelessWidget {
  final String first;
  final String second;
  final String? third;
  final int selected;
  final ValueChanged<int> onSelect;

  const DotModePicker({
    super.key,
    required this.first,
    required this.second,
    this.third,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final label = Theme.of(context).textTheme.labelLarge!.copyWith(
          fontSize: 13,
          color: AppTheme.text,
        );
    return GlassSegmentedControl(
      useOwnLayer: true,
      height: AppTheme.minTouch,
      padding: const EdgeInsets.all(3),
      selectedIndex: selected,
      onSegmentSelected: onSelect,
      segments: [
        GlassSegment(label: first),
        GlassSegment(label: second),
        if (third != null) GlassSegment(label: third!),
      ],
      activeSelectedColor: AppTheme.brand,
      selectedTextStyle: label.copyWith(fontWeight: FontWeight.w600),
      unselectedTextStyle: label.copyWith(fontWeight: FontWeight.w400),
    );
  }
}

/// Aksi utama dan sekunder pada halaman awal dan pemindai.
class DotGlassAction extends StatelessWidget {
  const DotGlassAction({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.primary = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final foreground = primary ? AppTheme.onBrand : AppTheme.text;
    return GlassButton.custom(
      useOwnLayer: true,
      shape: const LiquidRoundedRectangle(borderRadius: 28),
      style: primary ? GlassButtonStyle.prominent : GlassButtonStyle.filled,
      tintColor: primary ? AppTheme.brandDeep : null,
      enabled: onPressed != null,
      onTap: onPressed ?? () {},
      label: label,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 50),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 19, color: foreground),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opsi pilihan ala Dot (baris pill di dalam bubble, centang saat dipilih).
class DotChoice extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const DotChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TapScale(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        decoration: BoxDecoration(
          color: AppTheme.surface2,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: selected ? AppTheme.brand : AppTheme.text,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            AnimatedOpacity(
              opacity: selected ? 1 : 0,
              duration: const Duration(milliseconds: 160),
              child: Icon(Icons.check_rounded, size: 22, color: AppTheme.brand),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pilihan tunggal dengan menu kaca yang terbuka dari posisi field.
class DotChoiceField extends StatelessWidget {
  const DotChoiceField({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.icon,
  });

  final String label;
  final String value;
  final List<String> options;
  final ValueChanged<String> onChanged;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final width = (232 * scale).clamp(220.0, 320.0);
    final radius = BorderRadius.circular(22);
    return GlassMenu(
      menuSemanticLabel: label,
      // Redam warna tombol di belakang menu agar tidak terlihat terpilih.
      settings: LiquidGlassSettings.ios27(context).copyWith(
        blur: 24,
        bodyMode: GlassBodyMode.clear,
        glassColor:
            AppTheme.isDark ? const Color(0xB338383C) : const Color(0xB3FFFFFF),
      ),
      autoAdjustToScreen: true,
      menuPadding: const EdgeInsets.all(12),
      menuWidth: width.clamp(0.0, MediaQuery.sizeOf(context).width - 24),
      menuBorderRadius: 24,
      itemBorderRadius: 18,
      selectionColor: AppTheme.brand.withValues(alpha: .16),
      items: [
        for (final option in options)
          GlassMenuItem(
            title: option,
            titleStyle: text.bodyLarge?.copyWith(
              color: AppTheme.text,
              fontWeight: option == value ? FontWeight.w600 : FontWeight.w400,
            ),
            height: 46 * scale.clamp(1.0, 2.0),
            semanticsSelected: option == value,
            trailing: option == value
                ? Icon(Icons.check_rounded, color: AppTheme.brand, size: 22)
                : null,
            onTap: () {
              if (value != option) onChanged(option);
            },
          ),
      ],
      triggerBuilder: (context, toggle) => CupertinoButton(
        padding: EdgeInsets.zero,
        borderRadius: radius,
        onPressed: () {
          FocusScope.of(context).unfocus();
          toggle();
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: AppTheme.isDark ? const Color(0x12FFFFFF) : Colors.white,
            borderRadius: radius,
            border: Border.all(color: AppTheme.borderSubtle),
          ),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, color: AppTheme.muted, size: 22),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: text.bodySmall?.copyWith(
                          color:
                              AppTheme.isDark ? Colors.white70 : AppTheme.muted,
                          height: 1.2,
                        )),
                    const SizedBox(height: 2),
                    Text(value,
                        style: text.bodyLarge?.copyWith(
                          color: AppTheme.text,
                          fontWeight: FontWeight.w500,
                          height: 1.2,
                        )),
                  ],
                ),
              ),
              Icon(Icons.unfold_more_rounded, color: AppTheme.brand, size: 21),
            ],
          ),
        ),
      ),
    );
  }
}
