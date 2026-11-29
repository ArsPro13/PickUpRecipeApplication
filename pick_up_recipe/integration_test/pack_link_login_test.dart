import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pick_up_recipe/config.dart';
import 'package:pick_up_recipe/l10n/app_localizations.dart';
import 'package:pick_up_recipe/main.dart' as app;
import 'package:pick_up_recipe/src/pages/auth_welcome_page.dart';
import 'package:pick_up_recipe/src/pages/coffee_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'brewing_test.dart' show verifyFixture, waitFor;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('signing in resumes the link printed on the pack',
      (tester) async {
    await verifyFixture();
    SharedPreferences.setPrefix('ui-test.link.');
    await (await SharedPreferences.getInstance()).clear();
    const code = 'DEME-TH23-4P';
    tester.platformDispatcher.defaultRouteNameTestValue = '/r/$code';
    addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    await app.main();

    final welcome = find.byType(AuthWelcomePage);
    await waitFor(tester, welcome);
    final texts = AppLocalizations.of(tester.element(welcome));
    await tester.tap(find.text(texts.authSignIn));
    final fields = find.byType(EditableText);
    await waitFor(tester, fields);
    await tester.enterText(fields.at(0), Config.devLoginEmail);
    await tester.enterText(fields.at(1), Config.devLoginPassword);
    await tester.testTextInput.receiveAction(TextInputAction.go);

    final coffee = find.byType(CoffeePage);
    await waitFor(tester, coffee);
    expect(tester.widget<CoffeePage>(coffee).packCode, code);
    await waitFor(tester, find.text('Эфиопия Иргачеффе'));
  });
}
