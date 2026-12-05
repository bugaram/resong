import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resong/core/palette.dart';
import 'package:resong/core/theme.dart';
import 'package:resong/widgets/liquid_wave_backdrop.dart';

const _cover = ArtworkPalette(
  accent: Color(0xFF39A0BD),
  backdrop: Color(0xFF174353),
  secondary: Color(0xFF0E2C38),
  highlight: Color(0xFF5DC4DE),
);

void main() {
  testWidgets('ondas ambientes mudam sem redesenhar a cada frame',
      (tester) async {
    await tester.pumpWidget(_host());
    final background = _background();
    var painter = tester.widget<CustomPaint>(background).painter;
    var frameUpdates = 0;
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final next = tester.widget<CustomPaint>(background).painter;
      if (!identical(painter, next)) frameUpdates++;
      painter = next;
    }
    expect(frameUpdates, 24,
        reason: 'cadência ambiente em ~1 segundo');
  });

  testWidgets('o fundo de uma aba invisível não solicita novos frames',
      (tester) async {
    final enabled = ValueNotifier(true);
    addTearDown(enabled.dispose);
    await tester.pumpWidget(_host(enabled: enabled));
    await tester.pump(const Duration(milliseconds: 80));
    enabled.value = false;
    await tester.pumpAndSettle();
    final background = _background();
    final hiddenPainter = tester.widget<CustomPaint>(background).painter;
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 80));
      expect(
          tester.widget<CustomPaint>(background).painter, same(hiddenPainter));
    }
    expect(tester.binding.hasScheduledFrame, isFalse);
    enabled.value = true;
    await tester.pump();
    final visiblePainter = tester.widget<CustomPaint>(background).painter;
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.widget<CustomPaint>(background).painter,
        isNot(same(visiblePainter)));
  });
}

Finder _background() => find
    .descendant(
      of: find.byType(LiquidWaveBackdrop),
      matching: find.byType(CustomPaint),
    )
    .first;

Widget _host({ValueNotifier<bool>? enabled}) => MaterialApp(
      theme: AppTheme.black(),
      home: Scaffold(
        body: enabled == null
            ? _waves
            : ValueListenableBuilder(
                valueListenable: enabled,
                child: _waves,
                builder: (_, visible, child) =>
                    TickerMode(enabled: visible, child: child!),
              ),
      ),
    );

const _waves = LiquidWaveBackdrop(palette: _cover, child: SizedBox.expand());
