/// [SocialImagePicker] on package `image_picker` (iOS Info.plist `NSPhotoLibraryUsageDescription`; Android needs
/// nothing on API 33+ thanks to the photo picker); `friendsSocialOverrides` installs it as `socialImagePickerProvider`.
library;

import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

import '../social_platform.dart';

class PluginImagePicker implements SocialImagePicker {
  PluginImagePicker([ImagePicker? picker]) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  bool get isAvailable => true;

  @override
  Future<Uint8List?> pick() async {
    final file = await _picker.pickImage(source: ImageSource.gallery);
    return file?.readAsBytes();
  }
}
