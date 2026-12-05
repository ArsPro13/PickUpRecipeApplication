import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pick_up_recipe/l10n/app_localizations.dart';
import 'package:pick_up_recipe/src/features/packs/domain/models/pack_model.dart';
import 'package:pick_up_recipe/src/general_widgets/app_icon.dart';
import 'package:pick_up_recipe/src/pages/packs_page.dart';
import 'package:pick_up_recipe/src/themes/app_icons.dart';
import 'package:pick_up_recipe/src/themes/app_theme.dart';

void main() {
  testWidgets('узкая карточка показывает три строки и открывается по касанию',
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

    var opened = false;
    await tester.pumpWidget(MaterialApp(
      theme: darkTheme,
      locale: const Locale('ru'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Center(
          child: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: SizedBox(
              width: 328,
              child: PackCard(pack: pack, onTap: () => opened = true),
            ),
          ),
        ),
      ),
    ));

    final title = find.text('Бразилия');
    final origin = find.text('Перископ Мармелада');
    final producer = find.text('Submarine');
    final arrow = find.byWidgetPredicate(
      (widget) => widget is AppIcon && widget.asset == AppIcons.uiForward,
    );
    expect(tester.widget<Text>(title).style?.fontWeight, FontWeight.w700);
    expect(find.byType(Text), findsNWidgets(3));
    expect(tester.getTopLeft(title).dy, lessThan(tester.getTopLeft(origin).dy));
    expect(
      tester.getTopLeft(origin).dy,
      lessThan(tester.getTopLeft(producer).dy),
    );
    expect(
        tester.getTopLeft(arrow).dx, greaterThan(tester.getTopLeft(title).dx));
    expect(tester.takeException(), isNull);
    await tester.tap(arrow);
    expect(opened, isTrue);
  });
}
