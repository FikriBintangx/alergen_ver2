import 'package:alergiq/cat_mascot.dart';
import 'package:alergiq/dot_ui.dart';
import 'package:alergiq/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

Widget _app(Widget child) => LiquidGlassWidgets.wrap(
      theme: const GlassThemeData.ios27(),
      brightnessResolver: Theme.maybeBrightnessOf,
      child: MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: AppTheme.isDark ? ThemeMode.dark : ThemeMode.light,
        home: child,
      ),
    );

void main() {
  testWidgets('Glass menu can dismiss and change the selected value',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    var skin = 'Normal';
    await tester.pumpWidget(_app(Scaffold(
      body: Align(
        alignment: Alignment.bottomCenter,
        child: StatefulBuilder(
          builder: (context, update) => DotChoiceField(
            label: 'Tipe Kulit',
            value: skin,
            options: const [
              'Normal',
              'Kering',
              'Berminyak',
              'Sensitif',
              'Eksim/Atopik'
            ],
            onChanged: (value) => update(() => skin = value),
          ),
        ),
      ),
    )));
    await tester.pumpAndSettle();

    Future<void> openMenu() async {
      await tester.tap(find.text('Tipe Kulit'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(tester.getBottomLeft(find.text('Eksim/Atopik')).dy, lessThan(568));
    }

    await openMenu();
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(skin, 'Normal');
    expect(find.text('Sensitif'), findsNothing);

    await openMenu();
    await tester.tap(find.text('Sensitif'));
    await tester.pumpAndSettle();
    expect(skin, 'Sensitif');
    expect(find.text('Sensitif'), findsOneWidget);
    expect(find.text('Normal'), findsNothing);
  });

  testWidgets('Chat keeps the glass pill around the name and status only',
      (tester) async {
    for (final status in ['Mode dataset lokal', 'AI online', 'Lagi mikir…']) {
      await tester.pumpWidget(_app(Scaffold(
        body: Center(child: DotHeader(name: 'AlergiQ', status: status)),
      )));
      await tester.pumpAndSettle();
      expect(find.byType(CatMascot), findsOneWidget);
      expect(find.text('AlergiQ'), findsOneWidget);
      expect(find.text(status), findsOneWidget);
      final pill = find.byType(GlassContainer);
      expect(pill, findsOneWidget);
      expect(find.descendant(of: pill, matching: find.text('AlergiQ')),
          findsOneWidget);
      expect(find.descendant(of: pill, matching: find.text(status)),
          findsOneWidget);
      expect(find.descendant(of: pill, matching: find.byType(CatMascot)),
          findsNothing);
      expect(find.byType(GlassIconButton), findsNothing);
    }
  });

  testWidgets('Content scrolls behind the fixed chat header', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.padding = const FakeViewPadding(top: 50);
    addTearDown(tester.view.reset);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_app(Scaffold(
      body: SafeArea(
        top: false,
        child: DotChatViewport(
          header: const DotHeader(name: 'AlergiQ', status: 'AI online'),
          contentBuilder: (inset) => ListView(
            controller: controller,
            padding: EdgeInsets.only(top: inset),
            children: const [
              Text('Pertanyaan pertama'),
              SizedBox(height: 1500),
            ],
          ),
        ),
      ),
    )));
    await tester.pumpAndSettle();
    final pill = find.byType(GlassContainer);
    final pillRect = tester.getRect(pill);
    expect(tester.getSize(find.byType(DotHeader)).height, lessThan(100));
    final first = find.text('Pertanyaan pertama');
    expect(tester.getTopLeft(find.byType(ListView)).dy, 0);
    expect(tester.getTopLeft(find.byType(CatMascot)).dy, 50);
    expect(tester.getTopLeft(first).dy, greaterThan(pillRect.bottom));
    await tester.dragFrom(pillRect.center, const Offset(0, -85));
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(0));
    expect(tester.getTopLeft(first).dy, lessThan(pillRect.bottom));
    expect(tester.getRect(pill), pillRect);
  });

  for (final dark in [true, false]) {
    testWidgets('Navigation, theme action and safe area (dark=$dark)',
        (tester) async {
      final original = AppTheme.isDark;
      addTearDown(() => AppTheme.setDark(original));
      AppTheme.setDark(dark);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(dark ? 320 : 430, 720);
      tester.view.padding = const FakeViewPadding(bottom: 34);
      addTearDown(tester.view.reset);

      var selected = 0;
      var toggles = 0;
      await tester.pumpWidget(_app(StatefulBuilder(
        builder: (context, setState) => Scaffold(
          extendBody: true,
          bottomNavigationBar: DotNavBar(
            currentIndex: selected,
            onSelect: (index) => setState(() => selected = index),
            onToggleTheme: () => toggles++,
            themeIcon: const Icon(Icons.brightness_6),
          ),
        ),
      )));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(GlassTabBar)).height,
          inInclusiveRange(AppTheme.minTouch, 54.0));
      expect(tester.getBottomLeft(find.byType(GlassTabBar)).dy,
          lessThanOrEqualTo(720 - 34));
      for (final (index, label)
          in ['Mulai', 'Scan Label', 'Tanya AI', 'Riwayat'].indexed) {
        await tester.tapAt(tester.getCenter(find.text(label).first));
        await tester.pumpAndSettle();
        expect(selected, index);
      }
      await tester.tap(find.byIcon(Icons.brightness_6));
      await tester.pumpAndSettle();
      expect(toggles, 1);
      expect(selected, 3);
    });
  }

  testWidgets('Swipe across tabs and switch scan modes', (tester) async {
    var selected = 0;
    var mode = 0;
    await tester.pumpWidget(_app(StatefulBuilder(
      builder: (context, setState) => Scaffold(
        body: Center(
          child: DotModePicker(
            first: 'Makanan (BPOM)',
            second: 'Skincare (INCI)',
            selected: mode,
            onSelect: (index) => setState(() => mode = index),
          ),
        ),
        bottomNavigationBar: DotNavBar(
          currentIndex: selected,
          onSelect: (index) => setState(() => selected = index),
          onToggleTheme: () {},
          themeIcon: const Icon(Icons.brightness_6),
        ),
      ),
    )));
    await tester.pumpAndSettle();
    final start = tester.getCenter(find.text('Mulai').first);
    final end = tester.getCenter(find.text('Riwayat').first);
    await tester.timedDragFrom(
        start, end - start, const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(selected, 3);
    await tester.tapAt(tester.getCenter(find.text('Skincare (INCI)').first));
    await tester.pumpAndSettle();
    expect(mode, 1);
    await tester.tapAt(tester.getCenter(find.text('Makanan (BPOM)').first));
    await tester.pumpAndSettle();
    expect(mode, 0);
  });

  testWidgets('Camera action fires once and stays disabled while busy',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(_app(StatefulBuilder(
      builder: (context, setState) => Scaffold(
        body: Center(
          child: SizedBox(
            width: 140,
            child: DotGlassAction(
              icon: Icons.camera_alt_outlined,
              label: 'Kamera',
              primary: true,
              onPressed: calls == 0 ? () => setState(() => calls++) : null,
            ),
          ),
        ),
      ),
    )));
    await tester.pumpAndSettle();
    final action = find.byType(DotGlassAction);
    expect(tester.getSize(action).height, greaterThanOrEqualTo(44));
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(
        tester.widget<GlassButton>(find.byType(GlassButton)).enabled, isFalse);
    await tester.tapAt(tester.getCenter(action));
    await tester.pumpAndSettle();
    expect(calls, 1);
  });
}
