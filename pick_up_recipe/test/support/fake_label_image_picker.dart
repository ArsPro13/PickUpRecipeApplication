import 'dart:convert';

import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

class FakeLabelImagePicker extends ImagePickerPlatform {
  FakeLabelImagePicker({this.photo});

  String? photo;
  Future<void>? selection;
  final sources = <ImageSource>[];

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    sources.add(source);
    if (selection case final pending?) await pending;
    final image = photo;
    return image == null ? null : XFile.fromData(base64Decode(image));
  }
}
