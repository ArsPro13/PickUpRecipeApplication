// Страница кофе — то, куда ведёт код с упаковки.
//
// Открывается двумя путями: по коду (диплинк и ручной ввод) и по пачке из
// списка. Оба приводят к одному экрану — страница кофе одна, «кофе без
// рецептов» отдельным экраном не делается.
//
// Способы заваривания лежат прямо здесь, а не за кнопкой «Выбрать метод».
// Кнопка имела смысл, пока сверху стояло фото пачки и занимало пол-экрана;
// фотографии нет, и единственным содержимым страницы оказывались три
// дескриптора и кнопка — то есть лишний шаг ради пустоты.
//
// Но развёрнутыми все группы держать тоже нельзя: приборов семьдесят один,
// и до нижних групп человек пролистывал экран пять раз. Группы свёрнуты,
// открывается та, которую попросили. Свёрнутая строка при этом не немая —
// она говорит, сколько внутри приборов и есть ли среди них готовый рецепт
// обжарщика: иначе выбирать, какую открыть, пришлось бы наугад.
//
// Над группами — поиск прибора, тот же нестрогий, что у кофемолок: свой
// прибор человек знает по имени, и открывать группы наугад, чтобы его найти,
// незачем.
//
// Ещё выше — прошлые рецепты этого зерна. Ровно теми же стопками версий, что
// на вкладке «Рецепты»: владелец попросил, выбрав зерно, видеть прошлые
// рецепты «так же, как на вкладке с рецептами, в том же виде».

import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../l10n/app_localizations.dart';
import '../../routing/app_router.dart';
import '../features/codes/application/coffee_state.dart';
import '../features/codes/domain/pack_code.dart';
import '../features/grinders/domain/grinder_search.dart';
import '../features/recipes/domain/models/step_type_model.dart';
import '../features/packs/domain/models/pack_model.dart';
import '../features/recipes/application/last_brew_cache.dart';
import '../features/recipes/application/state/recipes_list_state.dart';
import '../general_widgets/app_icon.dart';
import '../general_widgets/app_kit.dart';
import '../general_widgets/app_layout.dart';
import '../general_widgets/descriptor_chip.dart';
import '../general_widgets/recipe_deck.dart';
import '../themes/app_icons.dart';
import '../themes/app_theme.dart';
import '../themes/app_tokens.dart';

@RoutePage()
class CoffeePage extends ConsumerStatefulWidget {
  const CoffeePage(
      {super.key,
      @QueryParam('code') this.code,
      @QueryParam('pack') this.packId,
      @PathParam('code') this.linkCode});

  /// Код с упаковки. Заполнен, если пришли ручным вводом или сканером.
  final String? code;

  /// Пачка. Заполнена, если пришли из списка своих пачек.
  final int? packId;

  /// Код из пути диплинка `/r/<код>` — с пачки, с виджета на сайте
  /// обжарщика или с листа из PDF.
  ///
  /// Отдельным полем, а не тем же [code]: маршрут `/r/:code` кладёт код в
  /// ПУТЬ, а `@QueryParam` читает только строку запроса. С одним полем
  /// ссылка `https://recipetocup.ru/r/<код>` открывала экран кофе без кода,
  /// то есть «такого кода нет» на живой пачке.
  final String? linkCode;

  /// Код, по которому открыт экран, откуда бы он ни пришёл.
  String? get packCode => code ?? linkCode;

  @override
  ConsumerState<CoffeePage> createState() => _CoffeePageState();
}

class _CoffeePageState extends ConsumerState<CoffeePage> {
  final TextEditingController _search = TextEditingController();

  /// Запрос, по которому построен список приборов. Отстаёт от поля на
  /// [_pause] — так же, как у кофемолок: список, прыгающий под пальцем на
  /// каждой букве, читать невозможно.
  String _query = '';
  Timer? _debounce;

  static const Duration _pause = AppDuration.base;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref
          .read(coffeeStateProvider.notifier)
          .open(code: widget.packCode, packId: widget.packId);
      // Прошлые рецепты — из того же списка, что у вкладки «Рецепты».
      // Сюда приходят и мимо неё — с полки или по коду, — и тогда список
      // ещё никто не загрузил.
      final recipes = ref.read(recipesListProvider);
      if (recipes.groups.isEmpty && !recipes.isLoading) {
        ref.read(recipesListProvider.notifier).load();
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(_pause, () {
      if (!mounted) return;
      setState(() => _query = value);
    });
  }

