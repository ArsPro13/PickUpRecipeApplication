// Правка рецепта прямо со вкладки «Рецепты».
//
// До этой кнопки конструктор открывался только с экрана заваривания: чтобы
// подвинуть помол, надо было сделать вид, что собираешься варить. Кнопка на
// карточке ломается тихо тремя способами, и каждый закрыт тестом ниже:
// её ставят только верхней карточке стопки; она уводит в конструктор с чужим
// рецептом (стопка листается, а виджет держит первую версию); нажатие на неё
// заодно пускает таймер, потому что тап проваливается в карточку под кнопкой.

import 'dart:convert';
import 'dart:ui' as ui;

import 'package:auto_route/auto_route.dart';
import 'package:encrypt_shared_preferences/provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
import 'package:pick_up_recipe/src/features/recipes/application/state/recipes_list_state.dart';
import 'package:pick_up_recipe/src/features/recipes/data_sources/remote/recipe_service.dart';
import 'package:pick_up_recipe/src/features/recipes/domain/models/recipe_data_model.dart';
import 'package:pick_up_recipe/src/general_widgets/app_icon.dart';
import 'package:pick_up_recipe/src/general_widgets/recipe_deck.dart';
import 'package:pick_up_recipe/src/pages/recipes_page.dart';
import 'package:pick_up_recipe/src/themes/app_icons.dart';
import 'package:pick_up_recipe/src/themes/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Роутер, который никуда не ведёт, а записывает, куда его просили.
///
/// Проверять переход по появлению экрана конструктора нельзя: он поднял бы
/// половину приложения вместе с сетью, а вопрос тут не «нарисовался ли экран»,
/// а «какой рецепт на него уехал».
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

/// История завариваний без сети: что положили, то и отдаёт.
class _StaticRecipeService extends RecipeService {
  _StaticRecipeService(this.stored);

  final List<RecipeData> stored;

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
    return stored;
  }
}

/// Справочник приборов пустой: имя метода экран возьмёт из slug.
class _EmptyMethodService extends BrewMethodService {
  @override
  Future<List<BrewMethod>> getMethods() async => const [];

  @override
  Future<List<BrewMethodGroup>> getGroups() async => const [];
}

/// Справочник с одним френч-прессом из семьи иммерсии — той, что до
/// 15.11.2026 красила значок в шапке стопки в зелёный.
class _ImmersionMethodService extends BrewMethodService {
  _ImmersionMethodService({this.name = 'Френч-пресс'});

  final String name;

  @override
  Future<List<BrewMethod>> getMethods() async => [
        BrewMethod(
          id: 5,
          slug: 'french_press',
          name: name,
          iconKey: 'french_press',
          groupId: 2,
        ),
      ];

  @override
  Future<List<BrewMethodGroup>> getGroups() async => const [
        BrewMethodGroup(
          id: 2,
          slug: 'immersion',
          name: 'Иммерсия',
          iconKey: 'french_press',
        ),
      ];
}

/// Полка пачек пуста: карточке хватает рецепта, пачка ей только фото.
class _SilentApiClient extends ApiClient {
  _SilentApiClient() : super(onAuthError: _nothing);

  static Future<void> _nothing() async {}

  Map<String, Object>? pack;

  @override
  Future<http.Response> getCached(
    String endpoint,
    Map<String, String> queryParams, {
    required String cacheKey,
  }) async {
    final fixture = pack;
    if (endpoint == '/packs' &&
        fixture != null &&
        queryParams['id'] == '${fixture['id']}') {
      return http.Response(
        jsonEncode(fixture),
        200,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );
    }
    return http.Response('[]', 200);
  }
}

RecipeData _recipe({
  required int id,
  required String date,
  required double load,
  bool rated = true,
  String device = 'hario_v60',
}) {
  return RecipeData(
    hasEstimation: rated,
    id: id,
    device: device,
    date: date,
    packId: 7,
    grinderId: 1,
    grindStep: '18',
    grindSubStep: null,
    water: 250,
    time: 150,
    temperature: 93,
    load: load,
    title: '',
    notes: '',
    grindDescriptor: '',
    agitationLevel: null,
    steps: const [],
  );
}

