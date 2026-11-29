// Экран выбора рецепта: рецепты с прошлых пачек — стопками, как на вкладке.
//
// Раньше раздел «С прошлых пачек» стоял строками «зерно — 18 кликов · 2:15»,
// по одной на пачку. Просьба — видеть его так же, как вкладку «Рецепты», и
// так же листать вбок. Ломается это тихо тремя способами, и каждый закрыт
// тестом ниже: в раздел попадает не то (чужой прибор, своя пачка); на месте
// стопки стоит похожая копия без барабана; жест забирает прокрутка экрана,
// и карточка не листается.
//
// Здесь же — карточка «От обжарщика» (6 ноября 2026). Владелец прислал снимок:
// три плитки сбились в кучу, четвёртая с названием кофемолки стоит особняком,
// «Заварить · 3…» обрезано кнопкой «Править». Просьба: ровно, без подписи
// кофемолки, без обрезанного текста, правка — значком в правом верхнем углу.

import 'dart:convert';

import 'package:auto_route/auto_route.dart';
import 'package:encrypt_shared_preferences/provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:pick_up_recipe/core/api_client.dart';
import 'package:pick_up_recipe/l10n/app_localizations.dart';
import 'package:pick_up_recipe/prefs_key.dart';
import 'package:pick_up_recipe/routing/app_router.dart';
import 'package:pick_up_recipe/src/features/brew_methods/application/brew_methods_state.dart';
import 'package:pick_up_recipe/src/features/brew_methods/data_sources/remote/brew_method_service.dart';
import 'package:pick_up_recipe/src/features/brew_methods/domain/brew_method.dart';
import 'package:pick_up_recipe/src/features/grinders/application/grinder_state.dart';
import 'package:pick_up_recipe/src/features/grinders/data_sources/remote/grinder_service.dart';
import 'package:pick_up_recipe/src/features/grinders/domain/models/grinder_model.dart';
import 'package:pick_up_recipe/src/features/packs/domain/models/pack_model.dart';
import 'package:pick_up_recipe/src/features/recipes/application/state/recipes_list_state.dart';
import 'package:pick_up_recipe/src/features/recipes/data_sources/remote/recipe_service.dart';
import 'package:pick_up_recipe/src/features/recipes/domain/models/recipe_data_model.dart';
import 'package:pick_up_recipe/src/general_widgets/app_icon.dart';
import 'package:pick_up_recipe/src/general_widgets/app_kit.dart';
import 'package:pick_up_recipe/src/general_widgets/recipe_deck.dart';
import 'package:pick_up_recipe/src/pages/choosing_recipe_page.dart';
import 'package:pick_up_recipe/src/themes/app_icons.dart';
import 'package:pick_up_recipe/src/themes/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Роутер, который никуда не ведёт, а записывает, куда его просили.
class _RecordingRouter extends RootStackRouter {
  final List<PageRouteInfo> pushed = [];

  @override
  List<AutoRoute> get routes => const [];

  @override
  Future<T?> push<T extends Object?>(
    PageRouteInfo route, {
    OnNavigationFailure? onFailure,
  }) async {
    pushed.add(route);
    return null;
  }
}

/// Отдаёт пачки по идентификатору — ради имён в шапках стопок. Остальная сеть
/// отвечает пустотой: без кофемолки и справочника помола экран обходится.
class _PacksApiClient extends ApiClient {
  _PacksApiClient() : super(onAuthError: _nothing);

  static Future<void> _nothing() async {}

  static const _names = {1: 'Кения', 2: 'Эфиопия', 3: 'Колумбия'};