  /// «Показать все» и «Вы имели в виду» ставят запрос сразу, без паузы.
  void _setQuery(String value) {
    _debounce?.cancel();
    _search.text = value;
    _search.selection = TextSelection.collapsed(offset: value.length);
    setState(() => _query = value);
  }

  void _openMethod(CoffeeMethod method, PackData pack) {
    context.router.push(
      ChoosingRecipeRoute(
        packId: pack.packId,
        method: method.slug,
        methodName:
            method.nameFor(Localizations.localeOf(context).languageCode),
        // Пачка едет объектом: ниже по пути она нужна и шапке выбора, и
        // экрану базового рецепта — без неё правка базового не знает,
        // с какого зерна началась (C7).
        pack: pack,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(coffeeStateProvider);
    final canGoBack = ModalRoute.canPopOf(context) ?? false;

    return PopScope(
      canPop: canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !canGoBack) _openPacks();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(
            onPressed: canGoBack ? null : _openPacks,
          ),
          title: Text(
            state.pack?.packName ?? AppLocalizations.of(context).coffeeTitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: switch (state.status) {
          CoffeeStatus.loading =>
            const Center(child: CircularProgressIndicator()),
          CoffeeStatus.notFound => _notFound(),
          CoffeeStatus.withdrawn => _withdrawn(state),
          CoffeeStatus.failed => _failed(state),
          CoffeeStatus.ready => _ready(state),
        },
      ),
    );
  }

  // При холодном запуске по ссылке с пачки предыдущего экрана нет.
  void _openPacks() {
    context.router.replaceAll([
      const RootRoute(children: [PacksRoute()])
    ]);
  }

  /// Такого кода нет (S11). Проверять символы бессмысленно — контрольный
  /// символ уже сошёлся, значит код набран верно и его правда нет.
  Widget _notFound() {
    final code = widget.packCode;
    final texts = AppLocalizations.of(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s5,
        AppSpacing.s8,
        AppSpacing.s5,
        AppSpacing.s8,
      ),
      children: [
        AppState(
          icon: AppIcons.stateError,
          title: texts.coffeeNotFound,
          description: code == null
              ? texts.coffeeNotFoundNoCode
              : texts.coffeeNotFoundNote,
        ),
        if (code != null) ...[
          const SizedBox(height: AppSpacing.s3),
          Center(
            child: Text(
              PackCode.format(code),
              style: context.texts.titleMedium?.copyWith(letterSpacing: 2),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.s6),
        // navigate, а не maybePop: по коду с пачки сюда приходят диплинком,
        // и тогда под этим экраном нет ничего — обе кнопки просто молчали.
        // Ввод и камера живут на одной вкладке, поэтому кнопка одна.
        AppButton(
          label: texts.coffeeScanAgain,
          icon: AppIcons.uiScan,
          onPressed: () => context.router.navigate(const ScanRoute()),
        ),
        const SizedBox(height: AppSpacing.s3),
        AppButton(
          label: texts.coffeeToPacks,
          kind: AppButtonKind.secondary,
          onPressed: () => context.router.navigate(const PacksRoute()),
        ),
      ],
    );
  }

  /// Кофе снят с продажи, а пачка чужая — показать нечего, кроме имени (S12).
  Widget _withdrawn(CoffeeState state) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s5,
        AppSpacing.s4,
        AppSpacing.s5,
        AppSpacing.s8,
      ),
      children: [
        _WithdrawnPlate(
            name: state.withdrawnName, roaster: state.withdrawnRoaster),
        const SizedBox(height: AppSpacing.s6),
        AppButton(
          label: AppLocalizations.of(context).coffeeToPacks,
          kind: AppButtonKind.secondary,
          onPressed: () => context.router.navigate(const PacksRoute()),
        ),
      ],
    );
  }

  /// Сеть не ответила (S13). Если в памяти лежит свежий рецепт — по нему
  /// можно заваривать прямо сейчас, об этом и говорим.
  Widget _failed(CoffeeState state) {
    return _OfflineFallback(
      error: state.error,
      onRetry: () => ref
          .read(coffeeStateProvider.notifier)
          .open(code: widget.packCode, packId: widget.packId),
    );
  }

  Widget _ready(CoffeeState state) {
    final pack = state.pack!;
    final origin = [
      pack.packCountry,
      pack.region,
      pack.packVariety,
      if (pack.weightGrams != null)
        AppLocalizations.of(context).unitGrams(pack.weightGrams.toString())
    ].where((part) => part.isNotEmpty).join(' · ');
    final descriptors = pack.packDescriptors ?? const <String>[];

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s5,
        AppSpacing.s4,
        AppSpacing.s5,
        AppSpacing.s8,
      ),
      children: [
        // Пачка на полке никуда не делась: снятие с продажи — обычный случай,
        // и рецепты остаются доступны (DECISIONS §2.3). Плашка, а не тупик.
        if (state.withdrawn) ...[
          const _WithdrawnPlate(name: '', roaster: ''),
          const SizedBox(height: AppSpacing.s4),
        ],
        if (origin.isNotEmpty) Text(origin, style: context.texts.bodySmall),
        // Обещает именно обжарщик, а не мы. У пачки, заведённой руками,
        // обжарщика нет: дескрипторы в неё вписал сам человек, и выдавать их
        // за чужое обещание — неправда. Раньше блок показывался всегда, и на
        // ручной пачке в нём висел одинокий чип с обрывком слова.
        if (pack.roasterName.isNotEmpty && descriptors.isNotEmpty) ...[
          if (origin.isNotEmpty) const SizedBox(height: AppSpacing.s4),
          Text(
            AppLocalizations.of(context).coffeeRoasterPromises,
            style: context.texts.bodySmall,
          ),
          const SizedBox(height: AppSpacing.s2),
          // Теги красит палитра по категории слова — те же цвета, что на
          // экране оценки. Обещанное и почувствованное сравнивают глазами, и
          // сравнивать их можно, только если «ягода» там и тут одного цвета.
          DescriptorTags(words: descriptors),
        ],
        ..._pastRecipes(state, pack),
        if (state.groups.isEmpty)
          const _MethodsUnavailable()
        else ...[
          const SizedBox(height: AppSpacing.s6),
          // Счётчика «рецепт есть у 1 из 20» здесь нет намеренно: он считает
          // не то, что человек выбирает. Разницу несёт сама строка метода —
          // с рецептом поднятая и белая, без рецепта прозрачная.
          Text(AppLocalizations.of(context).methodsTitle,
              style: context.texts.titleMedium),
          const SizedBox(height: AppSpacing.s3),
          _searchField(),
          const SizedBox(height: AppSpacing.s3),
          ..._methods(state, pack),
        ],
      ],
    );
  }

  /// Прошлые рецепты этого зерна — стопками версий, как на вкладке «Рецепты».
  ///
  /// Список ещё не приехал или пуст — остаётся прежний быстрый старт «чем
  /// заваривали в прошлый раз»: его страница знает сама, без списка.
  List<Widget> _pastRecipes(CoffeeState state, PackData pack) {
    final decks = ref
        .watch(recipesListProvider)
        .groups
        .where((group) => group.packId == pack.packId)
        .toList();

    if (decks.isEmpty) {
      final last = state.lastBrewed;
      if (last == null) return const [];
      return [
        const SizedBox(height: AppSpacing.s5),
        _QuickStart(
          method: last.method,
          date: last.date,
          onStart: () => _openMethod(last.method, pack),
        ),
      ];
    }

    return [
      const SizedBox(height: AppSpacing.s4),
      for (var index = 0; index < decks.length; index++)
        RecipeDeck(
          // Ключ — пара «кофе + метод»: после заваривания стопки меняются
          // местами, и барабан должен уехать вместе со своей.
          key: ValueKey<String>(decks[index].key),
          group: decks[index],
          pack: pack,
          hero: index == 0,
          first: index == 0,
          showPackInHeader: false,
        ),
    ];
  }

  Widget _searchField() {
    final texts = AppLocalizations.of(context);

    return TextField(
      controller: _search,
      onChanged: _onQueryChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: texts.coffeeMethodSearchHint,
        prefixIcon: Padding(
          padding: const EdgeInsets.all(AppSpacing.s3),
          child: AppIcon(
            AppIcons.uiSearch,
            size: AppSizes.icon20,
            color: context.colors.secondary,
          ),
        ),
        // Крестик слушает поле напрямую, а не через _query: список ждёт
        // паузу, а кнопка очистки обязана появиться сразу.
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _search,
          builder: (context, value, _) => value.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  onPressed: () => _setQuery(''),
                  tooltip: texts.clear,
                  icon: AppIcon(
                    AppIcons.uiClose,
                    size: AppSizes.icon20,
                    color: context.colors.secondary,
                  ),
                ),
        ),
      ),
    );
  }

  /// Приборы: группами без запроса, одной лентой по совпадению — с ним.
  ///
  /// С запросом заголовки групп только перемешали бы порядок: в поиске
  /// важно, что первым стоит самое похожее, — как и у кофемолок.
  List<Widget> _methods(CoffeeState state, PackData pack) {
    if (_query.trim().isEmpty) {
      return [
        for (final group in state.groups)
          _MethodGroup(
            group: group,
            onPick: (method) => _openMethod(method, pack),
          ),
      ];
    }

    final all = [
      for (final group in state.groups) ...group.methods,
    ];
    // Ищем по названию на языке экрана — тому же, что подсвечивается в
    // строке: по-русски у брендов в нём есть и английское имя в скобках.
    final language = Localizations.localeOf(context).languageCode;
    final hits =
        searchByName(all, (method) => method.nameFor(language), _query);

    if (hits.isEmpty) return [_nothingFound(all)];

    return [
      for (final hit in hits)
        _MethodRow(
          method: hit.item,
          hit: hit,
          onTap: () => _openMethod(hit.item, pack),
        ),
    ];
  }

  /// Пустой ответ поиска — с выходом: «Показать все» и близкие по написанию.
  Widget _nothingFound(List<CoffeeMethod> all) {
    final texts = AppLocalizations.of(context);
    final language = Localizations.localeOf(context).languageCode;
    final near =
        didYouMeanByName(all, (method) => method.nameFor(language), _query);

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.s4),
      child: AppState(
        icon: AppIcons.stateEmpty,
        title: texts.coffeeMethodNotFound,
        description: texts.coffeeMethodCatalogSize(all.length),
        primaryAction: AppButton(
          label: texts.grinderShowAll,
          kind: AppButtonKind.secondary,
          onPressed: () => _setQuery(''),
        ),
        secondaryAction: near.isEmpty
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    texts.grinderDidYouMean,
                    style: context.texts.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.s3),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: AppSpacing.s2,
                    runSpacing: AppSpacing.s2,
                    children: [
                      for (final method in near)
                        AppChip(
                          label: method.nameFor(language),
                          onTap: () => _setQuery(method.nameFor(language)),
                        ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

/// «Этой партии больше нет в продаже» — жёлтая плашка, не тупик (S12).
class _WithdrawnPlate extends StatelessWidget {
  const _WithdrawnPlate({required this.name, required this.roaster});

  final String name;
  final String roaster;

  @override
  Widget build(BuildContext context) {
    final what = [name, roaster].where((it) => it.isNotEmpty).join(' · ');
    final texts = AppLocalizations.of(context);

    return QuietSurface(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIcon(AppIcons.uiInfo,
              size: AppSizes.icon20, color: context.colors.tertiary),
          const SizedBox(width: AppSpacing.s3),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: texts.coffeeWithdrawnTitle,
                  style: context.texts.bodySmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                TextSpan(
                  text:
                      texts.coffeeWithdrawnNote(what.isEmpty ? '' : ' ($what)'),
                ),
              ]),
              style: context.texts.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

/// Сети нет, но заваривать можно: из памяти достаётся последний рецепт (S13).
class _OfflineFallback extends StatefulWidget {
  const _OfflineFallback({required this.onRetry, this.error});

  final VoidCallback onRetry;
  final String? error;

  @override
  State<_OfflineFallback> createState() => _OfflineFallbackState();
}

class _OfflineFallbackState extends State<_OfflineFallback> {
  CachedBrew? _cached;
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    LastBrewCache.load().then((cached) {
      if (!mounted) return;
      setState(() {
        _cached = cached;
        _checked = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final cached = _cached;
    final texts = AppLocalizations.of(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s5,
        AppSpacing.s4,
        AppSpacing.s5,
        AppSpacing.s8,
      ),
      children: [
        QuietSurface(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIcon(AppIcons.stateOffline,
                  size: AppSizes.icon20, color: context.colors.tertiary),
              const SizedBox(width: AppSpacing.s3),
              Expanded(
                child: Text(
                  cached == null
                      ? texts.coffeeOfflineNoCache
                      : texts.coffeeOfflineCached(_when(texts, cached.savedAt)),
                  style: context.texts.bodySmall,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.s4),
        Text(texts.coffeeOfflineCantTitle, style: context.texts.bodyMedium),
        const SizedBox(height: AppSpacing.s2),
        _OfflineRow(
          icon: AppIcons.uiScan,
          title: texts.coffeeOfflineScan,
          note: texts.coffeeOfflineScanNote,
        ),
        _OfflineRow(
          icon: AppIcons.uiStar,
          title: texts.coffeeOfflineRating,
          note: texts.coffeeOfflineRatingNote,
        ),
        _OfflineRow(
          icon: AppIcons.uiRefresh,
          title: texts.coffeeOfflineCorrection,
          note: texts.coffeeOfflineCorrectionNote,
        ),
        const SizedBox(height: AppSpacing.s6),
        if (_checked && cached != null) ...[
          AppButton(
            label: texts.coffeeBrewCached,
            icon: AppIcons.uiPlay,
            onPressed: () => context.router.push(
              BrewRoute(recipe: cached.recipe, pack: cached.pack),
            ),
          ),
          const SizedBox(height: AppSpacing.s3),
        ],
        AppButton(
          label: texts.retry,
          kind: AppButtonKind.secondary,
          onPressed: widget.onRetry,
        ),
      ],
    );
  }

  static String _when(AppLocalizations texts, DateTime savedAt) =>
      formatDayMonth(texts, savedAt);
}

class _OfflineRow extends StatelessWidget {
  const _OfflineRow(
      {required this.icon, required this.title, required this.note});

  final String icon;
  final String title;
  final String note;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s2),
      child: Row(
        children: [
          AppIcon(icon, size: AppSizes.icon20, color: context.colors.secondary),
          const SizedBox(width: AppSpacing.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.texts.bodySmall),
                Text(note, style: context.texts.labelSmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Быстрый старт: чем заваривали это зерно в прошлый раз.
///
/// Поднят тенью и стоит выше списка из двадцати строк: в девяти случаях из
/// десяти человек вернулся именно за этим, и заставлять его искать свой
/// прибор среди двадцати — то же самое, что не помнить его выбор.
class _QuickStart extends StatelessWidget {
  const _QuickStart(
      {required this.method, required this.date, required this.onStart});

  final CoffeeMethod method;
  final String date;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    final name = method.nameFor(Localizations.localeOf(context).languageCode);

    return HeroSurface(
      child: Row(
        children: [
          AppIcon(
            AppIcons.method(method.iconKey),
            size: AppSizes.icon40,
            color: context.colors.primary,
          ),
          const SizedBox(width: AppSpacing.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: context.texts.bodyLarge
                      ?.copyWith(fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  texts.coffeeLastBrewed(formatRecipeDate(texts, date)),
                  style: context.texts.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.s3),
          _PlayButton(onTap: onStart, label: texts.coffeeBrewOn(name)),
        ],
      ),
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.onTap, required this.label});

  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: context.colors.primary,
        borderRadius: AppRadius.rounded,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.rounded,
          child: SizedBox(
            height: AppSizes.tapTarget,
            width: AppSizes.tapTarget,
            child: Center(
              child: AppIcon(
                AppIcons.uiPlay,
                size: AppSizes.icon20,
                color: context.colors.secondaryContainer,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Свёрнутая группа приборов: строка-заголовок, под ней — содержимое.
///
/// Раскрытие держит сама группа, а не экран: одновременно открытых может быть
/// сколько угодно, и сводить их в одно состояние страницы значило бы закрывать
/// пуроверы ровно тогда, когда человек открыл иммерсию, чтобы сравнить.
class _MethodGroup extends StatefulWidget {
  const _MethodGroup({required this.group, required this.onPick});

  final CoffeeMethodGroup group;
  final ValueChanged<CoffeeMethod> onPick;

  @override
  State<_MethodGroup> createState() => _MethodGroupState();
}

class _MethodGroupState extends State<_MethodGroup> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    final group = widget.group;
    final language = Localizations.localeOf(context).languageCode;

    final name = group.slug == otherGroupSlug
        ? texts.svcGroupOther
        : group.nameFor(language);
    final ready = group.methods.any((method) => method.hasRecipe);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: Colors.transparent,
            borderRadius: AppRadius.medium,
            child: InkWell(
              onTap: () => setState(() => _open = !_open),
              borderRadius: AppRadius.medium,
              child: Container(
                constraints:
                    const BoxConstraints(minHeight: AppSizes.tapTarget),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s4,
                  vertical: AppSpacing.s2,
                ),
                decoration: BoxDecoration(
                  borderRadius: AppRadius.medium,
                  border: Border.all(color: context.palette.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        style: context.texts.bodyMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    // Точка «здесь есть готовый рецепт обжарщика». Не счётчик
                    // «1 из 20» — тот считает не то, что человек выбирает, — а
                    // ответ ровно на один вопрос, который создаёт свёрнутый
                    // список: какую группу открывать первой.
                    if (ready) ...[
                      Container(
                        height: AppSpacing.s2,
                        width: AppSpacing.s2,
                        decoration: BoxDecoration(
                          color: context.colors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.s2),
                    ],
                    Text(
                      texts.methodsCount(group.methods.length),
                      style: context.texts.labelSmall,
                    ),
                    const SizedBox(width: AppSpacing.s2),
                    AppIcon(
                      _open ? AppIcons.uiChevronUp : AppIcons.uiChevronDown,
                      size: AppSizes.icon20,
                      color: context.colors.secondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_open) ...[
            const SizedBox(height: AppSpacing.s2),
            for (final method in group.methodsFor(language))
              _MethodRow(method: method, onTap: () => widget.onPick(method)),
          ],
        ],
      ),
    );
  }
}

/// Строка метода.
///
/// Метка «рецепт есть» в каждой второй строке превращала список в лоскутное
/// одеяло, поэтому разницу несёт сама строка: с рецептом — поднятая и белая,
/// без рецепта — прозрачная и приглушённая.
class _MethodRow extends StatelessWidget {
  const _MethodRow({required this.method, required this.onTap, this.hit});

  final CoffeeMethod method;
  final VoidCallback onTap;

  /// Найден поиском: совпавший кусок имени подсвечен — так видно, почему
  /// строка попала в список, особенно когда её нашли через опечатку.
  final NameHit<CoffeeMethod>? hit;

  InlineSpan _name(BuildContext context) {
    final name = method.nameFor(Localizations.localeOf(context).languageCode);
    final found = hit;
    if (found == null || !found.hasHighlight || found.end > name.length) {
      return TextSpan(text: name);
    }

    return TextSpan(
      children: [
        TextSpan(text: name.substring(0, found.start)),
        TextSpan(
          text: name.substring(found.start, found.end),
          style: TextStyle(
            color: context.colors.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
        TextSpan(text: name.substring(found.end)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final icon = AppIcons.method(method.iconKey);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s2),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: AppRadius.medium,
          boxShadow: method.hasRecipe ? context.shadows.level1 : null,
        ),
        child: Material(
          color: method.hasRecipe
              ? context.colors.secondaryContainer
              : Colors.transparent,
          borderRadius: AppRadius.medium,
          child: InkWell(
            onTap: onTap,
            borderRadius: AppRadius.medium,
            child: Container(
              constraints: const BoxConstraints(minHeight: AppSizes.tapTarget),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s4,
                vertical: AppSpacing.s3,
              ),
              decoration: BoxDecoration(
                borderRadius: AppRadius.medium,
                border: Border.all(color: context.palette.border),
              ),
              child: Row(
                children: [
                  Opacity(
                    opacity: method.hasRecipe ? 1 : 0.45,
                    child: AppIcon(icon, size: AppSizes.icon24),
                  ),
                  const SizedBox(width: AppSpacing.s3),
                  Expanded(
                    child: Text.rich(
                      _name(context),
                      style: method.hasRecipe
                          ? context.texts.bodyMedium
                          : context.texts.bodyMedium
                              ?.copyWith(color: context.colors.secondary),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Справочник методов не открылся. Зерно при этом показано — экран не пустой,
/// и человеку видно, что именно не загрузилось.
class _MethodsUnavailable extends StatelessWidget {
  const _MethodsUnavailable();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.s6),
      child: QuietSurface(
        child: Row(
          children: [
            AppIcon(
              AppIcons.uiWarning,
              size: AppSizes.icon20,
              color: context.colors.secondary,
            ),
            const SizedBox(width: AppSpacing.s3),
            Expanded(
              child: Text(
                AppLocalizations.of(context).coffeeMethodsFailed,
                style: context.texts.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
