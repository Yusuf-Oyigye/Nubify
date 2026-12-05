import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/widgets/profile/nubify_avatar.dart';

void main() {
  group('NubifyAvatarColors.keyFor', () {
    test('changes with the faculty and with the avatar style', () {
      final String medicineMale = NubifyAvatarColors.keyFor(
        NubifyAvatarStyle.male,
        'medicine',
      );

      expect(
        NubifyAvatarColors.keyFor(NubifyAvatarStyle.male, 'medicine'),
        medicineMale,
      );
      expect(
        NubifyAvatarColors.keyFor(NubifyAvatarStyle.male, 'computer_science'),
        isNot(medicineMale),
      );
      expect(
        NubifyAvatarColors.keyFor(NubifyAvatarStyle.hijab, 'medicine'),
        isNot(medicineMale),
      );
      expect(
        NubifyAvatarColors.keyFor(NubifyAvatarStyle.neutral, ''),
        isNot(medicineMale),
      );
    });
  });

  testWidgets('the saved avatar picture fills the whole square', (
    WidgetTester tester,
  ) async {
    await tester.runAsync(() async {
      const int size = 64;
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      NubifyAvatarPainter(
        style: NubifyAvatarStyle.male,
        color: NubifyAvatarColors.forFaculty('medicine'),
        fill: true,
      ).paint(Canvas(recorder), const Size(size + .0, size + .0));

      final ui.Image image = await recorder.endRecording().toImage(size, size);
      final ByteData? pixels = await image.toByteData();
      image.dispose();

      // The top-left corner is painted (a circle-cut picture
      // would leave it see-through), so circles, hearts and
      // rounded squares all show the avatar with no gaps.
      expect(pixels!.getUint8(3), 255);
    });
  });
}
