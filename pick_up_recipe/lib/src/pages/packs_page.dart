// Экран 02 «Мои пачки» — вторая вкладка.
//
// До 2 ноября 2026 был корнем приложения: «пачка стоит на кухне, поэтому
// приложение открывается ею». Владелец решил открывать приложение рецептами,
// и полка стала второй вкладкой. Кофемолка осталась кнопкой в шапке: от неё
// зависят щелчки в каждом рецепте, и менять её приходится чаще, чем что-либо
// в профиле.

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils.dart';
import '../../l10n/app_localizations.dart';
import '../../routing/app_router.dart';
import '../features/packs/application/state/active_packs_state.dart';
import '../features/packs/domain/models/pack_model.dart';
import '../general_widgets/app_icon.dart';
import '../general_widgets/grinder_button.dart';
import '../general_widgets/unfinished_rating_plate.dart';
import '../general_widgets/active_brew_plate.dart';
import '../general_widgets/app_kit.dart';
import '../themes/app_icons.dart';
import '../themes/app_theme.dart';
import '../themes/app_tokens.dart';

@RoutePage()
class PacksPage extends ConsumerStatefulWidget {
  const PacksPage({super.key});

  @override
  ConsumerState<PacksPage> createState() => _PacksPageState();
}

class _PacksPageState extends ConsumerState<PacksPage> {
  /// За сколько карточек до конца просим следующую страницу.
  ///
  /// Не на последней: страница едет секунду-другую, и долиставший до самого
  /// низа упёрся бы в пустоту. Три карточки — примерно пол-экрана запаса,
  /// которого хватает, чтобы догрузка прошла незаметно.
  static const int _loadAheadBy = 3;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(activePacksNotifierProvider.notifier).fetchPacks();
    });
  }

  @override
  Widget build(BuildContext context) {
    final packs = ref.watch(activePacksNotifierProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context).packsTitle),
        actions: const [GrinderButton(), SizedBox(width: AppSpacing.s4)],
      ),
      // Плашка стоит над списком, а не строкой в нём: недосказанная оценка не
      // должна уезжать вверх при первой же прокрутке полки.
      body: Column(
        children: [
          // Идущее заваривание — выше недописанной оценки: кофе в воронке
          // ждать не может, а оценка может.
          const ActiveBrewPlate(),
          const UnfinishedRatingPlate(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () =>
                  ref.read(activePacksNotifierProvider.notifier).fetchPacks(),
              child: _body(packs),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(ActivePacksState packs) {
    if (packs.isLoading && packs.activePacks.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (packs.activePacks.isEmpty) {
      return ListView(
        children: [
          SizedBox(height: MediaQuery.sizeOf(context).height / 6),
          AppState(
            icon: AppIcons.stateEmpty,
            title: AppLocalizations.of(context).packsEmpty,
            description: AppLocalizations.of(context).packsEmptyNote,
            primaryAction: AppButton(
              label: AppLocalizations.of(context).packsScanCode,
              icon: AppIcons.uiScan,
              onPressed: () => context.router.navigate(const ScanRoute()),
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s4,
        AppSpacing.s2,
        AppSpacing.s4,
        AppSpacing.s5,
      ),
      itemCount: packs.activePacks.length + 1,
      separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.s3),
      itemBuilder: (context, index) {
        if (index == packs.activePacks.length) {
          return Padding(
            padding: const EdgeInsets.only(top: AppSpacing.s1),
            child: Column(
              children: [
                // Догрузка показывается строкой, а не крутилкой на весь
                // экран: полка остаётся на месте, и человек не теряет
                // карточку, которую в этот момент читал.
                if (packs.isLoadingMore)
                  const Padding(
                    padding: EdgeInsets.only(bottom: AppSpacing.s4),
                    child: SizedBox(
                      height: AppSizes.icon24,
                      width: AppSizes.icon24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                AppButton(
                  label: AppLocalizations.of(context).packsAdd,
                  icon: AppIcons.uiPlus,
                  kind: AppButtonKind.secondary,
                  onPressed: () => context.router.navigate(const ScanRoute()),
                ),
              ],
            ),
          );
        }

        // Следующая страница просится, когда до конца загруженного осталось
        // несколько карточек. Через postFrameCallback: трогать провайдер
        // прямо во время построения списка нельзя — состояние менялось бы
        // посреди отрисовки того, что от него зависит.
        if (packs.hasMore && index >= packs.activePacks.length - _loadAheadBy) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            ref.read(activePacksNotifierProvider.notifier).loadMore();
          });
        }

        final pack = packs.activePacks[index];

        return PackCard(
          pack: pack,
          onTap: () => context.router.push(CoffeeRoute(packId: pack.packId)),
        );
      },
    );
  }
}

/// Карточка пачки: фото слева, сведения о зерне и стрелка справа.
class PackCard extends StatelessWidget {
  const PackCard({
    super.key,
    required this.pack,
    this.onTap,
  });

  final PackData pack;
  final VoidCallback? onTap;

  static const double _photoFraction = 0.3;
  static const double _minHeight = 104;

  @override
  Widget build(BuildContext context) {
    final done = !pack.isActive;
    final country = pack.packCountry.trim();
    final origin = _origin(country);
    final producer = pack.roasterName.trim();

    final card = AppCard(
      onTap: onTap,
      // Допитая пачка уходит в тень, но не прячется: по ней ещё смотрят
      // рецепты — плоская рамка вместо поднятой поверхности.
      flat: done,
      borderRadius: AppRadius.medium,
      clipBehavior: Clip.antiAlias,
      padding: EdgeInsets.zero,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final photoWidth = constraints.maxWidth * _photoFraction;

          return ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _minHeight),
            child: Stack(
              alignment: AlignmentDirectional.centerStart,
              children: [
                PositionedDirectional(
                  start: 0,
                  top: 0,
                  bottom: 0,
                  width: photoWidth,
                  child: PackImage(
                    base64Image: pack.packImage,
                    roastLevel: pack.roastLevel,
                    showRoastLabel: false,
                  ),
                ),
                Padding(
                  padding: EdgeInsetsDirectional.fromSTEB(
                    photoWidth + AppSpacing.s3,
                    AppSpacing.s2,
                    AppSpacing.s3,
                    AppSpacing.s2,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _valueOrDash(country),
                              style: context.texts.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: AppSpacing.s1),
                            Text(
                              _valueOrDash(origin),
                              style: context.texts.bodySmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: AppSpacing.s1),
                            Text(
                              _valueOrDash(producer),
                              style: context.texts.labelSmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.s2),
                      AppIcon(
                        AppIcons.uiForward,
                        size: AppSizes.icon16,
                        color: context.colors.secondary,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    return done
        ? Semantics(
            label: AppLocalizations.of(context).packsFinished,
            child: Opacity(opacity: 0.55, child: card),
          )
        : card;
  }

  // В API есть регион, но нет отдельного поля для фермы. У старых пачек
  // сведения о лоте могут остаться только в названии.
  String _origin(String country) {
    final region = pack.region.trim();
    if (region.isNotEmpty) return region;

    final name = pack.packName.trim();
    if (country.isEmpty) return name;
    final countryPrefix = RegExp(
      '^${RegExp.escape(country)}(?:[\\s·,–—-]+|\$)',
      caseSensitive: false,
      unicode: true,
    );
    return name.replaceFirst(countryPrefix, '');
  }

  String _valueOrDash(String value) => value.isEmpty ? '—' : value;
}

/// Картинка пачки с запасным значком.
///
/// Отдельным виджетом: битая или пустая строка встречается часто — фото
/// хранится в базе, а не в файловом хранилище, и обрезается при переносах.
class PackImage extends StatelessWidget {
  const PackImage({
    super.key,
    required this.base64Image,
    this.fit = BoxFit.cover,
    this.roastLevel = '',
    this.showRoastLabel = true,
  });

  final String base64Image;
  final BoxFit fit;

  /// Степень обжарки: ею закрашивается место фото, пока фото нет.
  final String roastLevel;

  /// Подписывать ли заливку словом «светлая», «средняя», «тёмная».
  ///
  /// Выключается там, где по низу картинки уже идёт своя подпись: на карточке
  /// версии в «Рецептах» это дата заваривания, и два текста налезали друг на
  /// друга — выходило «12 сентябряяя». Цвет заливки при этом остаётся и
  /// продолжает различать пачки, а слово в том месте всё равно не читалось.
  final bool showRoastLabel;

  @override
  Widget build(BuildContext context) {
    final bytes = decodePackImage(base64Image);

    // Фото у большинства пачек ещё нет, и серый прямоугольник со значком
    // повторялся на всей полке — десять одинаковых пятен. Заливка цвета
    // обжарки различает пачки с расстояния и ничего не обещает: это
    // очевидно не фотография.
    if (bytes == null) {
      return _RoastFill(roastLevel: roastLevel, showLabel: showRoastLabel);
    }

    // gaplessPlayback — вторая половина лечения мигания (первая живёт в
    // decodePackImage). Без него виджет на время загрузки новых байтов
    // показывает ПУСТОТУ, и при смене пачки в барабане между двумя фото
    // мелькает дыра. С ним на месте остаётся прошлый кадр до готовности
    // следующего.
    //
    // RepaintBoundary отделяет фото от того, что ездит вокруг: перетаскивание
    // карточки перерисовывает слой с тенью и наклоном, а растр пачки при этом
    // остаётся на своей текстуре и заново не растрируется.
    return RepaintBoundary(
      child: Image.memory(
        bytes,
        fit: fit,
        gaplessPlayback: true,
        errorBuilder: (context, _, __) =>
            _RoastFill(roastLevel: roastLevel, showLabel: showRoastLabel),
      ),
    );
  }
}

/// Цвета заливки на месте фото — от левого верхнего угла к правому нижнему.
///
/// Наружу, а не внутри виджета: подпись поверх заливки выбирает цвет по её
/// яркости, и знать цвета ей приходится заранее, до отрисовки.
List<Color> roastFillColors(String roastLevel) => switch (roastLevel) {
      'light' => const [Color(0xFFDCB68A), Color(0xFFB07E4F)],
      'dark' => const [Color(0xFF6B4A34), Color(0xFF322115)],
      _ => const [Color(0xFFB98A5F), Color(0xFF6D4426)],
    };

/// Заливка на месте фото: тёплый песок у светлой обжарки, тёмный кофе у
/// тёмной. Подпись словом — чтобы цвет не пришлось расшифровывать.
class _RoastFill extends StatelessWidget {
  const _RoastFill({required this.roastLevel, this.showLabel = true});

  final String roastLevel;

  /// Подписывать ли заливку словом. См. PackImage.showRoastLabel.
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    final colors = roastFillColors(roastLevel);
    final label = switch (roastLevel) {
      'light' => texts.roastLight,
      'medium' || 'medium_light' || 'medium_dark' => texts.roastMedium,
      'dark' => texts.roastDark,
      _ => '',
    };

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: AppIcon(
              AppIcons.uiPack,
              size: AppSizes.icon24,
              color: Colors.white.withValues(alpha: 0.55),
            ),
          ),
          if (showLabel && label.isNotEmpty)
            Positioned(
              left: AppSpacing.s1,
              right: AppSpacing.s1,
              bottom: AppSpacing.s1,
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: context.texts.labelSmall?.copyWith(
                  color: Colors.white.withValues(alpha: 0.85),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    );
  }
}