  @override
  Future<http.Response> getCached(
    String endpoint,
    Map<String, String> queryParams, {
    required String cacheKey,
  }) async {
    if (endpoint == '/auth/profile') return http.Response('{}', 200);

    final id = int.tryParse(queryParams['id'] ?? '');
    if (endpoint != '/packs' || id == null) return http.Response('[]', 200);

    return http.Response(
      jsonEncode({
        'id': id,
        'pack_country': '',
        'pack_date': '2026-09-01',
        'pack_descriptors': <String>[],
        'pack_image': '',
        'pack_name': _names[id],
        'pack_processing_method': <String>[],
        'pack_sca_score': 84,
        'pack_variety': '',
        'user_id': 1,
        'roaster_name': '',
      }),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
  }
}

/// История без сети: что положили, то и отдаёт — с теми же фильтрами пачки и
/// прибора, что у настоящего запроса.
class _StaticRecipeService extends RecipeService {
  _StaticRecipeService(this.stored, {this.base});

  final List<RecipeData> stored;
  final RecipeData? base;

  @override
  Future<RecipeData?> getBaseRecipe(String device) async =>
      base?.device == device ? base : null;

  @override
  Future<List<RecipeData>?> getByParams({
    int? packId,
    int? grinderId,
    int? grindStep,
    int? grindSubStep,
    String? device,
    String? startDate,
    String? endDate,
    int? offset,
    int? limit,
    String? sortBy,
    bool allVersions = false,
  }) async {
    return [
      for (final recipe in stored)
        if ((packId == null || recipe.packId == packId) &&
            (device == null || recipe.device == device))
          recipe,
    ];
  }
}

/// Два прибора: имя V60 нужно шапке стопки, аэропресс — чтобы было что
/// не пустить в раздел.
class _MethodsService extends BrewMethodService {
  @override
  Future<List<BrewMethod>> getMethods() async => const [
        BrewMethod(
            id: 1,
            slug: 'hario_v60',
            name: 'Hario V60',
            iconKey: 'v60',
            groupId: 1),
        BrewMethod(
            id: 2,
            slug: 'aeropress',
            name: 'Аэропресс',
            iconKey: 'aeropress',
            groupId: 2),
      ];

  @override
  Future<List<BrewMethodGroup>> getGroups() async => const [
        BrewMethodGroup(id: 1, slug: 'pourover', name: 'Пуровер', iconKey: ''),
        BrewMethodGroup(
            id: 2, slug: 'immersion', name: 'Иммерсия', iconKey: ''),
      ];
}

/// Comandante C40 — и своя кофемолка человека, и эталонная, чьими кликами
/// приложение пишет помол, пока своя не выбрана.
const Grinder _c40 = Grinder(
  id: 11,
  name: 'Comandante C40',
  kind: GrinderKind.manual,
  modes: [GrinderMode(mode: '22.0', microns: 910)],
);

/// Профиль с кофемолкой ([own]) или без неё.
class _Grinders implements GrinderService {
  const _Grinders({required this.own});

  final bool own;

  @override
  Future<List<Grinder>> getAllGrinders() async => [_c40];

  @override
  Future<List<UserGrinder>> getUserGrinders() async =>
      own ? const [UserGrinder(grinder: _c40, isPrimary: true)] : const [];

