// Cuts the pyramid (the roof: triangle, steps and small
// squares) out of the Nubify logo for the animated splash
// screen, without the arc, the three icon circles or the
// word "Nubify".
//
//   flutter test tool/splash/make_pyramid_test.dart
//
// Writes assets/images/splash_pyramid.png: the pyramid as
// a white shape on a transparent background (the app
// colours it).

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

const String _logo = 'assets/images/nubify_logo.webp';
const String _out = 'assets/images/splash_pyramid.png';

void main() {
  testWidgets('cut the pyramid out of the logo', (WidgetTester tester) async {
    await tester.runAsync(() async {
      final ui.Codec codec = await ui.instantiateImageCodec(
        File(_logo).readAsBytesSync(),
      );
      final ui.Image image = (await codec.getNextFrame()).image;
      final ByteData rgba = (await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      ))!;
      final int w = image.width;
      final int h = image.height;

      // How white each pixel is (the logo is white on blue).
      final Float32List white = Float32List(w * h);
      for (int i = 0; i < w * h; i++) {
        final int low = math.min(
          rgba.getUint8(i * 4),
          math.min(rgba.getUint8(i * 4 + 1), rgba.getUint8(i * 4 + 2)),
        );
        white[i] = ((low - 150) / 60).clamp(0.0, 1.0);
      }

      // Pieces of white that touch each other. The pyramid
      // is its own piece: the arc and the circles do not
      // touch it.
      final Int32List label = Int32List(w * h)..fillRange(0, w * h, -1);
      final List<List<int>> boxes = <List<int>>[];
      final List<int> sizes = <int>[];
      for (int start = 0; start < w * h; start++) {
        if (white[start] < 0.5 || label[start] >= 0) {
          continue;
        }
        final int id = boxes.length;
        final List<int> box = <int>[w, h, 0, 0];
        int size = 0;
        final List<int> stack = <int>[start];
        label[start] = id;
        while (stack.isNotEmpty) {
          final int p = stack.removeLast();
          final int x = p % w;
          final int y = p ~/ w;
          size++;
          box[0] = math.min(box[0], x);
          box[1] = math.min(box[1], y);
          box[2] = math.max(box[2], x + 1);
          box[3] = math.max(box[3], y + 1);
          for (final int q in <int>[p - 1, p + 1, p - w, p + w]) {
            if (q < 0 || q >= w * h || (q % w - x).abs() > 1) {
              continue;
            }
            if (white[q] >= 0.5 && label[q] < 0) {
              label[q] = id;
              stack.add(q);
            }
          }
        }
        boxes.add(box);
        sizes.add(size);
      }

      // The biggest white piece above the word "Nubify"
      // (which starts at about half the height).
      int roof = -1;
      for (int i = 0; i < boxes.length; i++) {
        if (boxes[i][3] < h * 0.6 && (roof < 0 || sizes[i] > sizes[roof])) {
          roof = i;
        }
      }
      final List<int> box = boxes[roof];

      // Keep its soft edges too (pixels right next to it).
      const int pad = 6;
      final int left = math.max(0, box[0] - pad);
      final int top = math.max(0, box[1] - pad);
      final int outW = math.min(w, box[2] + pad) - left;
      final int outH = math.min(h, box[3] + pad) - top;
      final Uint8List pixels = Uint8List(outW * outH * 4);
      for (int y = 0; y < outH; y++) {
        for (int x = 0; x < outW; x++) {
          final int sx = left + x;
          final int sy = top + y;
          bool near = false;
          for (int dy = -2; dy <= 2 && !near; dy++) {
            for (int dx = -2; dx <= 2 && !near; dx++) {
              final int nx = sx + dx;
              final int ny = sy + dy;
              if (nx >= 0 &&
                  ny >= 0 &&
                  nx < w &&
                  ny < h &&
                  label[ny * w + nx] == roof) {
                near = true;
              }
            }
          }
          final int o = (y * outW + x) * 4;
          pixels[o] = 255;
          pixels[o + 1] = 255;
          pixels[o + 2] = 255;
          pixels[o + 3] = near ? (white[sy * w + sx] * 255).round() : 0;
        }
      }

      File(_out).writeAsBytesSync(_png(outW, outH, pixels));
      // ignore: avoid_print
      print('Pyramid: piece $roof, box $box, saved ${outW}x$outH');
    });
  });
}

//===================================================
// SMALL PNG WRITER (RGBA, no extra packages)
//===================================================

Uint8List _png(int width, int height, Uint8List rgba) {
  final BytesBuilder raw = BytesBuilder();
  for (int y = 0; y < height; y++) {
    raw.addByte(0);
    raw.add(rgba.sublist(y * width * 4, (y + 1) * width * 4));
  }
  final BytesBuilder out = BytesBuilder()
    ..add(<int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  final ByteData header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 6);
  _chunk(out, 'IHDR', header.buffer.asUint8List());
  _chunk(
    out,
    'IDAT',
    Uint8List.fromList(ZLibCodec(level: 9).encode(raw.toBytes())),
  );
  _chunk(out, 'IEND', Uint8List(0));
  return out.toBytes();
}

void _chunk(BytesBuilder out, String type, Uint8List data) {
  final Uint8List typed = Uint8List.fromList(type.codeUnits);
  final ByteData length = ByteData(4)..setUint32(0, data.length);
  final ByteData crc = ByteData(4)
    ..setUint32(0, _crc(<int>[...typed, ...data]));
  out
    ..add(length.buffer.asUint8List())
    ..add(typed)
    ..add(data)
    ..add(crc.buffer.asUint8List());
}

final List<int> _crcTable = List<int>.generate(256, (int n) {
  int c = n;
  for (int k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int _crc(List<int> bytes) {
  int c = 0xFFFFFFFF;
  for (final int byte in bytes) {
    c = _crcTable[(c ^ byte) & 0xFF] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFF;
}