/// Одна стопка из трёх версий: под верхней карточкой видно ещё две.
final _versions = [
  _recipe(id: 301, date: '2026-09-09T10:00:00Z', load: 15),
  _recipe(id: 302, date: '2026-09-08T10:00:00Z', load: 16),
  _recipe(id: 303, date: '2026-09-07T10:00:00Z', load: 17),
];

/// Кружки правки в порядке дерева: верхняя карточка стопки — последняя.
final _editButtons = find.byWidgetPredicate(
  (widget) => widget is AppIcon && widget.asset == AppIcons.uiEdit,
);

final _playButtons = find.byWidgetPredicate(
  (widget) => widget is AppIcon && widget.asset == AppIcons.uiPlay,
);

/// Кружок со звездой. Его на карточке быть не должно: владелец читал его
/// как «добавить в избранное» и попросил убрать.
final _starButtons = find.byWidgetPredicate(
  (widget) => widget is AppIcon && widget.asset == AppIcons.uiStar,
);

/// Во сколько раз снимок экрана плотнее логических точек — как у телефона.
const double _ratio = 3;

/// Снимок того, что нарисовано вокруг [target]: цвет точки по её месту на
/// экране.
///
/// Снимается ближайший слой над [target] — тот же приём, которым
/// `matchesGoldenFile` берёт картинку для сравнения.
Future<Color Function(Offset)> _screenshot(
  WidgetTester tester,
  Finder target,
) async {
  var boundary = tester.renderObject(target);
  while (!boundary.isRepaintBoundary) {
    boundary = boundary.parent!;
  }
  final box = boundary as RenderBox;
  final origin = box.localToGlobal(Offset.zero);
  final layer = box.debugLayer! as OffsetLayer;

  final image = (await tester.runAsync(
    () => layer.toImage(box.paintBounds, pixelRatio: _ratio),
  ))!;
  final bytes = (await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
  ))!;
  final width = image.width;
  image.dispose();

  return (global) {
    final at = (global - origin) * _ratio;
    final i = (at.dy.floor() * width + at.dx.floor()) * 4;
    return Color.fromARGB(
      bytes.getUint8(i + 3),
      bytes.getUint8(i),
      bytes.getUint8(i + 1),
      bytes.getUint8(i + 2),
    );
  };
}

