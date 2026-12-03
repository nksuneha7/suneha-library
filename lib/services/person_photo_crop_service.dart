import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';

typedef PersonPhotoPicker = Future<XFile?> Function(ImageSource source);
typedef PersonPhotoCropper = Future<CroppedFile?> Function({
  required BuildContext context,
  required String sourcePath,
  required int maxOutputSize,
  required int outputQuality,
});

class PersonPhotoCropService {
  PersonPhotoCropService({
    PersonPhotoPicker? picker,
    PersonPhotoCropper? cropper,
  })  : _picker = picker ?? _pick,
        _cropper = cropper ?? _crop;

  static final PersonPhotoCropService instance = PersonPhotoCropService();

  final PersonPhotoPicker _picker;
  final PersonPhotoCropper _cropper;

  Future<File?> pickAndCrop({
    required BuildContext context,
    required ImageSource source,
    required int maxOutputSize,
    required int outputQuality,
  }) async {
    final picked = await _picker(source);
    if (picked == null) return null;
    if (!context.mounted) return null;

    final cropped = await _cropper(
      context: context,
      sourcePath: picked.path,
      maxOutputSize: maxOutputSize,
      outputQuality: outputQuality,
    );
    if (cropped == null) return null;

    final file = File(cropped.path);
    if (!await file.exists()) {
      throw const FormatException('Cropped photo file is unavailable.');
    }
    return file;
  }

  static Future<XFile?> _pick(ImageSource source) {
    return ImagePicker().pickImage(source: source);
  }

  static Future<CroppedFile?> _crop({
    required BuildContext context,
    required String sourcePath,
    required int maxOutputSize,
    required int outputQuality,
  }) {
    return ImageCropper().cropImage(
      sourcePath: sourcePath,
      maxWidth: maxOutputSize,
      maxHeight: maxOutputSize,
      compressFormat: ImageCompressFormat.jpg,
      compressQuality: outputQuality,
      aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: 'Crop Photo',
          toolbarColor: const Color(0xff4f46e5),
          toolbarWidgetColor: Colors.white,
          activeControlsWidgetColor: const Color(0xff7c3aed),
          cropStyle: CropStyle.rectangle,
          initAspectRatio: CropAspectRatioPreset.square,
          lockAspectRatio: true,
          showCropGrid: true,
          aspectRatioPresets: const [CropAspectRatioPreset.square],
        ),
        IOSUiSettings(
          title: 'Crop Photo',
          doneButtonTitle: 'Done',
          cancelButtonTitle: 'Cancel',
          cropStyle: CropStyle.rectangle,
          aspectRatioLockEnabled: true,
          resetAspectRatioEnabled: false,
          aspectRatioPickerButtonHidden: true,
          aspectRatioPresets: const [CropAspectRatioPreset.square],
        ),
        WebUiSettings(
          context: context,
          presentStyle: WebPresentStyle.dialog,
          size: const CropperSize(width: 520, height: 520),
          viewwMode: WebViewMode.mode_1,
          movable: true,
          zoomable: true,
          rotatable: true,
          scalable: true,
        ),
      ],
    );
  }
}
