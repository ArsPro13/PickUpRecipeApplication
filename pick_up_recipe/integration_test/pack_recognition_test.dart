import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pick_up_recipe/core/api_client.dart';
import 'package:pick_up_recipe/src/general_widgets/app_layout.dart';
import 'package:pick_up_recipe/src/general_widgets/app_surface.dart';
import 'package:pick_up_recipe/l10n/app_localizations.dart';
import 'package:pick_up_recipe/src/features/inserting_pack_info/presentation/inserting_pack_info_widget.dart';
import 'package:pick_up_recipe/src/themes/app_theme.dart';

import '../test/support/fake_label_image_picker.dart';

class _PhotoAPI extends ApiClient {
  _PhotoAPI() : super(onAuthError: () async {});
  final answer = Completer<http.Response>();

  @override
  Future<http.Response> postLabelPhoto(String endpoint, List<int> image) {
    expect(endpoint, '/packs/recognize');
    expect(image, isNotEmpty);
    return answer.future;
  }

  @override
  Future<http.Response> getCached(
          String endpoint, Map<String, String> queryParams,
          {required String cacheKey}) async =>
      http.Response('[]', 200);
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized()
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('review the detected label and highlight an uncertain score',
      (tester) async {
    final api = _PhotoAPI();
    GetIt.I.registerSingleton<ApiClient>(api);
    addTearDown(() => GetIt.I.reset());
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
      theme: lightTheme,
      locale: const Locale('ru'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
      builder: (context, child) => PaperBackground(child: child!),
      home: Builder(
          builder: (context) => AppScreen(
              title: AppLocalizations.of(context).packFormTitle,
              showNav: false,
              showBack: false,
              body: const [InsertingPackInfoWidget()])),
    )));
    final form = tester.element(find.byType(InsertingPackInfoWidget));
    final texts = AppLocalizations.of(form);
    const url = String.fromEnvironment('TEST_LABEL_URL');
    var photo =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jh1sAAAAASUVORK5CYII=';
    if (url.isNotEmpty) {
      final uri = Uri.parse(url);
      expect(uri.host, '127.0.0.1');
      final response = await http.get(uri).timeout(const Duration(seconds: 10));
      expect(response.statusCode, 200);
      photo = base64Encode(response.bodyBytes);
    }
    final originalPicker = ImagePickerPlatform.instance;
    ImagePickerPlatform.instance = FakeLabelImagePicker(photo: photo);
    addTearDown(() => ImagePickerPlatform.instance = originalPicker);
    final camera = find.text(texts.packFormPhotoTake);
    await tester.ensureVisible(camera);
    await tester.tap(camera);
    await tester.pump();
    expect(find.text(texts.packRecognitionLoadingNote), findsOneWidget);
    await binding.convertFlutterSurfaceToImage();
    binding.reportData ??= {};
    binding.reportData!['scenario'] = 'recognition';
    await tester.pump(const Duration(milliseconds: 200));
    await binding.takeScreenshot('recognition-loading');
    api.answer.complete(http.Response.bytes(
        utf8.encode(jsonEncode({
          'status': 'ok',
          'run_id': 4,
          'fields': {
            'country': 'Бразилия',
            'title': 'Перископ Мармелада',
            'roaster': 'Submarine',
            'variety': ['Топазио', 'Катуаи'],
            'processing': ['Твист'],
            'weight_g': 200,
            'roast_level': 'filter',
            'sca': 86.5,
            'roast_date': '2026-11-03',
          }
        })),
        200));
    await tester.pumpAndSettle();
    expect(find.text(texts.packRecognitionReview), findsOneWidget);
    expect(find.textContaining('SCA 86.5'), findsNothing);
    expect(find.text('03.11.2026'), findsOneWidget);
    final sca = find.byKey(const ValueKey('sca'));
    final scaInput = tester.widget<InputDecorator>(find.descendant(
      of: sca,
      matching: find.byType(InputDecorator),
    ));
    expect(scaInput.decoration.enabledBorder?.borderSide.color,
        lightTheme.colorScheme.primary);
    expect(scaInput.decoration.hintText, isNull);
    await tester.ensureVisible(sca);
    await tester.pumpAndSettle();
    await binding.takeScreenshot('recognition-fields');
  });
}
