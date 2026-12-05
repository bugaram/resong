import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resong/widgets/image_crop_dialog.dart';

void main() {
  testWidgets('editor exporta um recorte quadrado com a rotação aplicada',
      (tester) async {
    final input = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
        ..drawRect(
            const Rect.fromLTWH(0, 0, 50, 50), Paint()..color = Colors.red)
        ..drawRect(
            const Rect.fromLTWH(50, 0, 50, 50), Paint()..color = Colors.blue);
      final picture = recorder.endRecording();
      final image = await picture.toImage(100, 50);
      picture.dispose();
      return image;
    }))!;

    addTearDown(input.dispose);
    late BuildContext editorContext;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        editorContext = context;
        return const Scaffold();
      }),
    ));
    unawaited(showDialog<Uint8List>(
      context: editorContext,
      builder: (_) => ImageCropDialog(image: input, circle: false),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Girar 90°'));
    await tester.pump();
    expect(find.text('Usar imagem'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final cropped =
          await renderSquareCrop(input, turns: 1, zoom: 1, offset: Offset.zero);
      final codec = await ui.instantiateImageCodec(cropped);
      final image = (await codec.getNextFrame()).image;
      final data = (await image.toByteData())!;
      expect([image.width, image.height], [320, 320]);
      final top = (80 * image.width + 160) * 4;
      final bottom = (240 * image.width + 160) * 4;
      expect(data.getUint8(top), greaterThan(data.getUint8(top + 2)));
      expect(data.getUint8(bottom + 2), greaterThan(data.getUint8(bottom)));
      image.dispose();
      codec.dispose();
    });
  });
}
