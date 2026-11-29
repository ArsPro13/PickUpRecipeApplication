// Экран 07 «Рецепты» — первая вкладка и главный экран (с 2 ноября 2026,
// до этого — вторая после «Пачек»). Раз приложение открывается здесь, сюда
// переехали две вещи главного экрана: кнопка кофемолки в шапке и плашка
// недописанной оценки над списком.
//
// Группа — пара «кофе + метод» (ответ Q23b), а не цепочка prev_id/next_id: на
// экране это выглядит одинаково, но владелец выбрал пару. Каждая группа —
// стопка версий: её карточки, барабан и подписи живут в
// general_widgets/recipe_deck.dart, потому что та же стопка стоит и на
// странице зерна. Здесь — только список стопок и его пустые состояния.

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../routing/app_router.dart';
import '../features/packs/application/state/active_packs_state.dart';
import '../features/packs/domain/models/pack_model.dart';
import '../features/recipes/application/state/recipes_list_state.dart';
import '../features/recipes/application/step_types_state.dart';
import '../general_widgets/active_brew_plate.dart';
import '../general_widgets/app_kit.dart';
import '../general_widgets/grinder_button.dart';
import '../general_widgets/recipe_deck.dart';
import '../general_widgets/unfinished_rating_plate.dart';
import '../themes/app_icons.dart';
import '../themes/app_tokens.dart';

@RoutePage()
class RecipesPage extends ConsumerStatefulWidget {
  const RecipesPage({super.key});

  @override
  ConsumerState<RecipesPage> createState() => _RecipesPageState();
}

class _RecipesPageState extends ConsumerState<RecipesPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(recipesListProvider.notifier).load();
      // Пачки нужны ради фото и названия зерна: история их не отдаёт.
      // Провайдер общий с вкладкой «Пачки», лишнего запроса не выходит.
      ref.read(activePacksNotifierProvider.notifier).fetchPacks();
    });
  }

  /// «Потянуть вниз»: перечитать список — и справочник шагов заодно.
  ///
  /// Названия, значки и описания шагов владелец правит в кабинете, а
  /// справочник приложение читает один раз за запуск. Без этого увидеть
  /// правку можно было бы, только закрыв приложение; жест «обновить» —
  /// ровно то место, где человек ждёт свежего.
  Future<void> _refresh() {
    ref.invalidate(stepTypesProvider);
    return ref.read(recipesListProvider.notifier).load();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(recipesListProvider);
    // Справочник виденных пачек, а не страница полки: заваривание могло быть
    // по пачке, которая лежит дальше прочитанных страниц. Недостающие
    // дочитываются точечно — см. _body.
    final packs = ref.watch(activePacksNotifierProvider).known;

    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context).recipesTitle),
        // Клики в рецептах считаются по этой кофемолке, и на главном экране
        // её видно сразу — как было на «Пачках», пока главными были они.
        actions: const [GrinderButton(), SizedBox(width: AppSpacing.s4)],
      ),
      // Плашка над списком, а не строкой в нём: недописанная оценка не
      // должна уезжать вверх при первой же прокрутке.
      body: Column(
        children: [
          // Идущее заваривание — выше недописанной оценки: кофе в воронке
          // ждать не может, а оценка может.
          const ActiveBrewPlate(),
          const UnfinishedRatingPlate(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: _body(state, packs),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(RecipesListState state, Map<int, PackData> packs) {
    if (state.isLoading && state.groups.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    // Ошибка загрузки — не то же самое, что «ещё ни одного заваривания»:
    // пустой экран с бодрым текстом на месте сбоя врал бы человеку.
    if (state.groups.isEmpty && state.error != null) {
      return ListView(
        children: [
          SizedBox(height: MediaQuery.sizeOf(context).height / 6),
          AppState(
            icon: AppIcons.stateError,
            title: AppLocalizations.of(context).recipesFailed,
            // Не текст исключения: он всегда по-русски и человеку
            // говорит только код ответа. Причина уходит в журнал.
            description: AppLocalizations.of(context).svcLoadFailedNote,
            isError: true,
            primaryAction: AppButton(
              label: AppLocalizations.of(context).retry,
              onPressed: () => ref.read(recipesListProvider.notifier).load(),
            ),
          ),
        ],
      );
    }

    if (state.groups.isEmpty) {
      return ListView(
        children: [
          SizedBox(height: MediaQuery.sizeOf(context).height / 6),
          AppState(
            icon: AppIcons.uiHistory,
            title: AppLocalizations.of(context).recipesEmpty,
            description: AppLocalizations.of(context).recipesEmptyNote,
            primaryAction: AppButton(
              label: AppLocalizations.of(context).recipesToPacks,
              // По маршруту, а не по номеру: номер вкладки «Пачки» уже
              // менялся, когда главными стали «Рецепты».
              onPressed: () => context.router.navigate(const PacksRoute()),
            ),
          ),
        ],
      );
    }

    // Пачки, о которых история знает, а полка ещё нет. Просим их один раз
    // за построение списка: ensurePacks сам отсеет уже известные, а запрос
    // на пачку кэширован.
    final missing = state.groups
        .map((group) => group.packId)
        .where((id) => !packs.containsKey(id))
        .toSet();
    if (missing.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(activePacksNotifierProvider.notifier).ensurePacks(missing);
      });
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s5,
        AppSpacing.s4,
        AppSpacing.s5,
        AppSpacing.s5,
      ),
      itemCount: state.groups.length,
      // Стопка переезжает вместе со своим барабаном. После заваривания список
      // пересортировывается: только что сваренное встаёт первым, остальное
      // сдвигается. Без ключа и этого поиска состояние осталось бы на прежнем
      // месте — и стопке из одной версии достался бы барабан, докрученный до
      // второй: вместо карточки человек видел ошибку.
      findChildIndexCallback: (key) {
        if (key is! ValueKey<String>) return null;
        final index =
            state.groups.indexWhere((group) => group.key == key.value);
        return index < 0 ? null : index;
      },
      itemBuilder: (context, index) {
        final group = state.groups[index];
        return RecipeDeck(
          key: ValueKey<String>(group.key),
          group: group,
          pack: packs[group.packId],
          // Единственный главный элемент экрана — верхняя карточка первой
          // группы. Поднимать все значит не поднять ни одну.
          hero: index == 0,
          first: index == 0,
          compactLabels: true,
        );
      },
    );
  }
}