/// Та же краска, а не похожая: непрозрачная и с разницей не больше трёх
/// ступеней из 255 в каждом канале.
bool _sameInk(Color dot, Color ink) {
  const step = 3 / 255;
  return dot.a > 0.99 &&
      (dot.r - ink.r).abs() <= step &&
      (dot.g - ink.g).abs() <= step &&
      (dot.b - ink.b).abs() <= step;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppLocalizations ru;
  late _SilentApiClient api;

  setUpAll(() async {
    ru = await AppLocalizations.delegate.load(const Locale('ru'));
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await EncryptedSharedPreferences.initialize(prefsKey);
    await EncryptedSharedPreferences.getInstance().clear();

    await GetIt.instance.reset();
    api = _SilentApiClient();
    GetIt.instance.registerSingleton<ApiClient>(api);
  });

  /// [versions] — что отдаст история. Умолчание: стопка из трёх оценённых
  /// версий, на которой проверяется сам барабан.
  Future<_RecordingRouter> pumpRecipes(
    WidgetTester tester, {
    List<RecipeData>? versions,
    BrewMethodService? methods,
    Map<String, Object>? pack,
  }) async {
    api.pack = pack;
    final router = _RecordingRouter();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          recipeServiceProvider
              .overrideWithValue(_StaticRecipeService(versions ?? _versions)),
          brewMethodServiceProvider
              .overrideWithValue(methods ?? _EmptyMethodService()),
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
                child: const RecipesPage(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    return router;
  }

  testWidgets('кнопки рецепта доступны на узком экране с крупным текстом',
      (tester) async {
    tester.view.physicalSize = const Size(320, 780);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.15;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final router = await pumpRecipes(tester);
    expect(tester.takeException(), isNull);
    await tester.tap(_playButtons.last);
    expect(router.pushed.single.routeName, BrewRoute.name);
  });

  testWidgets('длинные названия в шапке обрезаются, под стопкой только точки',
      (tester) async {
    tester.view.physicalSize = const Size(800, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const farm = 'сан педро с длинным названием фермы в регионе альта верапас';
    const name = 'Гватемала · $farm';
    const method = 'Френч-пресс с длинным названием прибора для '
        'заваривания кофе дома и в путешествии';
    await pumpRecipes(
      tester,
      pack: const {
        'id': 7,
        'user_id': 1,
        'pack_name': name,
        'pack_country': 'Гватемала',
        'pack_date': '2026-09-01',
        'pack_descriptors': <String>[],
        'pack_processing_method': <String>[],
        'pack_image': '',
        'pack_variety': '',
        'pack_sca_score': 84,
        'roaster_name': 'Tasty Coffee',
      },
      methods: _ImmersionMethodService(name: method),
      versions: [
        for (var index = 1; index <= 3; index++)
          _recipe(
            id: index,
            date: '2026-09-0${index}T10:00:00Z',
            load: 15 + index.toDouble(),
            device: 'french_press',
          ),
      ],
    );

    final coffee = find.text('Гватемала $farm');
    final device = find.text(method);
    expect(tester.getBottomLeft(coffee).dy,
        lessThanOrEqualTo(tester.getTopLeft(device).dy));
    for (final label in [coffee, device]) {
      final text = tester.widget<Text>(label);
      expect(text.maxLines, 1);
      expect(text.overflow, TextOverflow.ellipsis);
      expect(tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
          isTrue);
    }
    expect(find.textContaining('Tasty Coffee'), findsNothing);
    expect(find.textContaining(ru.recipesVersionsCount(3)), findsNothing);
    const date = '2026-09-03T10:00:00Z';
    expect(find.text(formatRecipeDate(ru, date)), findsNothing);
    expect(find.text(formatRecipeStamp(ru, date)), findsOneWidget);
    expect(find.textContaining(ru.recipesNow), findsNothing);
    expect(find.bySemanticsLabel(ru.recipesVersionOf(1, 3)), findsOneWidget);
  });

  /// Аргументы последнего перехода в конструктор.
  RecipeBuilderRouteArgs builderArgs(_RecordingRouter router) {
    final route = router.pushed.last;
    expect(route.routeName, RecipeBuilderRoute.name);

    return route.args as RecipeBuilderRouteArgs;
  }

  group('стопка версий', () {
    testWidgets('уход с экрана без свайпа не роняет стопку', (tester) async {
      await pumpRecipes(tester);

      // Стопку не листали и подсказку ей не показывали, так что контроллер
      // полёта никому не понадобился. Ленивый `late final` заводил бы его
      // прямо в `dispose` — на уже отсоединённом элементе, которому неоткуда
      // взять `TickerMode`, — и первый же уход с экрана падал в отладке.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    /// Перечитывает список так же, как это делает экран после заваривания.
    Future<void> reload(WidgetTester tester) async {
      final container = ProviderScope.containerOf(
        tester.element(find.byType(RecipesPage)),
      );
      await container.read(recipesListProvider.notifier).load();
      await tester.pumpAndSettle();
    }

    testWidgets(
        'повторили прошлую версию — стопки поменялись местами, и соседняя '
        'не упала', (tester) async {
      // Сверху стопка из одной версии, под ней — из двух.
      final other = _recipe(
        id: 401,
        date: '2026-09-09T10:00:00Z',
        load: 15,
        device: 'aeropress',
      );
      final current = _recipe(id: 402, date: '2026-09-08T10:00:00Z', load: 16);
      final past = _recipe(id: 403, date: '2026-09-07T10:00:00Z', load: 17);
      final router =
          await pumpRecipes(tester, versions: [other, current, past]);

      // Нижнюю стопку докрутили до прошлой версии…
      await tester.drag(_editButtons.last, const Offset(-150, 0));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('версия 2 из 2'), findsOneWidget);

      // …и заварили по ней ещё раз: новой карточки нет, зато у версии
      // свежая дата — и её стопка встаёт первой.
      past.lastBrewedAt = '2026-09-10T08:00:00Z';
      await reload(tester);

      // Раньше положение барабана оставалось на втором месте списка и
      // доставалось стопке из одной версии: `versions[1]` у неё нет, и на
      // месте карточки человек видел красную плашку с RangeError.
      expect(tester.takeException(), isNull);

      // Сверху — то, что только что варили, а не соседняя версия.
      expect(find.bySemanticsLabel('версия 2 из 2'), findsNothing);

      // Кружки правки в порядке дерева: край первой стопки, её верхняя
      // карточка, потом единственная карточка второй.
      expect(_editButtons, findsNWidgets(3));
      await tester.tap(_editButtons.at(1));
      await tester.pumpAndSettle();
      expect(builderArgs(router).recipe.id, 403);

      await tester.tap(_editButtons.at(2));
      await tester.pumpAndSettle();
      expect(builderArgs(router).recipe.id, 401);
    });

    testWidgets('версий стало меньше — барабан возвращается к первой',
        (tester) async {
      final stored = [..._versions];
      final router = await pumpRecipes(tester, versions: stored);

      // Докрутили до третьей версии.
      await tester.drag(_editButtons.last, const Offset(-150, 0));
      await tester.pumpAndSettle();
      await tester.drag(_editButtons.last, const Offset(-150, 0));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('версия 3 из 3'), findsOneWidget);

      // Третьей версии больше нет: её удалили или она склеилась с соседней.
      stored.removeLast();
      await reload(tester);

      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel('версия 3 из 3'), findsNothing);

      await tester.tap(_editButtons.last);
      await tester.pumpAndSettle();
      expect(builderArgs(router).recipe.id, 301);
    });

    testWidgets(
        'заварили по соседней версии — наверх встаёт она, хотя порядок тот же',
        (tester) async {
      final current = _recipe(id: 501, date: '2026-09-09T10:00:00Z', load: 15);
      final past = _recipe(id: 502, date: '2026-09-08T10:00:00Z', load: 16);
      final router = await pumpRecipes(tester, versions: [current, past]);

      await tester.drag(_editButtons.last, const Offset(-150, 0));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('версия 2 из 2'), findsOneWidget);

      // Прошлую версию пересчитали на объём текущей и заварили: новой
      // карточки нет, отметка досталась текущей. Версии лежат как лежали,
      // но сверху человек ждёт ту, по которой только что варил.
      current.lastBrewedAt = '2026-09-10T08:00:00Z';
      await reload(tester);

      expect(find.bySemanticsLabel('версия 2 из 2'), findsNothing);

      await tester.tap(_editButtons.last);
      await tester.pumpAndSettle();
      expect(builderArgs(router).recipe.id, 501);
    });

    testWidgets('список перечитали без перемен — барабан остаётся на месте',
        (tester) async {
      await pumpRecipes(tester);

      await tester.drag(_editButtons.last, const Offset(-150, 0));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('версия 2 из 3'), findsOneWidget);

      // Потянули список вниз: версии те же и лежат так же.
      await reload(tester);

      expect(find.bySemanticsLabel('версия 2 из 3'), findsOneWidget,
          reason: 'перечитывание не должно сбивать то, что человек листал');
    });
  });

  group('правка рецепта с экрана «Рецепты»', () {
    testWidgets(
        'кружок правки есть у каждой карточки стопки, а не только у верхней',
        (tester) async {
      await pumpRecipes(tester);

      // Три версии — три карточки на экране: верхняя и два края под ней.
      expect(_playButtons, findsNWidgets(3));
      expect(
        _editButtons,
        findsNWidgets(3),
        reason: 'правка появилась не на всех карточках, которые видно',
      );
    });

    testWidgets('у кружка есть подпись для голосового помощника',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpRecipes(tester);

      expect(find.bySemanticsLabel('Править рецепт'), findsWidgets);

      handle.dispose();
    });

    testWidgets('нажатие уводит в конструктор с рецептом своей карточки',
        (tester) async {
      final router = await pumpRecipes(tester);

      await tester.tap(_editButtons.last);
      await tester.pumpAndSettle();

      expect(router.pushed, hasLength(1));
      expect(builderArgs(router).recipe.id, 301,
          reason: 'сверху лежит свежая версия');
    });

    testWidgets('пролистанная стопка отдаёт в конструктор новую верхнюю версию',
        (tester) async {
      final router = await pumpRecipes(tester);

      // Смахиваем верхнюю карточку: наверх поднимается вторая версия.
      await tester.drag(_editButtons.last, const Offset(-150, 0));
      await tester.pumpAndSettle();

      expect(
        router.pushed,
        isEmpty,
        reason: 'кружок перехватил жест, которым листается стопка',
      );
      expect(find.bySemanticsLabel('версия 2 из 3'), findsOneWidget);

      await tester.tap(_editButtons.last);
      await tester.pumpAndSettle();

      expect(builderArgs(router).recipe.id, 302,
          reason: 'кнопка уводит с рецептом той карточки, на которой стоит');
    });

    testWidgets('кружок правки не мельче соседнего повтора', (tester) async {
      await pumpRecipes(tester);

      // Правка тише повтора по весу, но не по размеру: цель меньше соседней
      // палец находит хуже, чем её сосед, и промах уводит заваривать.
      Size circle(Finder icon) => tester.getSize(
            find.ancestor(of: icon, matching: find.byType(Container)).first,
          );

      final edit = circle(_editButtons.last);
      final play = circle(_playButtons.last);

      expect(edit.width, greaterThanOrEqualTo(play.width));
      expect(edit.height, greaterThanOrEqualTo(play.height));
    });

    testWidgets('нажатие на кружок не запускает заваривание', (tester) async {
      final router = await pumpRecipes(tester);

      await tester.tap(_editButtons.last);
      await tester.pumpAndSettle();

      // Ни таймера, ни экрана заваривания: тап не провалился ни в карточку
      // под кнопкой, ни в соседний кружок повтора.
      expect(
        router.pushed.where((route) => route.routeName == BrewRoute.name),
        isEmpty,
      );
      expect(router.pushed.single.routeName, RecipeBuilderRoute.name);
    });
  });

  group('неоценённая чашка', () {
    testWidgets('оценённая версия не помечена', (tester) async {
      await pumpRecipes(tester);

      expect(find.text(ru.recipesNotRated), findsNothing);
      expect(_starButtons, findsNothing);
    });

    testWidgets('неоценённая помечена словом, а кружка со звездой нет',
        (tester) async {
      // Верхняя карточка стопки — самая свежая версия: её и не оценили.
      await pumpRecipes(tester, versions: [
        _recipe(id: 301, date: '2026-09-09T10:00:00Z', load: 15, rated: false),
        _recipe(id: 302, date: '2026-09-08T10:00:00Z', load: 16),
        _recipe(id: 303, date: '2026-09-07T10:00:00Z', load: 17),
      ]);

      expect(find.text(ru.recipesNotRated), findsOneWidget);
      expect(_starButtons, findsNothing,
          reason: 'звезду читали как «в избранное» — её убрали');
    });

    testWidgets('нажатие на «Не оценено» ведёт на оценку именно этой версии',
        (tester) async {
      final router = await pumpRecipes(tester, versions: [
        _recipe(id: 301, date: '2026-09-09T10:00:00Z', load: 15, rated: false),
        _recipe(id: 302, date: '2026-09-08T10:00:00Z', load: 16),
      ]);

      await tester.tap(find.text(ru.recipesNotRated));
      await tester.pumpAndSettle();

      final route = router.pushed.last;
      expect(route.routeName, RatingRoute.name);
      expect((route.args as RatingRouteArgs).recipe.id, 301);
    });

    // Владелец прислал снимок: справа рамка скруглена, а в левых углах её
    // нет. Рамка рисовалась под содержимым, и фото пачки — прямоугольник —
    // ложилось на её скругление. Устройство виджетов тут ничего не докажет,
    // поэтому проверяется то, что видит глаз, — точки снимка экрана.
    testWidgets('рамка цела во всех четырёх углах — фото её не накрывает',
        (tester) async {
      await pumpRecipes(tester, versions: [
        _recipe(id: 301, date: '2026-09-09T10:00:00Z', load: 15, rated: false),
        _recipe(id: 302, date: '2026-09-08T10:00:00Z', load: 16),
      ]);

      final card = find
          .ancestor(of: _editButtons.last, matching: find.byType(Material))
          .first;
      final rect = tester.getRect(card);
      final pixel = await _screenshot(tester, card);
      final ink = lightTheme.colorScheme.primary;

      // От вершины угла по диагонали внутрь, на восемь точек: скругление
      // рамки при любом радиусе карточки лежит на этом пути, а фото и кнопки
      // начинаются дальше.
      int borderDots(Offset corner, Offset inward) {
        var dots = 0;
        for (var step = 0; step < 8 * _ratio; step++) {
          if (_sameInk(pixel(corner + inward * ((step + 0.5) / _ratio)), ink)) {
            dots++;
          }
        }
        return dots;
      }

      expect(
          borderDots(rect.topLeft, const Offset(1, 1)), greaterThanOrEqualTo(2),
          reason: 'левый верхний угол: рамку накрыло фото');
      expect(borderDots(rect.bottomLeft, const Offset(1, -1)),
          greaterThanOrEqualTo(2),
          reason: 'левый нижний угол: рамку накрыло фото');
      // Справа рамку не теряли и до правки: эти два угла показывают, что
      // проба рамку вообще видит.
      expect(borderDots(rect.topRight, const Offset(-1, 1)),
          greaterThanOrEqualTo(2));
      expect(borderDots(rect.bottomRight, const Offset(-1, -1)),
          greaterThanOrEqualTo(2));
    });
  });

  group('подписи карточки', () {
    testWidgets('версия подписана «текущая» и «прошлая»', (tester) async {
      await pumpRecipes(tester);

      // Сверху — текущая, под ней край прошлой.
      expect(find.text(ru.recipesCurrent), findsOneWidget);
      expect(find.text(ru.recipesPastVersion), findsWidgets);
      expect(ru.recipesCurrent, 'текущая');
      expect(ru.recipesPastVersion, 'прошлая');
    });

    testWidgets('на снимке кроме даты стоит и время', (tester) async {
      await pumpRecipes(tester);

      // Время местное: сервер отдаёт UTC, а на карточке — часы телефона.
      final local = DateTime.parse('2026-09-09T10:00:00Z').toLocal();
      final time = '${local.hour.toString().padLeft(2, '0')}:'
          '${local.minute.toString().padLeft(2, '0')}';

      expect(find.textContaining(time), findsWidgets);
    });
  });

  group('значок прибора в шапке стопки', () {
    testWidgets('в цвет приложения, даже у иммерсии', (tester) async {
      await pumpRecipes(
        tester,
        versions: [
          _recipe(
            id: 501,
            date: '2026-11-14T10:00:00Z',
            load: 30,
            device: 'french_press',
          ),
        ],
        methods: _ImmersionMethodService(),
      );

      // Справочник семей грузит корень приложения, а не вкладка, — здесь его
      // поднимаем так же, как это делает RootScreen.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(RecipesPage)),
      );
      await container.read(brewMethodsProvider.notifier).load();
      await tester.pumpAndSettle();
      expect(
        container.read(brewMethodsProvider).grouped.single.slug,
        'immersion',
        reason: 'без семьи тест не проверил бы ничего',
      );

      // Владелец, 15.11.2026: «цвета иконок на главной сделай в цвет
      // приложения, а не какие-то зелёные».
      final icon = tester.widget<AppIcon>(find.byWidgetPredicate(
        (widget) =>
            widget is AppIcon && widget.asset == AppIcons.methodFrenchPress,
      ));
      expect(icon.color, lightTheme.colorScheme.primary);
    });
  });

  group('заварить снова', () {
    testWidgets('кружок повтора ведёт к помолу, а не сразу в таймер',
        (tester) async {
      final router = await pumpRecipes(tester);

      await tester.tap(_playButtons.last);
      await tester.pumpAndSettle();

      final route = router.pushed.single;
      expect(route.routeName, BrewRoute.name);
      expect((route.args as BrewRouteArgs).autoStart, isFalse,
          reason: 'сначала смолоть, потом «Смолол, начинаем»');
    });
  });

  group('чем подписан фон', () {
    test('на светлом — тёмная подпись, на тёмном — белая', () {
      expect(captionInk(1), isNot(Colors.white));
      expect(captionInk(0.6), isNot(Colors.white));
      expect(captionInk(0), Colors.white);
      expect(captionInk(0.05), Colors.white);
    });

    test('заливка светлой обжарки — светлая, тёмной — тёмная', () {
      // Песочная заливка светлой обжарки и есть «белое», на котором белая
      // дата не читалась.
      expect(captionInk(roastFillLuminance('light')), isNot(Colors.white));
      expect(captionInk(roastFillLuminance('dark')), Colors.white);
    });
  });
}
