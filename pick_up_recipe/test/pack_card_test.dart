import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pick_up_recipe/l10n/app_localizations.dart';
import 'package:pick_up_recipe/src/features/packs/domain/models/pack_model.dart';
import 'package:pick_up_recipe/src/pages/packs_page.dart';
import 'package:pick_up_recipe/src/themes/app_theme.dart';

void main() {
  testWidgets('крупный текст помещается в узкой карточке пачки',
      (tester) async {
    final pack = PackData(
      packId: 1,
      userId: '1',
      packDate: '2026-11-17',
      packName: 'Бразилия · Перископ Мармелада',
      packDescriptors: const [],
      packCountry: 'Бразилия',
      packProcessingMethod: const [],
      packImage: '',
      packVariety: 'Катуаи',
      packScaScore: 86,
      isActive: false,
      roasterName: 'Submarine',
    );

    await tester.pumpWidget(MaterialApp(
      theme: darkTheme,
      locale: const Locale('ru'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Center(
          child: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: SizedBox(width: 328, child: PackCard(pack: pack)),
          ),
        ),
      ),
    ));

    final title = tester.widget<Text>(find.text(pack.packName));
    final subtitle = tester.widget<Text>(find.textContaining('Submarine · '));
    expect(title.style?.fontSize, darkTheme.textTheme.bodyLarge?.fontSize);
    expect(subtitle.style?.fontSize, darkTheme.textTheme.bodySmall?.fontSize);
    expect(tester.takeException(), isNull);
  });
}
