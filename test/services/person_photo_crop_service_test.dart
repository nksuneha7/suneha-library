import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:my123/services/person_photo_crop_service.dart';

void main() {
  testWidgets('picker cancel does not open cropper', (tester) async {
    var cropCalls = 0;
    final service = PersonPhotoCropService(
      picker: (_) async => null,
      cropper: ({
        required context,
        required sourcePath,
        required maxOutputSize,
        required outputQuality,
      }) async {
        cropCalls++;
        return null;
      },
    );
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(builder: (value) {
          context = value;
          return const SizedBox();
        }),
      ),
    );

    final result = await service.pickAndCrop(
      context: context,
      source: ImageSource.gallery,
      maxOutputSize: 1000,
      outputQuality: 70,
    );

    expect(result, isNull);
    expect(cropCalls, 0);
  });

  testWidgets('crop cancel returns null and keeps save flow untouched',
      (tester) async {
    final service = PersonPhotoCropService(
      picker: (_) async => XFile('picked.jpg'),
      cropper: ({
        required context,
        required sourcePath,
        required maxOutputSize,
        required outputQuality,
      }) async =>
          null,
    );
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(builder: (value) {
          context = value;
          return const SizedBox();
        }),
      ),
    );

    final result = await service.pickAndCrop(
      context: context,
      source: ImageSource.camera,
      maxOutputSize: 1600,
      outputQuality: 95,
    );

    expect(result, isNull);
  });
}
