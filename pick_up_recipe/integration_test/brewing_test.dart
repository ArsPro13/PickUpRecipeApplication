import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:pick_up_recipe/config.dart';
import 'package:pick_up_recipe/core/api_client.dart';
import 'package:pick_up_recipe/l10n/app_localizations.dart';
import 'package:pick_up_recipe/main.dart' as app;
import 'package:pick_up_recipe/src/general_widgets/app_kit.dart';
import 'package:pick_up_recipe/src/general_widgets/recipe_deck.dart';
import 'package:pick_up_recipe/src/pages/auth_login_page.dart';
import 'package:pick_up_recipe/src/pages/auth_welcome_page.dart';
import 'package:pick_up_recipe/src/pages/brew_page.dart';
import 'package:pick_up_recipe/src/pages/rating_page.dart';
import 'package:pick_up_recipe/src/themes/app_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Verify the disposable database before the app can log in or record a brew.
Future<void> verifyFixture() async {
  expect(const bool.hasEnvironment('BASE_URL'), isTrue,
      reason: 'Pass the adb-reversed fixture URL using --dart-define=BASE_URL');
  final api = Uri.parse(Config.baseUrl);
  expect(api.scheme, 'http');
  expect(api.host, '127.0.0.1');
  expect(Config.packImageBaseUrl, Config.baseUrl);
  final response = await (http.Request('GET', api.resolve('/version'))
        ..followRedirects = false)
      .send()
      .timeout(const Duration(seconds: 10));
  expect(response.statusCode, 200);
  expect(
      jsonDecode(await response.stream.bytesToString())['version'], 'ui-test',
      reason: 'Start the disposable fixture with bash scripts/ui-api.sh up');
}

Future<void> waitFor(WidgetTester tester, Finder finder) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (finder.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(finder, findsWidgets);
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized()
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('sign in, repeat a recipe, finish the brew and open its rating',
      (tester) async {
    await verifyFixture();
    // Keep saved credentials, offline data and drafts of the normal debug app.
    SharedPreferences.setPrefix('ui-test.');
    await (await SharedPreferences.getInstance()).clear();
    await app.main();
    final welcome = find.byType(AuthWelcomePage);
    await waitFor(tester, welcome);
    final texts = AppLocalizations.of(tester.element(welcome));
    await tester.tap(find.text(texts.authSignIn));

    final login = find.byType(AuthLoginPage);
    await waitFor(tester, login);
    await binding.convertFlutterSurfaceToImage();
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    Future<void> capture(String screen, Finder page, Brightness theme) async {
      tester.platformDispatcher.platformBrightnessTestValue = theme;
      await tester.pump();
      await tester.pumpAndSettle(const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate, const Duration(seconds: 8));
      // Let the settled frame reach Android's ImageReader before the native capture.
      await tester.pump(const Duration(milliseconds: 100));
      expect(Theme.of(tester.element(page)).brightness, theme);
      await binding.takeScreenshot('$screen-${theme.name}');
    }

    await capture('login', login, Brightness.light);
    final fields = find.byType(EditableText);
    await tester.enterText(fields.at(0), Config.devLoginEmail);
    await tester.enterText(fields.at(1), Config.devLoginPassword);
    await tester.testTextInput.receiveAction(TextInputAction.go);

    final decks = find.byType(RecipeDeck);
    await waitFor(tester, decks);
    final deck = decks.first;
    await capture('recipes', deck, Brightness.light);
    await capture('recipes', deck, Brightness.dark);
    final repeat = find.bySemanticsLabel(texts.recipesBrewAgain).hitTestable();
    await tester.tap(repeat.first);

    final brew = find.byType(BrewPage);
    await waitFor(tester, brew);
    final recipe = tester.widget<BrewPage>(brew).recipe;
    expect(recipe.id, greaterThan(0));
    expect(recipe.steps, isNotEmpty);
    await capture('brew', brew, Brightness.dark);

    Finder button(String label) => find.widgetWithText(AppButton, label);
    final start = button(texts.brewGrindAndStart);
    final startedAt =
        DateTime.now().toUtc().subtract(const Duration(seconds: 1));
    await tester
        .tap(start.evaluate().isEmpty ? button(texts.brewStart) : start);
    await tester.pump();
    final rate = button(texts.brewRate);
    final advance = find.byWidgetPredicate(
        (widget) => widget is AppButton && widget.icon == AppIcons.uiForward);
    // Advance using the actual step actions, including steps normally timed in minutes.
    for (var i = 0; i <= recipe.steps.length && rate.evaluate().isEmpty; i++) {
      await waitFor(tester, advance);
      await tester.tap(advance);
      await tester.pump();
    }
    await waitFor(tester, rate);
    await tester.tap(rate);
    final rating = find.byType(RatingPage);
    await waitFor(tester, rating);
    await capture('rating', rating, Brightness.light);
    expect(tester.widget<RatingPage>(rating).recipe.id, recipe.id);

    // A cached/offline cup can reach the rating page too. Require the API write.
    final history = await GetIt.I<ApiClient>().get('/recipe/params', {
      'pack_id': recipe.packId.toString(),
      'all_versions': 'true',
    });
    expect(history.statusCode, 200);
    final rows = jsonDecode(utf8.decode(history.bodyBytes)) as List;
    final saved = rows.singleWhere((row) => row['id'] == recipe.id);
    expect(
        DateTime.parse(saved['last_brewed_at']).isBefore(startedAt), isFalse);
  });
}