  @override
  Future<List<UserGrinder>> setUserGrinders(
    List<Grinder> grinders, {
    int? primaryGrinderId,
  }) =>
      getUserGrinders();
}

RecipeData _recipe({
  required int id,
  required int packId,
  required String date,
  String device = 'hario_v60',
  int grinderId = 0,
  String grindStep = '',
}) {
  return RecipeData(
    hasEstimation: true,
    id: id,
    device: device,
    date: date,
    packId: packId,
    grinderId: grinderId,
    grindStep: grindStep,
    grindSubStep: null,
    water: 250,
    time: 150,
    temperature: 93,
    load: 15,
    title: '',
    // Заметка у каждой версии своя: версии с одними числами и шагами — один
    // рецепт, и стопка склеивает их в одну карточку.
    notes: 'версия $id',
    grindDescriptor: '',
    agitationLevel: null,
    steps: const [],
  );
}

/// Две прошлые пачки под V60 — у одной две версии, у другой одна, — и всё,
/// чему в разделе стоять нельзя: та же пачка аэропрессом и справочный рецепт,
/// заваренный без пачки.
final _history = [
  _recipe(id: 21, packId: 2, date: '2026-10-20T08:00:00Z'),
  _recipe(id: 22, packId: 2, date: '2026-10-10T08:00:00Z'),
  _recipe(id: 31, packId: 3, date: '2026-10-15T08:00:00Z'),
  _recipe(id: 23, packId: 2, date: '2026-10-25T08:00:00Z', device: 'aeropress'),
  _recipe(id: 1, packId: 0, date: '2026-10-26T08:00:00Z'),
];

/// Рецепт под само это зерно: с ним наверху экрана стоит «От обжарщика».
final _own = _recipe(id: 11, packId: 1, date: '2026-10-27T08:00:00Z');

/// Он же, записанный кликами C40.
final _ownInClicks = _recipe(
  id: 12,
  packId: 1,
  date: '2026-10-27T08:00:00Z',
  grinderId: 11,
  grindStep: '22',
);

final _playButtons = find.byWidgetPredicate(
  (widget) => widget is AppIcon && widget.asset == AppIcons.uiPlay,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppLocalizations ru;

  setUpAll(() async {
    ru = await AppLocalizations.delegate.load(const Locale('ru'));
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await EncryptedSharedPreferences.initialize(prefsKey);
    await EncryptedSharedPreferences.getInstance().clear();

    await GetIt.instance.reset();
    GetIt.instance.registerSingleton<ApiClient>(_PacksApiClient());
  });

  /// Экран зерна «Кения» под V60. [own] — рецепты под само это зерно,
  /// [grinders] — профиль человека: с кофемолкой или без.
  Future<_RecordingRouter> pumpChoosing(
    WidgetTester tester, {
    List<RecipeData> own = const [],
    GrinderService? grinders,
    PackData? pack,
    RecipeData? base,
  }) async {
    // Выше телефона, чтобы обе стопки стояли на экране без прокрутки:
    // проверяется раздел, а не то, как до него долистать.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final router = _RecordingRouter();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          recipeServiceProvider.overrideWithValue(
              _StaticRecipeService([...own, ..._history], base: base)),
          brewMethodServiceProvider.overrideWithValue(_MethodsService()),
          if (grinders != null)
            grinderStateProvider.overrideWith(
                (ref) => GrinderStateNotifier(grinders)..loadUserGrinders()),
        ],
        child: MaterialApp(
          theme: lightTheme,
          locale: const Locale('ru'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => MediaQuery(
              // Движение выключено: иначе первая стопка один раз за прогон
              // сама показывает жест, и тесты начинают зависеть от порядка.
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: StackRouterScope(
                controller: router,
                stateHash: 0,
                child: ChoosingRecipePage(
                  packId: 1,
                  method: 'hario_v60',
                  methodName: 'Hario V60',
                  pack: pack,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    return router;
  }

  List<RecipeDeck> decks(WidgetTester tester) =>
      tester.widgetList<RecipeDeck>(find.byType(RecipeDeck)).toList();

  testWidgets('заголовки без пояснений, базовый рецепт открывается с пачкой',
      (tester) async {
    final pack = PackData(
      packId: 1,
      userId: '1',
      packDate: '2026-10-20',
      packName: 'Бразилия · Серрадо',
      packDescriptors: null,
      packCountry: 'Бразилия',
      packProcessingMethod: null,
      packImage: '',
      packVariety: '',
      packScaScore: 84,
      isActive: true,
    );
    final base = _recipe(id: 5, packId: 0, date: '2026-10-25T08:00:00Z');
    final router =
        await pumpChoosing(tester, own: [_own], pack: pack, base: base);

    expect(find.text('Hario V60'), findsOneWidget);
    expect(find.text(ru.chooseRoaster), findsOneWidget);
    expect(find.text(ru.chooseBase), findsOneWidget);
    for (final text in [
      pack.packName,
      'под это зерно',
      'из справочника',
      'зерно не учитывает',
    ]) {
      expect(find.text(text), findsNothing);
    }

    await tester.tap(find.text(ru.chooseMethodRecipe));
    await tester.pumpAndSettle();

    final args = router.pushed.single.args as BrewRouteArgs;
    expect(args.recipe, same(base));
    expect(args.pack, same(pack));
  });

  group('с прошлых пачек', () {
    testWidgets('стоят стопками вкладки «Рецепты», по стопке на пачку',
        (tester) async {
      await pumpChoosing(tester);

      expect(find.text(ru.chooseOtherPacks), findsOneWidget);
      // Две пачки под этот прибор, свежая сверху. Аэропресс той же пачки и
      // справочный рецепт без пачки сюда не попали.
      expect(decks(tester).map((deck) => deck.group.packId).toList(), [2, 3]);
      expect(decks(tester).first.group.versions, hasLength(2),
          reason: 'стопка несёт все версии пачки, а не одну свежую');
      // Шапка стопки называет зерно: без него две карточки с одинаковыми
      // числами не различить.
      expect(find.text('Эфиопия · Hario V60'), findsOneWidget);
      expect(find.text('Колумбия · Hario V60'), findsOneWidget);
    });

    testWidgets('стопка листается вбок прямо на этом экране', (tester) async {
      final router = await pumpChoosing(tester);
      final first = find.byType(RecipeDeck).first;

      // Смахиваем верхнюю карточку: наверх поднимается прошлая версия.
      await tester.drag(
        find.descendant(of: first, matching: find.text(ru.recipesCurrent)),
        const Offset(-150, 0),
      );
      await tester.pumpAndSettle();

      expect(router.pushed, isEmpty,
          reason: 'смахивание листает стопку, а не открывает рецепт');
      expect(
        find.descendant(
            of: first, matching: find.text(ru.recipesVersionOf(2, 2))),
        findsOneWidget,
      );

      // Заварить можно ровно ту версию, что сейчас сверху.
      await tester.tap(find.descendant(of: first, matching: _playButtons).last);
      await tester.pumpAndSettle();

      final route = router.pushed.single;
      expect(route.routeName, BrewRoute.name);
      expect((route.args as BrewRouteArgs).recipe.id, 22);
    });

    testWidgets('без рецепта под это зерно главная — свежая стопка',
        (tester) async {
      await pumpChoosing(tester);

      expect(find.text(ru.chooseRoaster), findsNothing);
      expect(decks(tester).map((deck) => deck.hero).toList(), [true, false]);
    });

    testWidgets('рецепт под это зерно есть — главный он, а не стопка',
        (tester) async {
      await pumpChoosing(tester, own: [_own]);

      expect(find.text(ru.chooseRoaster), findsOneWidget);
      expect(decks(tester).map((deck) => deck.hero).toList(), [false, false]);
    });
  });

  group('рецепт под это зерно', () {
    final tiles = find.byType(MetricTile);
    final brew = find.widgetWithText(AppButton, 'Заварить · 2:30');
    final edit = find.byKey(const ValueKey('choose-edit-roaster'));

    testWidgets('плитки стоят четырьмя равными колонками', (tester) async {
      await pumpChoosing(
        tester,
        own: [_ownInClicks],
        grinders: const _Grinders(own: true),
      );

      expect(tiles, findsNWidgets(4));
      final centers = [
        for (var index = 0; index < 4; index++)
          tester.getCenter(tiles.at(index)).dx,
      ];
      final gaps = [
        for (var index = 1; index < 4; index++)
          centers[index] - centers[index - 1],
      ];

      expect(gaps[1], moreOrLessEquals(gaps[0], epsilon: 0.5));
      expect(gaps[2], moreOrLessEquals(gaps[0], epsilon: 0.5),
          reason: 'подпись под плиткой не должна сдвигать её с места в ряду');
      // Ряд стоит по центру карточки: поля слева и справа от него равны.
      final row =
          tester.getRect(find.byKey(const ValueKey('choose-roaster-tiles')));
      expect(centers.first - row.left,
          moreOrLessEquals(row.right - centers.last, epsilon: 0.5));
    });

    testWidgets('своя кофемолка под кликами не подписана', (tester) async {
      await pumpChoosing(
        tester,
        own: [_ownInClicks],
        grinders: const _Grinders(own: true),
      );

      expect(find.text('22 клика'), findsOneWidget);
      expect(find.text('Comandante C40'), findsNothing,
          reason: 'владелец: «не надо подписывать кофемолку»');
    });

    testWidgets('без своей кофемолки клики подписаны эталонной',
        (tester) async {
      await pumpChoosing(
        tester,
        own: [_ownInClicks],
        grinders: const _Grinders(own: false),
      );

      // Клики тогда чужие, и молчать об этом нельзя: человек выставит их на
      // своей кофемолке и получит другой помол.
      expect(find.text('22 клика'), findsOneWidget);
      expect(find.text('Comandante C40'), findsOneWidget);
    });

    testWidgets('«Заварить» — во всю ширину, с длительностью целиком',
        (tester) async {
      await pumpChoosing(tester, own: [_own]);

      expect(brew, findsOneWidget);
      expect(find.text('Править'), findsNothing,
          reason: 'кнопка «Править» отнимала место у «Заварить · 2:30»');
      final row =
          tester.getRect(find.byKey(const ValueKey('choose-roaster-tiles')));
      expect(
          tester.getSize(brew).width, moreOrLessEquals(row.width, epsilon: 1));
    });

    testWidgets('узкий экран и крупный шрифт разметку не ломают',
        (tester) async {
      // Телефон владельца: узкий экран и шрифт крупнее обычного.
      tester.view.physicalSize = const Size(360, 1600);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            recipeServiceProvider
                .overrideWithValue(_StaticRecipeService([_own])),
            brewMethodServiceProvider.overrideWithValue(_MethodsService()),
          ],
          child: MaterialApp(
            theme: lightTheme,
            locale: const Locale('ru'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: StackRouterScope(
              controller: _RecordingRouter(),
              stateHash: 0,
              child: const ChoosingRecipePage(
                packId: 1,
                method: 'hario_v60',
                methodName: 'Hario V60',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull,
          reason: 'заголовок раздела с кнопкой правки не должен вылезать за '
              'экран');
      expect(tiles, findsNWidgets(4));
      expect(edit, findsOneWidget);
      expect(tester.getRect(find.text(ru.chooseRoaster)).right,
          lessThanOrEqualTo(tester.getRect(edit).left));
    });

    testWidgets('правка — значком над правым углом карточки', (tester) async {
      final router = await pumpChoosing(tester, own: [_own]);

      expect(edit, findsOneWidget);
      final row =
          tester.getRect(find.byKey(const ValueKey('choose-roaster-tiles')));
      final icon = tester.getRect(edit);
      expect(icon.center.dy, lessThan(row.top),
          reason: 'значок стоит над карточкой, а не в ряду с плитками');
      expect(icon.center.dx, greaterThan(tester.getCenter(tiles.at(3)).dx),
          reason: 'и над её правым углом');

      await tester.tap(edit);
      await tester.pumpAndSettle();

      final route = router.pushed.single;
      expect(route.routeName, RecipeBuilderRoute.name);
      expect((route.args as RecipeBuilderRouteArgs).recipe.id, 11);
    });

    testWidgets('«Заварить» ведёт на заваривание этого рецепта',
        (tester) async {
      final router = await pumpChoosing(tester, own: [_own]);

      await tester.tap(brew);
      await tester.pumpAndSettle();

      final route = router.pushed.single;
      expect(route.routeName, BrewRoute.name);
      expect((route.args as BrewRouteArgs).recipe.id, 11);
    });
  });
}
