import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

Future<Uint8List?> editSquareImage(
  BuildContext context,
  Uint8List bytes, {
  bool circularPreview = false,
}) async {
  if (bytes.length > 20 * 1024 * 1024) {
    throw const FormatException('Imagem muito grande');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  ui.Image? image;
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      final largest = math.max(descriptor.width, descriptor.height);
      final scale = math.min(1.0, 2048 / largest);
      final codec = await descriptor.instantiateCodec(
        targetWidth: math.max(1, (descriptor.width * scale).round()),
        targetHeight: math.max(1, (descriptor.height * scale).round()),
      );
      try {
        image = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
    if (!context.mounted) return null;
    final source = image;
    final route = DialogRoute<Uint8List>(
      context: context,
      builder: (_) => ImageCropDialog(image: source, circle: circularPreview),
    );
    final result = await Navigator.of(context, rootNavigator: true).push(route);
    await route.completed;
    return result;
  } finally {
    image?.dispose();
    buffer.dispose();
  }
}

class ImageCropDialog extends StatefulWidget {
  const ImageCropDialog({super.key, required this.image, required this.circle});

  final ui.Image image;
  final bool circle;

  @override
  State<ImageCropDialog> createState() => _ImageCropDialogState();
}

Future<Uint8List> renderSquareCrop(
  ui.Image image, {
  required int turns,
  required double zoom,
  required Offset offset,
}) async {
  final recorder = ui.PictureRecorder();
  _CropPainter(image, turns, zoom, offset).paint(
    Canvas(recorder),
    const Size.square(320),
  );
  final picture = recorder.endRecording();
  try {
    final output = await picture.toImage(320, 320);
    try {
      final data = await output.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('Não foi possível gerar a imagem.');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      output.dispose();
    }
  } finally {
    picture.dispose();
  }
}

class _ImageCropDialogState extends State<ImageCropDialog> {
  int _turns = 0;
  double _zoom = 1;
  Offset _offset = Offset.zero;
  bool _saving = false;
  bool _saveFailed = false;

  _CropPainter get _painter =>
      _CropPainter(widget.image, _turns, _zoom, _offset);

  void _move(Offset delta) {
    final half = _painter.panRange;
    _offset = Offset(
      (_offset.dx + delta.dx).clamp(-half.dx, half.dx),
      (_offset.dy + delta.dy).clamp(-half.dy, half.dy),
    );
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      final result = await renderSquareCrop(widget.image,
          turns: _turns, zoom: _zoom, offset: _offset);
      if (mounted) Navigator.pop(context, result);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveFailed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final edge = (MediaQuery.sizeOf(context).width - 128).clamp(48.0, 290.0);
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(widget.circle ? 'Ajustar foto de perfil' : 'Ajustar capa'),
        scrollable: true,
        content: SizedBox(
          width: edge,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Arraste a imagem para escolher o enquadramento.'),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius:
                    BorderRadius.circular(widget.circle ? edge / 2 : 12),
                child: GestureDetector(
                  onPanUpdate: _saving
                      ? null
                      : (details) =>
                          setState(() => _move(details.delta / edge)),
                  child:
                      CustomPaint(size: Size.square(edge), painter: _painter),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Text('Zoom'),
                  Expanded(
                    child: Slider(
                      value: _zoom,
                      min: 1,
                      max: 4,
                      onChanged: _saving
                          ? null
                          : (value) => setState(() {
                                _zoom = value;
                                _move(Offset.zero);
                              }),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Girar 90°',
                    icon: const Icon(Icons.rotate_right),
                    onPressed: _saving
                        ? null
                        : () => setState(() {
                              _turns = (_turns + 1) % 4;
                              _offset = Offset.zero;
                            }),
                  ),
                ],
              ),
              if (_saveFailed)
                Text('Não foi possível salvar a imagem. Tente novamente.',
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: _saving ? null : _save,
              child: const Text('Usar imagem')),
        ],
      ),
    );
  }
}

class _CropPainter extends CustomPainter {
  const _CropPainter(this.image, this.turns, this.zoom, this.offset);

  final ui.Image image;
  final int turns;
  final double zoom;
  final Offset offset;

  Size get _scaledSize {
    final factor = zoom / math.min(image.width, image.height);
    return Size(image.width * factor, image.height * factor);
  }

  Offset get panRange {
    final scaled = _scaledSize;
    final rotated = turns.isOdd ? scaled.flipped : scaled;
    return Offset((rotated.width - 1) / 2, (rotated.height - 1) / 2);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final scaled = _scaledSize;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(
        size.width * (0.5 + offset.dx), size.height * (0.5 + offset.dy));
    canvas.rotate(turns * math.pi / 2);
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromCenter(
          center: Offset.zero,
          width: scaled.width * size.width,
          height: scaled.height * size.height),
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CropPainter oldDelegate) =>
      image != oldDelegate.image ||
      turns != oldDelegate.turns ||
      zoom != oldDelegate.zoom ||
      offset != oldDelegate.offset;
}
