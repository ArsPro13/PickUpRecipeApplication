import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
      timeout: const Duration(minutes: 4),
      responseDataCallback: writeScreenshots,
    );

// Called only after the device test passes; device failures retain their diagnostics.
Future<void> writeScreenshots(Map<String, dynamic>? data) async {
  final output =
      Directory(Platform.environment['UI_SCREENSHOT_DIR'] ?? 'build/ui-check');
  await output.create(recursive: true);
  final recognition = data?['scenario'] == 'recognition';
  final expected = recognition
      ? {'recognition-loading', 'recognition-fields'}
      : {
          'login-light',
          'recipes-light',
          'recipes-dark',
          'brew-dark',
          'rating-light',
        };
  final brightness = <String, int>{};
  for (final image in (data?['screenshots'] as List? ?? [])) {
    final name = image['screenshotName'] as String;
    if (!expected.remove(name)) {
      throw StateError('Unexpected screenshot: $name');
    }
    final file = File('${output.path}/$name.png');
    await file.writeAsBytes(List<int>.from(image['bytes']));
    if (name.startsWith('recipes-')) {
      final bitmap = img.decodePng(await file.readAsBytes())!;
      final sample = img.copyResize(bitmap,
          width: 1, height: 1, interpolation: img.Interpolation.average);
      brightness[name] = sample.getPixel(0, 0).luminance.round();
    }
  }
  if (expected.isNotEmpty) {
    throw StateError('Missing screenshots: $expected');
  }
  if (!recognition &&
      brightness['recipes-light']! - brightness['recipes-dark']! < 35) {
    throw StateError(
        'Recipe captures do not show distinct light and dark themes: $brightness');
  }
}
