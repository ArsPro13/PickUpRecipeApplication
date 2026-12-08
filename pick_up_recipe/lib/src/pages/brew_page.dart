// Экран 04 «Заваривание».
//
// Работает на BrewEngine (ответ D5). До этого экран крутил один
// AnimationController на всю длительность рецепта, и из этого следовали три
// проблемы разом: при сворачивании приложения контроллер вставал, пауза не
// сохраняла состояние, а прогресс накапливался кадрами — то есть пропущенный
// кадр означал потерянное время. Для колд брю на двенадцать часов такой плеер
// неприменим в принципе.
//
// Движок считает состояние из абсолютных меток времени, поэтому сворачивание
// перестаёт быть особым случаем: время идёт само, а таймер интерфейса нужен
// только чтобы перерисовывать.
//
// По той же причине заваривание не кончается вместе с экраном (6 ноября 2026).
// С идущего заваривания можно уйти — стрелкой, кнопкой телефона, вкладкой
// внизу: метки движка лежат в `ActiveBrews`, плашка на «Рецептах» показывает,
// что оно идёт, а этот экран, открытый снова, подхватывает его с того места,
// до которого дошли часы. Раньше уход спрашивал «Прервать заваривание?» и
// стирал отсчёт; теперь «Прервать» — отдельная кнопка на паузе.
//
// ── Устройство экрана ───────────────────────────────────────────────────────
//
// Сверху неподвижная рамка: прогресс шага бежит по её периметру, внутри —
// крупный таймер. Ниже прокручивается список шагов, и список сам подводит
// текущий шаг к верхнему краю. Раньше на этом месте стояли четыре плитки
// показателей и полоса общего прогресса: во время заваривания смотрят на
// оставшееся время, а доза и помол нужны были минуту назад, при подготовке.

import 'dart:async';
import 'dart:math' as math;

import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/library_revision.dart';
import '../../core/offline/recipe_drafts.dart';
import '../../l10n/app_localizations.dart';
import '../../routing/app_router.dart';
import '../features/brew_methods/application/brew_methods_state.dart';
import '../features/grinders/application/grinder_state.dart';
import '../features/grinders/domain/grind_translation.dart';
import '../features/grinders/domain/grinder_scales.dart';
import '../features/grinders/domain/models/grinder_model.dart';
import '../features/packs/domain/models/pack_model.dart';
import '../features/recipes/application/active_brew.dart';
import '../features/recipes/application/last_brew_cache.dart';
import '../features/recipes/application/screen_wake.dart';
import '../features/recipes/application/state/recipes_list_state.dart';
import '../features/recipes/application/step_types_state.dart';
import '../features/recipes/data_sources/remote/recipe_service.dart';
import '../features/recipes/domain/brew_engine.dart';
import '../features/recipes/domain/brew_step.dart';
import '../features/recipes/domain/step_ending.dart';
import '../features/recipes/domain/brew_template.dart';
import '../features/recipes/domain/models/grind_descriptor_model.dart';
import '../features/recipes/domain/models/recipe_data_model.dart';
import '../features/recipes/domain/models/step_type_model.dart';
import '../features/recipes/domain/scaling/recipe_scale_basis.dart';
import '../features/recipes/domain/scaling/recipe_scaler.dart';
import '../features/recipes/domain/scaling/scaling_profile.dart';
import '../general_widgets/app_bottom_nav.dart';
import '../general_widgets/app_icon.dart';
import '../general_widgets/grinder_button.dart';
import '../general_widgets/recipe_preparation_guide.dart';
import '../general_widgets/app_kit.dart';
import '../general_widgets/app_layout.dart';
import '../general_widgets/brew_abort_dialog.dart';
import '../general_widgets/water_scale_sheet.dart';
import '../themes/app_icons.dart';
import '../themes/app_theme.dart';
import '../themes/app_tokens.dart';

@RoutePage()
class BrewPage extends ConsumerStatefulWidget {
  const BrewPage({
    super.key,
    required this.recipe,
    required this.pack,
    this.autoStart = false,
  });

  final RecipeData recipe;
  final PackData? pack;

  /// Начать сразу, без idle-состояния «Смолол, начинаем».
  ///
  /// Экраны приложения его больше не просят. Раньше так входили с экранов,
  /// где рецепт целиком уже был перед глазами (базовый рецепт, конструктор,
  /// кружок на карточке версии), — но таймер тогда шёл раньше, чем человек
  /// успевал смолоть: правку рецепта делают до помола, а не после. Владелец
  /// попросил сначала молоть, и подготовка теперь открывается всегда.
  ///
  /// Флаг остался ради тестов прерывания: им нужно идущее заваривание с
  /// первого кадра.
  final bool autoStart;

  @override
  ConsumerState<BrewPage> createState() => _BrewPageState();
}

class _BrewPageState extends ConsumerState<BrewPage>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  /// Не final: до старта движок пересобирается, когда человек выбрал
  /// другой объём воды. После старта шаги уже не меняются.
  late BrewEngine _engine = BrewEngine(steps: brewStepsOf(widget.recipe));

  /// Рецепт, пересчитанный на другой объём воды. null — рецепт как есть.
  ///
  /// Сам рецепт не меняется и новой версией не становится: пересчёт живёт,
  /// пока открыт экран. Оценка и правка получают исходный рецепт — оценивают
  /// и правят рецепт, а не то, на сколько чашек его сегодня сварили.
  ScaledRecipe? _scaled;

  /// Как пересчитывать этот прибор. null — прибора нет во встроенной
  /// таблице (его завели на сервере позже), и вода в строке не нажимается.
  late final ScalingProfile? _profile =
      ScalingProfile.builtIn(widget.recipe.device);

  late final RecipeData _scaleSource = _resolveScaleSource();

  /// Рецепт на экране: пересчитанный или исходный.
  RecipeData get _recipe => _scaled?.recipe ?? widget.recipe;

  /// Рецепт, сохранённый со стартом заваривания.
  ///
  /// Пересчитанный — новой версией. Владелец: «при заваривании это должно
  /// быть как изменение рецепта». Так и сделано: начали заваривать
  /// пересчитанный — это правка, и она ложится новой версией через тот же
  /// `POST /recipe/evolve`, что «Сохранить» в конструкторе (без сети — в
  /// очередь).
  ///
  /// Справочный рецепт метода — своей копией под эту пачку (6 ноября 2026).
  /// Он общий, пачки у него нет, и своим рецептом он становился только при
  /// оценке: заваривание, которое не довели до оценки, на «Рецептах» не
  /// появлялось вовсе. Владелец: «чтобы рецепт появлялся на экране рецептов,
  /// даже если он не закончен».
  ///
  /// И то и другое — ОДИН РАЗ (9 ноября 2026). Если такая версия у человека
  /// уже лежит — он заваривал по справочному вчера или уже пересчитывал на
  /// этот объём, — новая не заводится: берётся прежняя, и у неё сдвигается
  /// дата последнего заваривания. Владелец: повтор рецепта «не должен рождать
  /// новый элемент в приложении, но дата последнего заваривания должна
  /// меняться». До этого каждое утро «по базовому» прибавляло стопке ещё одну
  /// одинаковую карточку.
  ///
  /// Оценка после заваривания уходит сохранённому, а не исходному. null — не
  /// начинали или сохранять нечего (свой рецепт заварили как есть);
  /// значение null внутри — сохранить не удалось, оценим исходный.
  Future<RecipeData?>? _savedVersion;

  /// Номер сохранённой версии, когда он уже известен. Лежит в записи об
  /// идущем заваривании: без него экран, открытый заново, оценил бы исходный
  /// рецепт — а справочному завёл бы вторую копию.
  int? _savedId;

  /// Идущее заваривание этого рецепта уже искали. Ищут один раз, при первом
  /// построении: позже экран сам и есть источник правды о нём.
  bool _lookedForActive = false;

  /// Какой экран сейчас показывает заваривание — по ключу записи.
  ///
  /// Уходящий экран закрывается не сразу, а когда доиграет переход, и за это
  /// время тот же рецепт успевают открыть снова — с плашки. Тогда прежний
  /// экран, закрываясь, отметил бы «с заваривания ушли», хотя на него уже
  /// смотрят. Отметку ставит только тот, кто смотрел последним.
  static final Map<String, Object> _onScreen = {};

  String get _brewKey => activeBrewKey(widget.recipe, widget.pack);

  /// Тикер перерисовки. Он не считает время — только просит движок отдать
  /// снимок, поэтому пропущенный кадр ничего не ломает.
  ///
  /// Кадровый, а не секундный: раз в секунду линия прогресса прыгала
  /// заметными ступеньками, и заваривание выглядело дёргающимся, хотя
  /// время считалось верно.
  ///
  /// Заводится при первой надобности, а не в dispose: экран, с которого ушли,
  /// не нажав «Начать», раньше создавал тикер прямо при закрытии — на уже
  /// отцепленном от дерева месте, и Flutter отвечал на это ошибкой.
  Ticker? _framesTicker;
  Ticker get _frames => _framesTicker ??= createTicker((_) => _tick());

  /// Отложенный переход на оценку. Отдельно от тикера: тикер уже остановлен,
  /// когда этот заведён.
  Timer? _toRating;
  bool _ratingOffered = false;
  bool _openingRating = false;

  /// Живой снимок для тех, кому нужен каждый кадр. Линия по периметру рамки
  /// перерисовывается по нему напрямую, не перестраивая ни одного виджета:
  /// шестьдесят перестроек списка шагов в секунду — цена без выгоды.
  late final ValueNotifier<BrewSnapshot> _live =
      ValueNotifier<BrewSnapshot>(_engine.snapshot());

  BrewSnapshot get _snapshot => _live.value;

  /// Секунда, показанная крупным таймером. Виджеты перестраиваются, только
  /// когда она сменилась, — цифра всё равно меняется раз в секунду.
  int _shownSecond = -1;

  final ScrollController _steps = ScrollController();

  /// Шаг, к которому список уже подведён. Нужен, чтобы не дёргать прокрутку
  /// каждую секунду — только на смене шага.
  int? _scrolledTo;

  /// Ключ карточки текущего шага: по нему список находит её настоящее место.
  /// Карточки разной высоты — подсказка текущего шага раскрыта целиком, — и
  /// считать место умножением больше нельзя.
  final GlobalKey _activeCard = GlobalKey();

  /// Когда приложение ушло в фон при идущем заваривании.
  DateTime? _wentBackground;

  /// Показать экран возврата (S09/S10): отсутствовали дольше, чем длится
  /// текущий шаг (порог из ответа C3).
  bool _showResume = false;

  /// Сколько нас не было — для заголовка «Прошло 4 минуты».
  Duration _awayFor = Duration.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Последний открытый рецепт переживает пропажу сети (ответ C5): офлайн
    // покажут его. Пишется при входе — дальше сети может уже не быть.
    LastBrewCache.save(widget.recipe, widget.pack);

    // Пока этот экран открыт, телефон не засыпает: рецепт с паузой в
    // пятьдесят секунд иначе гаснет ровно на ней.
    ScreenWake.keepAwake(true);

    _onScreen[_brewKey] = this;

    if (widget.autoStart && _engine.steps.isNotEmpty) {
      _engine.start();
      _live.value = _engine.snapshot();
      _syncFrames();
      // Не сразу: плашка идущего заваривания может стоять на экране под
      // этим, а перестраивать чужой виджет посреди построения своего нельзя.
      scheduleMicrotask(_remember);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    // Здесь, а не в initState: пересчитанному рецепту нужен словарь экрана,
    // а до первого didChangeDependencies его взять неоткуда.
    if (_lookedForActive) return;
    _lookedForActive = true;
    _pickUpActive();
  }

  /// Подхватывает заваривание этого рецепта, если оно уже идёт.
  ///
  /// С экрана ушли, а часы шли: движок поднимается из сохранённых меток и
  /// показывает тот шаг, до которого дошло время.
  void _pickUpActive() {
    final active = ActiveBrews.find(widget.recipe, widget.pack);
    if (active == null || !_comeBack(active)) return;

    final water = active.scaledWater;
    if (water != null && water != widget.recipe.water && _profile != null) {
      _scaled = _scaleTo(water);
    }

    // Что сохранялось со стартом, уже сохранено — второй раз не нужно, а
    // оценке нужен номер. Пачка у копии — та же, с которой её сохраняли:
    // без неё оценка приняла бы копию за справочный рецепт и завела бы ещё
    // одну.
    //
    // Если экран открыт карточкой самой этой версии, сохранённое — он и
    // есть: оценку получит рецепт экрана.
    final id = active.savedVersionId;
    final pack = widget.pack;
    _savedId = id == widget.recipe.id ? null : id;
    _savedVersion = Future<RecipeData?>.value(
      _savedId == null
          ? null
          : (copyRecipe(active.brewed)
            ..id = _savedId!
            ..packId = active.brewed.packId == 0 && pack != null
                ? pack.packId
                : active.brewed.packId),
    );

    _syncFrames();
    if (_snapshot.isFinished && !_showResume) _scheduleRating();

    // Список шагов подводится к текущему, как только построен: вернулись на
    // пятый шаг — и видеть должны его, а не три пройденных над ним. На паузе
    // и у шага, который ждёт человека, тикер не идёт, и подвести больше
    // некому.
    WidgetsBinding.instance.addPostFrameCallback((_) => _followActiveStep());

    // Экран снова перед глазами — запись об этом узнаёт после кадра: плашка
    // идущего заваривания может стоять на экране под этим, а перестраивать
    // чужой виджет посреди построения своего нельзя.
    //
    // Заваривание могли найти не по рецепту, а по версии, сохранённой со
    // стартом: её карточку нажали на «Рецептах». Тогда запись переезжает под
    // этот рецепт — иначе у одного заваривания стало бы две плашки.
    final found = active.key;
    scheduleMicrotask(() {
      if (found != _brewKey) ActiveBrews.remove(found);
      _remember();
    });
  }

  /// Человек снова смотрит на заваривание: открыл его экран или вернулся в
  /// свёрнутое приложение. false — запись побита, поднимать нечего.
  ///
  /// Ушли с долгого шага — заваривание ждало в его конце и продолжается со
  /// следующего шага, с паузы (см. `ActiveBrew.comeBack`). Ушли с обычного и
  /// пропадали дольше, чем он длится, — экран возврата спрашивает, что
  /// случилось: сколько воды уже в воронке, часы не знают (ответ C3).
  bool _comeBack(ActiveBrew active) {
    final engine = active.comeBack();
    if (engine == null) return false;

    _engine = engine;
    _live.value = engine.snapshot();

    final left = active.leftAt;
    if (left != null && active.heldStep == null) {
      final then = engine.snapshotAt(left);
      final away = DateTime.now().difference(left);

      // Ушёл на десять секунд из паузы в тридцать — вернулся молча; ушёл
      // на четыре минуты — экран спрашивает.
      if (then.isRunning &&
          away > then.stepDuration &&
          then.stepDuration > Duration.zero) {
        _awayFor = away;
        _showResume = true;
      }
    }

    return true;
  }

  /// Записывает идущее заваривание, чтобы оно пережило уход с экрана.
  ///
  /// Зовётся на каждом действии, которое меняет метки движка: старт, пауза,
  /// «сделал», пропуск. Между ними писать нечего — время считают часы.
  void _remember() {
    if (!_engine.isStarted) return;

    final brew = ActiveBrew(
      recipe: widget.recipe,
      pack: widget.pack,
      brewed: _scaled?.recipe,
      engine: _engine.toPersistableState(),
      scaledWater: _scaled?.water,
      savedVersionId: _savedId,
    );
    final left = _wentBackground;

    ActiveBrews.put(left == null ? brew : brew.leftAtMoment(left));
  }

  /// Заваривание кончилось — оценкой или словом «Прервать».
  void _forget() => ActiveBrews.remove(_brewKey);

  @override
  void dispose() {
    // С экрана ушли — запомним когда: по возвращении от этого зависит,
    // с какого места продолжать и спрашивать ли «что случилось». Если
    // заваривание не идёт (не начинали, оценили, прервали), записи нет, и
    // отметка ничего не делает. Не сразу — по той же причине, что и в
    // initState.
    final key = _brewKey;
    if (identical(_onScreen[key], this)) {
      _onScreen.remove(key);
      final left = DateTime.now();
      scheduleMicrotask(() => ActiveBrews.markLeft(key, left));
    }

    ScreenWake.keepAwake(false);
    WidgetsBinding.instance.removeObserver(this);
    _framesTicker?.dispose();
    _live.dispose();
    _toRating?.cancel();
    _steps.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _snapshot.isRunning) {
      _wentBackground = DateTime.now();
      // Свёрнутое приложение система может убить — момент ухода должен
      // лежать в записи, а не только в памяти экрана.
      _remember();
      return;
    }

    // Возвращение из фона — то же, что возвращение на экран: запись знает,
    // когда ушли и с какого шага, и по ней решается, с какого места
    // продолжать. Движок сам знает, сколько прошло по настенным часам.
    if (state == AppLifecycleState.resumed) {
      final left = _wentBackground;
      _wentBackground = null;

      if (left != null) {
        final active = ActiveBrews.find(widget.recipe, widget.pack);
        if (active != null) _comeBack(active);
        _remember();
      }
      _refresh();
    }
  }

  /// Кадр: снимок обновляется всегда, виджеты — только когда изменилось то,
  /// что они показывают.
  void _tick() {
    if (!mounted) return;

    final previous = _live.value;
    final next = _engine.snapshot();
    _live.value = next;

    final second = next.remainingInStep.inSeconds;
    if (next.stepIndex != previous.stepIndex ||
        next.status != previous.status ||
        second != _shownSecond) {
      // Смена шага — единственный момент, когда человек обязан заметить
      // экран. На кухне шумно, звук теряется, а телефон в кармане фартука
      // чувствуется. Вибрация только на смене шага и на финале: чаще —
      // и её начнут игнорировать.
      if (next.stepIndex != previous.stepIndex ||
          (next.isFinished && !previous.isFinished)) {
        HapticFeedback.mediumImpact();
      }

      _shownSecond = second;
      setState(() {});
      _followActiveStep();
    }

    // Кадры нужны только идущему завариванию: у ждущего шага и после финала
    // картинка стоит на месте.
    if (!next.isRunning) _stopFrames();

    // Пока открыт экран возврата, на оценку не уводим: человек ещё не
    // сказал, что заваривание вообще состоялось.
    if (next.isFinished && !_showResume) _scheduleRating();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => _live.value = _engine.snapshot());
    _syncFrames();
    if (_snapshot.isFinished && !_showResume) _scheduleRating();
    _followActiveStep();
  }

  /// Уводит на оценку, когда рецепт доигран, — сам, без нажатия.
  ///
  /// Не мгновенно: последняя секунда истекает, когда человек ещё держит чайник
  /// над воронкой, и экран, подменившийся под рукой, читается как сбой. Две
  /// секунды «готово» — ровно то время, за которое чайник ставят на стол.
  ///
  /// Кнопка «Оценить» остаётся: она для тех, кто не хочет ждать эти две
  /// секунды, и для случая, когда заваривание закончили пропуском шагов.
  void _scheduleRating() {
    if (_ratingOffered || _toRating != null) return;
    ScreenWake.keepAwake(false);
    _toRating = Timer(const Duration(seconds: 2), () {
      _toRating = null;
      _ratingOffered = true;
      if (!mounted) return;
      unawaited(_rate());
    });
  }

  /// Подводит текущий шаг к верхнему краю списка.
  ///
  /// Пройденные шаги уходят вверх, но остаются достижимыми прокруткой назад:
  /// человек может захотеть перечитать подсказку предыдущего шага.
  void _followActiveStep() {
    if (!_steps.hasClients || _snapshot.isFinished) return;
    if (_scrolledTo == _snapshot.stepIndex) return;

    _scrolledTo = _snapshot.stepIndex;

    // Дерево на этот момент ещё не перестроено: ключ висит на карточке
    // предыдущего шага. Ждём кадр — иначе прокрутка уедет на шаг назад.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_steps.hasClients) return;

      final card = _activeCard.currentContext;
      if (card != null) {
        Scrollable.ensureVisible(
          card,
          alignment: 0,
          duration: AppDuration.base,
          curve: AppCurves.out,
        );
        return;
      }

      // Карточка ещё не построена — список унесли далеко от текущего шага.
      // Тогда прежняя оценка по высоте свёрнутой карточки: она приводит
      // достаточно близко, а точное место найдётся на следующей смене шага.
      final target = (_snapshot.stepIndex * _StepCard.collapsedHeight)
          .clamp(0.0, _steps.position.maxScrollExtent);
      _steps.animateTo(target,
          duration: AppDuration.base, curve: AppCurves.out);
    });
  }

  /// Идёт ли заваривание прямо сейчас.
  ///
  /// «Идёт» — это и пауза тоже: человек, поставивший на паузу, чтобы долить
  /// чайник, заваривания не бросал.
  bool get _brewing => _engine.isStarted && !_snapshot.isFinished;

  /// Останавливает заваривание насовсем — это и есть «Прервать».
  ///
  /// Одного `reset()` мало. Он обнуляет метки времени в движке, но тикер
  /// перерисовки после него крутится вхолостую — и `dispose()` уходящего
  /// экрана падает на живом тикере, — а отложенный переход на оценку
  /// остаётся заведённым, хотя оценивать уже нечего: заваривание прервали,
  /// а не доиграли. Запись об идущем заваривании стирается здесь же — иначе
  /// плашка на «Рецептах» продолжала бы отсчёт, которого больше нет.
  void _abort() {
    _toRating?.cancel();
    _toRating = null;
    _engine.reset();
    _stopFrames();
    _forget();
    setState(() => _live.value = _engine.snapshot());
  }

  /// «Прервать» на паузе: вопрос — и рецепт снова ждёт старта.
  ///
  /// Экран остаётся на месте. Прерывают чаще всего, чтобы начать заново —
  /// рано нажали «Смолол, начинаем», пролили мимо, — и уводить человека с
  /// рецепта, к которому он тут же вернётся, незачем.
  Future<void> _askAbort() async {
    if (!await confirmBrewAbort(context)) return;
    if (!mounted) return;

    _abort();
  }

  void _toggle() {
    if (!_engine.isStarted) {
      _engine.start();
      _saveStartedVersion();
    } else if (_snapshot.status == BrewStatus.paused) {
      _engine.resume();
    } else {
      _engine.pause();
    }
    _refresh();
    _remember();
  }

  /// Кадры идут только у идущего заваривания.
  ///
  /// До старта, на паузе, у шага, который ждёт человека, и после финала
  /// перерисовывать нечего, а ждать человека можно долго — тикер всё это
  /// время сажал бы батарею впустую.
  void _syncFrames() {
    if (_snapshot.isRunning) {
      _startFrames();
    } else {
      _stopFrames();
    }
  }

  void _startFrames() {
    if (!_frames.isActive) _frames.start();
  }

  void _stopFrames() {
    if (_frames.isActive) _frames.stop();
  }

  void _skip() {
    _engine.skipCurrentStep();
    _refresh();
    _remember();
  }

  /// «Сделал»: шаг, который ждал человека, закончен — время идёт дальше.
  void _confirm() {
    _engine.confirmCurrentStep();
    _refresh();
    _remember();
  }

  /// Пересчёт исходного рецепта на [water] мл для кофемолки человека.
  ///
  /// Деление, с которого считается новый помол, — то же, что строка
  /// параметров показывает для исходного рецепта: клики рецепта, если он
  /// записан на этой же кофемолке, иначе перевод его крупности на её шкалу.
  ///
  /// Шкала — та же, по которой написан помол на экране: своей кофемолки
  /// (с сервера или встроенная), а без неё — эталонной Comandante C40. Раньше
  /// без шкалы пересчёт не знал микронов деления, и у воронки клики стояли на
  /// месте при любом объёме — об этом и спросил владелец 04.11.
  ScaledRecipe _scaleTo(int water) => _scaleFrom(_scaleSource, water);

  ScaledRecipe _scaleFrom(RecipeData source, int water,
      {bool replayLegacyDilution = false}) {
    final texts = AppLocalizations.of(context);
    final grinder = ref.read(grinderStateProvider).primary;
    final target = grinder ?? referenceGrinder;
    final base = _grindOf(
        source, grinder, texts, ref.read(grindDescriptorsProvider).valueOrNull);

    return scaleRecipe(
      base: source,
      water: water,
      replayLegacyDilution: replayLegacyDilution,
      profile: _profile!,
      scale: target.knownModes,
      baseClick: base.isDivision ? base.value : null,
      grinderId: target.id,
      labels: ScaleLabels(
        splitWait: texts.brewScaleSplitWait,
        dilute: texts.brewScaleDilute,
        diluteCold: texts.brewScaleDiluteCold,
      ),
    );
  }

  RecipeData _resolveScaleSource() {
    final recipe = widget.recipe;
    if (recipe.scaleBasis != null || recipe.packId == 0) {
      return scalingSource(recipe);
    }

    final reference = RecipeService.cachedBaseRecipe(recipe.device);
    final candidates = [
      if (reference != null) reference,
      for (final group in ref.read(recipesListProvider).groups)
        if (group.packId == recipe.packId && group.method == recipe.device)
          for (final version in group.versions.reversed)
            if (!version.draft) version.recipe,
    ];
    return recoverScaleSource(
      recipe,
      candidates.where((candidate) => canScaleRecipe(candidate, _profile)),
      (candidate, water) => _scaleFrom(scalingSource(candidate), water,
              replayLegacyDilution: true)
          .recipe,
    );
  }

  String? _openedGrindStep(AppLocalizations texts) {
    final reading = _grindOf(
        widget.recipe,
        ref.read(grinderStateProvider).primary,
        texts,
        ref.read(grindDescriptorsProvider).valueOrNull);
    return reading.isDivision ? reading.value : null;
  }

  /// Вода с единицей: «500 мл», у эспрессо — «72 г» (вес в чашке).
  String _waterLabel(AppLocalizations texts, int water) =>
      _template == BrewTemplate.shot
          ? texts.unitGrams('$water')
          : texts.unitMillilitres('$water');

  /// Со стартом заваривания: отметить, что по рецепту заваривают, а если
  /// рецепт ещё не свой — сохранить его. Один раз на заваривание.
  ///
  /// Три случая.
  ///
  /// Свой сохранённый рецепт как есть — он уже лежит на сервере, и трогать
  /// его незачем: у него только сдвигается дата последнего заваривания.
  /// Именно так выглядит повтор: карточка та же, дата новая.
  ///
  /// Рецепт пересчитали на другой объём (это правка) или заваривают
  /// справочный рецепт метода (он общий, и под пачку нужна своя копия) —
  /// версия сохраняется. Но только если такой у человека ещё нет: вчерашняя
  /// копия справочного рецепта и сегодняшняя — один и тот же рецепт, и
  /// заводить вторую незачем (`saveBrewedVersion`). Заваривание отмечается
  /// уже на сохранённой версии.
  ///
  /// Правку из конструктора заварили, не сохранив, — она остаётся черновиком,
  /// как и была задумана: сохранять за человека то, что он не сохранил, экран
  /// не станет. Отметка о заваривании исходной версии при этом не ставится —
  /// заваривали не её.
  ///
  /// Не ждём: таймер уже пошёл, а версия нужна только оценке через минуты.
  /// Без сети версия встаёт в очередь и сразу получает местный номер, отметка
  /// — следом за ней; отказ сервера оставляет оценку исходному рецепту —
  /// заваривание из-за этого не останавливается. Справочный рецепт экран
  /// оценки в таком случае сохранит сам.
  void _saveStartedVersion() {
    if (_savedVersion != null) return;

    final service = ref.read(recipeServiceProvider);
    final startedAt = DateTime.now();
    final scaled = _scaled;
    final pack = widget.pack;
    final reference = widget.recipe.packId == 0 && pack != null;

    if (scaled == null && !reference) {
      // Справочный рецепт без пачки отметить не на чем: владельца у него нет.
      if (widget.recipe.packId == 0) return;

      if (_isUnsavedEdit()) {
        // Черновик поднимается наверх списка с сегодняшней датой — это
        // самое свежее, что человек заваривал.
        unawaited(RecipeDrafts.remember(
          copyRecipe(widget.recipe)..date = startedAt.toUtc().toIso8601String(),
        ).then((_) => LibraryRevision.bump()));
        return;
      }

      unawaited(service.recordBrew(widget.recipe.id, startedAt: startedAt));
      return;
    }

    final version = copyRecipe(scaled?.recipe ?? widget.recipe);
    // Копия справочного рецепта — под пачку, с которой пришли: владелец
    // рецепта определяется только через неё, и без пачки сервер копию не
    // примет. Раньше пересчитанный справочный рецепт уходил без неё — и не
    // сохранялся вовсе: оценку получала копия исходных 250 мл.
    if (version.packId == 0 && pack != null) version.packId = pack.packId;

    final key = _brewKey;
    _savedVersion = service.saveBrewedVersion(version).then<RecipeData?>(
      (id) {
        // Номер версии — в запись об идущем заваривании: к оценке могут
        // прийти уже с другого экрана, и ей нужна эта версия, а не исходная.
        _savedId = id;
        ActiveBrews.markSavedVersion(key, id);
        unawaited(service.recordBrew(id, startedAt: startedAt));
        return version..id = id;
      },
    ).catchError((Object _) => null);
  }

  /// Экран открыт правкой, которую не сохранили: у сохранённой версии с тем
  /// же номером другие числа или шаги.
  ///
  /// Так приходят из конструктора: поправили помол и нажали «Заварить», не
  /// нажимая «Сохранить». Номер у такой правки — той версии, от которой её
  /// вели, и отметить заваривание по номеру значило бы записать его рецепту,
  /// которым не заваривали.
  ///
  /// Сверяется со списком «Рецептов»: он держит сохранённые версии. Версии с
  /// таким номером в списке нет (список не загружен, рецепт открыт по ссылке)
  /// — считаем рецепт сохранённым: так бывает куда чаще.
  bool _isUnsavedEdit() {
    final id = widget.recipe.id;
    for (final group in ref.read(recipesListProvider).groups) {
      for (final version in group.versions) {
        if (version.recipe.id != id || version.draft) continue;
        return recipeFingerprint(version.recipe) !=
            recipeFingerprint(widget.recipe);
      }
    }
    return false;
  }

  /// Ставит рецепт на [water] мл — или возвращает исходный.
  ///
  /// Только до старта: пересобранный движок начинает с первого шага, а у
  /// идущего заваривания вода уже в воронке.
  void _applyWater(int water) {
    if (_engine.isStarted) return;

    setState(() {
      _scaled = water == widget.recipe.water ? null : _scaleTo(water);
      // Новый объём — новая правка: со следующим стартом сохранится уже она.
      _savedVersion = null;
      _savedId = null;
      _engine = BrewEngine(steps: brewStepsOf(_recipe));
      _live.value = _engine.snapshot();
      _scrolledTo = null;
      _shownSecond = -1;
    });

    // Шаги теперь другие, и список — с первого: до старта текущий шаг —
    // первый, а прокрутка, оставшаяся от прежнего списка, прятала его.
    if (_steps.hasClients) _steps.jumpTo(0);
  }

  /// Шторка «Сколько воды» (вариант 1 витрины).
  Future<void> _openWaterSheet() async {
    final texts = AppLocalizations.of(context);
    final water = await showWaterScaleSheet(
      context,
      values: scaleWheelValues(_scaleSource, _profile!, current: _recipe.water),
      baseWater: widget.recipe.water,
      current: _recipe.water,
      unit: _template == BrewTemplate.shot
          ? texts.builderGram
          : texts.builderMillilitre,
      preview: _scaleTo,
      previousGrindStep: _openedGrindStep(texts),
    );

    if (water == null || !mounted || water == _recipe.water) return;
    _applyWater(water);
  }

  /// Открывает оценку поверх завершённого рецепта, сохраняя его шаги.
  Future<void> _rate() async {
    if (_openingRating ||
        !_snapshot.isFinished ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    _openingRating = true;
    _ratingOffered = true;
    _toRating?.cancel();
    _toRating = null;
    ScreenWake.keepAwake(false);

    try {
      final saved = await _savedVersion;
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      _forget();
      await context.router.push(RatingRoute(
        recipe: copyRecipe(saved ?? widget.recipe),
        pack: widget.pack,
      ));
    } finally {
      _openingRating = false;
    }
  }

  /// Правка рецепта. Отдельного экрана рецепта больше нет — этот и есть
  /// рецепт, поэтому «Править» живёт здесь, в шапке.
  ///
  /// Пересчитанный рецепт — это уже правка: конструктор открывается в
  /// режиме поправки, как после жалоб на вкус. Изменения помечены точками,
  /// «Отменить» возвращает исходный, «Сохранить» — новая версия.
  void _edit() {
    final scaled = _scaled;
    if (scaled != null) {
      final texts = AppLocalizations.of(context);
      context.router.push(RecipeBuilderRoute(
        recipe: copyRecipe(scaled.recipe),
        pack: widget.pack,
        original: widget.recipe,
        correctionLabel: _waterLabel(texts, scaled.water),
      ));
      return;
    }
    context.router.push(
      RecipeBuilderRoute(recipe: widget.recipe, pack: widget.pack),
    );
  }

  /// Вернулись к брошенному завариванию (S09/S10).
  ///
  /// Короткий метод: «столько кофе уже не стоит на месте» и три исхода —
  /// заново, продолжить, считать законченным. Длинный (колд брю) — другой
  /// смысл: «прошло 13 часов» там не ошибка, а норма, и предлагать «начать
  /// заново» значит предложить ещё двенадцать часов.
  Widget _resume() {
    final long = widget.recipe.time > 3600;
    final finishedWhileAway = _engine.snapshot().isFinished;
    final steps = _engine.steps;
    final stepLabel =
        steps[_snapshot.stepIndex.clamp(0, steps.length - 1)].label;

    return Scaffold(
      appBar: AppBar(
        title: Text(_methodName(), style: context.texts.bodySmall),
      ),
      bottomNavigationBar: const AppBottomNav(),
      body: _ResumeScreen(
        awayFor: _awayFor,
        stepLabel: stepLabel,
        long: long,
        finished: finishedWhileAway,
        onRestart: () {
          _engine.reset();
          _stopFrames();
          _forget();
          setState(() {
            _showResume = false;
            _live.value = _engine.snapshot();
          });
        },
        onContinue: () {
          // Время шло по настенным часам, и движок уже всё посчитал:
          // продолжить — значит просто посмотреть на текущее состояние.
          setState(() => _showResume = false);
          _refresh();
        },
        onFinish: () {
          _engine.finish();
          _showResume = false;
          _refresh();
          _remember();
          _rate();
        },
      ),
    );
  }

  /// Шаблон экрана: чем определяется конец шага у этого метода.
  BrewTemplate get _template {
    String waterMeaning = 'poured';
    String groupSlug = '';

    for (final group in ref.read(brewMethodsProvider).grouped) {
      for (final method in group.methods) {
        if (method.slug == widget.recipe.device) {
          waterMeaning = method.waterMeaning;
          groupSlug = group.slug;
        }
      }
    }

    return resolveBrewTemplate(
      widget.recipe,
      waterMeaning: waterMeaning,
      methodGroup: groupSlug,
    );
  }

  /// Состояние прибора к текущему шагу: «Клапан закрыт», «Перевёрнут».
  ///
  /// Считается по пройденным шагам: состояние ставит последний из них,
  /// у чьего типа в справочнике непустой device_state. Шаг живёт пять
  /// секунд, состояние — минуту, поэтому строка закреплена, а не мелькает.
  String _deviceState() {
    final reference = ref.watch(stepTypesProvider).valueOrNull;
    if (reference == null) return '';

    var state = '';
    final upTo = _snapshot.stepIndex.clamp(0, _engine.steps.length - 1);
    for (var i = 0; i <= upTo; i++) {
      final type = reference.bySlug(_engine.steps[i].type.wireName);
      if (type != null && type.deviceState.isNotEmpty) state = type.deviceState;
    }
    return state;
  }

  @override
  Widget build(BuildContext context) {
    final steps = _engine.steps;

    if (steps.isEmpty) return _empty();

    if (_showResume) return _resume();

    // Следим за справочником: шаблон и состояние прибора приезжают с ним.
    ref.watch(brewMethodsProvider);

    // Типы шагов: значок и описание шага владелец правит в кабинете, и
    // приезжают они этим справочником. Не приехал — рисуем по типу шага.
    final stepTypes = ref.watch(stepTypesProvider).valueOrNull;

    // Сменили кофемолку, пока рецепт пересчитан, — клики пересчитываются
    // под новую шкалу. После старта шаги уже не трогаем.
    ref.listen(
      grinderStateProvider
          .select((state) => (state.primary?.id, state.primary?.modes.length)),
      (_, __) {
        final scaled = _scaled;
        if (scaled != null && !_engine.isStarted) _applyWater(scaled.water);
      },
    );

    final texts = AppLocalizations.of(context);
    final currentIndex = _snapshot.stepIndex.clamp(0, steps.length - 1);
    final current = steps[currentIndex];
    final params = _params(texts);
    final template = _template;
    final deviceState = template == BrewTemplate.valve ? _deviceState() : '';

    // Воду можно поменять до старта и у любого прибора с профилем. Как
    // именно — решает профиль: у эспрессо «больше» значит ещё шот, у
    // аэропресса — концентрат с доливкой, у воронки — пересчёт слоя.
    final canScale =
        !_engine.isStarted && canScaleRecipe(widget.recipe, _profile);
    final scaled = _scaled;

    // С долгого шага можно уйти, и экран говорит об этом сам: настаивание
    // на четыре минуты или на двенадцать часов никто не обязан высиживать.
    // Только пока шаг идёт: на паузе и у шага, который ждёт человека, часы
    // стоят, и уходить не от чего.
    final canLeave = _snapshot.isRunning && isLongWait(current);

    return Scaffold(
      appBar: AppBar(
        // Уход ничего не спрашивает и ничего не стирает: заваривание идёт
        // дальше, а вернуться к нему можно с плашки на «Рецептах» или открыв
        // этот же рецепт снова.
        leading: IconButton(
          onPressed: () => context.router.maybePop(),
          icon: const AppIcon(AppIcons.uiBack, size: AppSizes.icon24),
          tooltip: texts.back,
        ),
        // Название прибора крупно: его читают от кофемолки, боком, и
        // мелкая подпись для этого не годится. Номер шага уехал в строку
        // параметров — там он рядом с числами, которые сверяют вместе с ним.
        title: Text(
          _methodName(),
          style: context.texts.titleMedium,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          // Кофемолка стоит в шапке, а не только пунктиром под числом помола.
          // Пунктир отвечает на вопрос «а это можно нажать» лишь тому, кто
          // уже его задал; кнопка с названием отвечает на другой, который
          // задают у чайника: «в чьих щелчках мне сейчас показывают».
          const GrinderButton(compact: true),
          IconButton(
            onPressed: _edit,
            icon: const AppIcon(AppIcons.uiEdit, size: AppSizes.icon24),
            tooltip: texts.brewEditRecipe,
          ),
        ],
        // Строка не меняется вместе с состоянием: она отвечает на вопрос
        // «не сбился ли я», а он одинаков и до старта, и на третьем проливе.
        // Меняющаяся справка заставляет её перечитывать каждый раз.
        bottom: params.isEmpty
            ? null
            : _ParamsStrip(
                params: params,
                step: texts.brewStepOf(currentIndex + 1, steps.length),
                // Помол — единственное из четырёх чисел, которое зависит не
                // от рецепта, а от кофемолки человека. Уходить за ней на
                // вкладку профиля посреди пролива невозможно: вода уже в
                // воронке. Отсюда и возврат сам пересчитает щелчки —
                // строка смотрит за состоянием кофемолки.
                onGrinderTap: () =>
                    context.router.push(const GrinderSelectRoute()),
                // Вода нажимается до старта: шторка с барабаном, и экран
                // пересчитан под выбранный объём (вариант 1 витрины).
                onWaterTap: canScale ? _openWaterSheet : null,
                changed: scaled == null
                    ? const {}
                    : {
                        _StripItem.water,
                        if (scaled.dose != widget.recipe.load) _StripItem.dose,
                        // Сравниваются подписи, а не строки сервера: «14.0»
                        // шкалы и «14» рецепта — одно деление, и подсветка
                        // «помол поменялся» на них врала.
                        if (scaled.grindStep != null &&
                            grinderDivisionLabel(scaled.grindStep!) !=
                                grinderDivisionLabel(
                                    _openedGrindStep(texts) ?? ''))
                          _StripItem.grind,
                        if (scaled.recipe.temperature !=
                            widget.recipe.temperature)
                          _StripItem.temperature,
                      },
              ),
      ),
      bottomNavigationBar: const AppBottomNav(),
      body: Column(
        children: [
          if (deviceState.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s5,
                vertical: AppSpacing.s2,
              ),
              color: context.colors.secondaryContainer,
              child: Row(
                children: [
                  AppIcon(
                    AppIcons.uiInfo,
                    size: AppSizes.icon20,
                    color: context.colors.primary,
                  ),
                  const SizedBox(width: AppSpacing.s2),
                  Text(
                    deviceState,
                    style: context.texts.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          // До старта — на что пересчитано и как вернуть. После старта
          // плашка уходит: место нужно рамке и шагам, а новые числа и так
          // стоят в строке параметров.
          if (scaled != null && !_engine.isStarted)
            _ScaledBar(
              previousWater: widget.recipe.water,
              scaled: scaled,
              water: _waterLabel(texts, scaled.water),
              // Край шкалы — у той кофемолки, чьими кликами написан помол:
              // своей, а без неё — эталонной.
              grinderName:
                  (ref.watch(grinderStateProvider).primary ?? referenceGrinder)
                      .name,
              onUndo: () => _applyWater(widget.recipe.water),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.s5,
              AppSpacing.s2,
              AppSpacing.s5,
              AppSpacing.s2,
            ),
            child: _BrewFrame(
              step: current,
              snapshot: _snapshot,
              live: _live,
              params: params,
              template: template,
              stepTypes: stepTypes,
            ),
          ),
          // Появляется и уходит плавно: список шагов под ней сдвигается, и
          // рывок на смене шага читался бы как сбой.
          AnimatedSize(
            duration: AppDuration.base,
            curve: AppCurves.out,
            alignment: Alignment.topCenter,
            child: canLeave
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.s5,
                      0,
                      AppSpacing.s5,
                      AppSpacing.s2,
                    ),
                    child: _LeaveHint(
                      onTap: () =>
                          context.router.navigate(const RecipesRoute()),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
          Expanded(
            child: _StepList(
              preparationDevice: !_engine.isStarted &&
                      widget.recipe.packId != 0 &&
                      !steps.any((s) => s.id.startsWith('prep-')) &&
                      _profile != null
                  ? widget.recipe.device
                  : null,
              controller: _steps,
              steps: steps,
              snapshot: _snapshot,
              activeCard: _activeCard,
              stepTypes: stepTypes,
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.s5,
                AppSpacing.s2,
                AppSpacing.s5,
                AppSpacing.s4,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: AppButton(
                      label: switch (_snapshot.status) {
                        // До старта кнопка подтверждает подготовку, а не
                        // запускает таймер: рамка над ней просит смолоть,
                        // и «Начать» отвечало бы не на тот вопрос.
                        BrewStatus.idle => params.hasPrep
                            ? texts.brewGrindAndStart
                            : texts.brewStart,
                        BrewStatus.running => texts.brewPause,
                        BrewStatus.paused => texts.brewResume,
                        // Шаг ждёт человека — и главная кнопка отвечает на
                        // вопрос «куда нажимать, когда сделал». Раньше на
                        // этом месте стояла «Пауза» при стоящем таймере.
                        BrewStatus.awaitingUser => texts.brewDidIt,
                        // Заваривание кончилось — дальше оценка, а не тупик.
                        // Кнопка «Готово», которая ничего не делает, была
                        // концом пути: рецепт заварен и забыт.
                        BrewStatus.finished => texts.brewRate,
                      },
                      icon: switch (_snapshot.status) {
                        BrewStatus.finished => AppIcons.uiStar,
                        BrewStatus.running => AppIcons.uiPause,
                        BrewStatus.awaitingUser => AppIcons.uiCheck,
                        _ => AppIcons.uiPlay,
                      },
                      onPressed: switch (_snapshot.status) {
                        BrewStatus.finished => _rate,
                        BrewStatus.awaitingUser => _confirm,
                        _ => _toggle,
                      },
                    ),
                  ),
                  if (_brewing) ...[
                    const SizedBox(width: AppSpacing.s3),
                    if (_snapshot.status == BrewStatus.paused)
                      // На паузе вторая кнопка — «Прервать». Уход с экрана
                      // заваривание больше не останавливает, значит остановить
                      // его должно быть чем: сначала пауза, потом это слово —
                      // так случайным касанием отсчёт не стереть.
                      AppButton(
                        key: const ValueKey('brew-abort'),
                        label: texts.brewAbort,
                        kind: AppButtonKind.secondary,
                        block: false,
                        onPressed: _askAbort,
                      )
                    else
                      AppButton(
                        // У усилия и признака конец шага определяет человек,
                        // а не секундомер, — и кнопка называет это действие,
                        // а не извиняется словом «пропустить».
                        label: brewSkipLabel(texts, current),
                        icon: AppIcons.uiForward,
                        kind: AppButtonKind.secondary,
                        block: false,
                        onPressed: _skip,
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Числа рецепта для строки и для рамки до старта.
  ///
  /// Помол переводится в деления основной кофемолки (пункт 8): у человека
  /// мельниц может быть две, и показать он хочет свою шкалу, а не слово из
  /// справочника. Без выбранной кофемолки остаётся слово и приглашение её
  /// выбрать — прятать помол нельзя, до пункта 8 он только словом и был.
  BrewParams _params(AppLocalizations texts) {
    // Справочник крупности может не успеть приехать — тогда на месте помола
    // останется slug из рецепта. Некрасиво, но честно; пустое место
    // читалось бы как «помол неизвестен».
    final reference = ref.watch(grindDescriptorsProvider).valueOrNull;
    final grinder = ref.watch(grinderStateProvider).primary;

    var params = BrewParams.of(
      texts,
      _recipe,
      grind: _grindOf(_recipe, grinder, texts, reference),
      inCup: _template == BrewTemplate.shot,
    );

    // Заходы: мелют и закладывают по одному, поэтому «2 × 18 г», а не 36 г —
    // корзина на 36 г не рассчитана.
    final scaled = _scaled;
    if (scaled != null && scaled.runs > 1) {
      final dose = '${scaled.runs} × '
          '${texts.unitGrams(formatAmount(scaled.dosePerRun))}';
      params = params.copyWith(
        dose: dose,
        prepValue: params.hasPrep
            ? [dose, params.grind].whereType<String>().join(' · ')
            : null,
      );
    }

    // Пересчёт сдвинул помол — под кликами подписано, сколько было: молоть
    // будут по новому числу, а сверять — со старой привычкой. У аэропресса,
    // эспрессо и прочих помол прежний (нового деления нет) — и «было 42»
    // под теми же 42 кликами только путало бы.
    final was = scaled == null ? null : _openedGrindStep(texts);
    final now = scaled?.grindStep;
    if (scaled == null ||
        was == null ||
        now == null ||
        grinderDivisionLabel(now) == grinderDivisionLabel(was)) {
      return params;
    }
    return params.withPrepHint(
      [params.prepHint, texts.brewScaledWas(grinderDivisionLabel(was))]
          .whereType<String>()
          .join(' · '),
    );
  }

  /// Помол [recipe] в делениях кофемолки человека.
  GrindReading _grindOf(
    RecipeData recipe,
    Grinder? grinder,
    AppLocalizations texts,
    List<GrindDescriptor>? reference,
  ) =>
      grindReading(
        descriptorSlug: recipe.grindDescriptor,
        reference: reference ?? const [],
        recipeGrinderId: recipe.grinderId,
        recipeGrindStep: recipe.grindStep,
        grinder: grinder,
        texts: texts,
      );

  /// Название метода человеческим языком, если рецепт его знает.
  String _methodName() {
    if (widget.recipe.title.isNotEmpty) return widget.recipe.title;
    return widget.pack?.packName ?? widget.recipe.device;
  }

  /// Рецепт без шагов проигрывать нечего.
  ///
  /// Так бывает у исторических записей и у рецепта, собранного конструктором
  /// с ошибкой. Раньше экран в этом случае показывал пустую полосу прогресса
  /// и кнопку «Начать», которая ничего не начинала.
  Widget _empty() {
    final texts = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => context.router.maybePop(),
          icon: const AppIcon(AppIcons.uiBack, size: AppSizes.icon24),
          tooltip: texts.back,
        ),
        title: Text(texts.brewTitle),
      ),
      bottomNavigationBar: const AppBottomNav(),
      body: AppState(
        icon: AppIcons.stateError,
        title: texts.brewNoSteps,
        description: texts.brewNoStepsNote,
        isError: true,
        primaryAction: AppButton(
          label: texts.back,
          kind: AppButtonKind.secondary,
          onPressed: () => context.router.maybePop(),
        ),
      ),
    );
  }
}

/// Постоянная строка параметров под шапкой.
///
/// Четыре числа, которые нельзя перепутать: доза, помол, вода, температура.
/// Порядок — порядок действий: сначала то, что взвешивают и мелют, потом то,
/// что наливают. `FittedBox` вместо переноса: строка обязана остаться одной
/// строкой, а на узком экране лучше уменьшить кегль, чем спрятать число.
class _ParamsStrip extends StatelessWidget implements PreferredSizeWidget {
  const _ParamsStrip({
    required this.params,
    required this.step,
    this.onGrinderTap,
    this.onWaterTap,
    this.changed = const {},
  });

  final BrewParams params;

  /// Сменить кофемолку, не уходя с рецепта.
  final VoidCallback? onGrinderTap;

  /// Сколько воды: шторка с барабаном. null — вода не нажимается (идёт
  /// заваривание или прибор не пересчитывается).
  final VoidCallback? onWaterTap;

  /// Какие числа поменял пересчёт — они выделены цветом.
  final Set<_StripItem> changed;

  /// «шаг 2 из 5» — уехал сюда из шапки, к числам, с которыми его и сверяют.
  final String step;

  /// Кегль крупный намеренно: строку читают мельком, от кофемолки, боком —
  /// подпись в двенадцать пунктов для этого мелка. Тише содержимого она
  /// остаётся не размером, а цветом значков и отсутствием поверхности.
  static const double _height = 58;

  @override
  Size get preferredSize => const Size.fromHeight(_height);

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);

    final items = <({
      _StripItem item,
      String icon,
      String value,
      Color color,
      VoidCallback? onTap,
      String action,
    })>[
      if (params.dose != null)
        (
          item: _StripItem.dose,
          icon: AppIcons.metricDose,
          value: params.dose!,
          color: context.metrics.dose,
          onTap: null,
          action: '',
        ),
      if (params.grind != null)
        (
          item: _StripItem.grind,
          icon: AppIcons.metricGrind,
          value: params.grind!,
          color: context.metrics.grind,
          onTap: onGrinderTap,
          action: texts.packsChangeGrinder,
        ),
      if (params.water != null)
        (
          item: _StripItem.water,
          icon: AppIcons.metricWater,
          value: params.water!,
          color: context.metrics.water,
          onTap: onWaterTap,
          action: texts.brewWaterChange,
        ),
      if (params.temperature != null)
        (
          item: _StripItem.temperature,
          icon: AppIcons.metricTemperature,
          value: params.temperature!,
          color: context.metrics.temperature,
          onTap: null,
          action: '',
        ),
    ];

    return Container(
      height: _height,
      width: double.infinity,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s5),
      // Черта снизу, а не сверху: шапка в этом приложении прозрачная и лежит
      // на той же бумаге, что и содержимое, — линия нужна там, где строка
      // заканчивается и начинается заваривание.
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.palette.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) const SizedBox(width: AppSpacing.s4),
                    _Param(
                      key: ValueKey('brew-param-${items[i].item.name}'),
                      icon: items[i].icon,
                      value: items[i].value,
                      color: items[i].color,
                      onTap: items[i].onTap,
                      actionLabel: items[i].action,
                      changed: changed.contains(items[i].item),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.s3),
          Text(step, style: context.texts.bodySmall),
        ],
      ),
    );
  }
}

/// Числа строки параметров — чтобы назвать, какие из них поменял пересчёт.
enum _StripItem { dose, grind, water, temperature }

/// Плашка над рамкой: «Пересчитано на 500 мл · было 250 · Вернуть» и
/// предупреждения пересчёта.
///
/// Того же тона, что строка состояния прибора: это справка о рецепте на
/// экране, а не тревога. Предупреждения — тихими строками со значком.
class _ScaledBar extends StatelessWidget {
  const _ScaledBar({
    required this.previousWater,
    required this.scaled,
    required this.water,
    required this.grinderName,
    required this.onUndo,
  });

  final int previousWater;
  final ScaledRecipe scaled;

  /// Выбранная вода с единицей: «500 мл», у эспрессо «72 г».
  final String water;
  final String grinderName;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    final head = texts.brewScaledTo(water);
    final at = head.indexOf(water);
    final strong = TextStyle(
      fontWeight: FontWeight.w600,
      color: context.colors.onSurface,
    );

    return Container(
      key: const ValueKey('brew-scaled-bar'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s5,
        AppSpacing.s1,
        AppSpacing.s3,
        AppSpacing.s1,
      ),
      color: context.colors.secondaryContainer,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AppIcon(
                AppIcons.metricWater,
                size: AppSizes.icon20,
                color: context.metrics.water,
              ),
              const SizedBox(width: AppSpacing.s2),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    style: context.texts.bodySmall,
                    children: [
                      if (at < 0)
                        TextSpan(text: head)
                      else ...[
                        TextSpan(text: head.substring(0, at)),
                        TextSpan(text: water, style: strong),
                        TextSpan(text: head.substring(at + water.length)),
                      ],
                      TextSpan(
                        text: ' · ${texts.brewScaledWas('$previousWater')}',
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton(
                onPressed: onUndo,
                child: Text(texts.brewScaleUndo),
              ),
            ],
          ),
          // Строки «Начнёте — сохранится новой версией рецепта» здесь больше
          // нет: владелец назвал её бесполезной (04.11). Пересчитанный рецепт
          // по-прежнему ложится новой версией со стартом — это видно в
          // истории, и предупреждать об этом заранее незачем.
          if (scaled.warnings.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(
                right: AppSpacing.s2,
                bottom: AppSpacing.s1,
              ),
              child: ScaleWarningList(
                warnings: scaled.warnings,
                grinderName: grinderName,
              ),
            ),
        ],
      ),
    );
  }
}

/// Одно число строки параметров.
///
/// Нажимаемое подчёркнуто пунктиром, а не залито и не обведено рамкой: строка
/// стоит под шапкой узкой полосой, и любая поверхность внутри неё читалась бы
/// как вторая шапка. Пунктир — самый тихий знак «сюда можно нажать», который
/// не меняет высоту строки.
class _Param extends StatelessWidget {
  const _Param({
    super.key,
    required this.icon,
    required this.value,
    required this.color,
    required this.onTap,
    required this.actionLabel,
    this.changed = false,
  });

  final String icon;
  final String value;
  final Color color;
  final VoidCallback? onTap;

  /// Число поменял пересчёт на другой объём воды.
  final bool changed;

  /// Что произойдёт по нажатию — для голосового помощника.
  final String actionLabel;

  @override
  Widget build(BuildContext context) {
    final number = Text(
      value,
      // Цифры обычные, не равной ширины: «15 г» не тикает, а узкая единица
      // в равной клетке оставляла посреди числа дыру.
      style: context.texts.titleMedium?.copyWith(
        color: changed ? context.colors.primary : context.colors.onSurface,
        fontWeight: FontWeight.w600,
      ),
    );

    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(icon, size: AppSizes.icon24, color: color),
        const SizedBox(width: AppSpacing.s1),
        if (onTap == null)
          number
        else
          Container(
            decoration: BoxDecoration(
              border: Border(
                  bottom: BorderSide(color: color, width: AppStroke.thick)),
            ),
            child: number,
          ),
      ],
    );

    if (onTap == null) return row;

    return Semantics(
      button: true,
      label: actionLabel,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.small,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s1),
          child: row,
        ),
      ),
    );
  }
}

/// «Можно выйти из рецепта» — на долгом шаге, под рамкой.
///
/// Владелец: «если шаг идёт долго, надо подсвечивать, что из рецепта можно
/// выйти». Без этой строки про уход никто не узнает: экран с бегущим
/// таймером выглядит так, будто держит отсчёт на себе, и его боятся закрыть.
///
/// Строка нажимается и уводит на «Рецепты» — туда, где заваривание будет
/// ждать плашкой: обещание «вернётесь оттуда» проверяется одним касанием.
class _LeaveHint extends StatelessWidget {
  const _LeaveHint({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);

    return Material(
      key: const ValueKey('brew-leave-hint'),
      // Того же тона, что метка «пока не скажете сделал» на шаге: справка о
      // заваривании, а не тревога.
      color: context.colors.primary.withValues(alpha: 0.12),
      borderRadius: AppRadius.medium,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.medium,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s3,
            vertical: AppSpacing.s2,
          ),
          child: Row(
            children: [
              AppIcon(
                // Значок вкладки «Рецепты»: там заваривание и будет ждать.
                AppIcons.uiHistory,
                size: AppSizes.icon20,
                color: context.colors.primary,
              ),
              const SizedBox(width: AppSpacing.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      texts.brewCanLeave,
                      style: context.texts.bodySmall?.copyWith(
                        color: context.colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(texts.brewCanLeaveNote,
                        style: context.texts.labelSmall),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.s2),
              AppIcon(
                AppIcons.uiForward,
                size: AppSizes.icon20,
                color: context.colors.secondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Вернулись к брошенному завариванию: три исхода, а не два (S09/S10).
class _ResumeScreen extends StatelessWidget {
  const _ResumeScreen({
    required this.awayFor,
    required this.stepLabel,
    required this.long,
    required this.finished,
    required this.onRestart,
    required this.onContinue,
    required this.onFinish,
  });

  final Duration awayFor;
  final String stepLabel;

  /// Метод на часы: колд брю, колд дрип. «Начать заново» тут не предлагаем.
  final bool long;

  /// Заваривание доиграло, пока нас не было.
  final bool finished;

  final VoidCallback onRestart;
  final VoidCallback onContinue;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    final away = brewAwayLabel(texts, awayFor);

    if (long) {
      // Колд брю: «прошло 13 часов» — норма. Не «вы бросили», а «уже готово».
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
                AppIcon(AppIcons.uiCheck,
                    size: AppSizes.icon20, color: context.colors.primary),
                const SizedBox(width: AppSpacing.s3),
                Expanded(
                  child: Text(
                    finished
                        ? texts.brewSteepingOver
                        : texts.brewSteepingGoes(away),
                    style: context.texts.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.s6),
          AppButton(
            label: finished ? texts.brewToRemainingSteps : texts.brewResume,
            icon: AppIcons.uiPlay,
            onPressed: onContinue,
          ),
          const SizedBox(height: AppSpacing.s3),
          AppButton(
            label: texts.brewCallItFinished,
            kind: AppButtonKind.secondary,
            onPressed: onFinish,
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s5,
        AppSpacing.s4,
        AppSpacing.s5,
        AppSpacing.s8,
      ),
      children: [
        AppState(
          icon: AppIcons.stepWait,
          title: texts.brewAwayTitle(away),
          description: texts.brewStoppedAtStep(stepLabel),
        ),
        const SizedBox(height: AppSpacing.s5),
        _ResumeOption(
          icon: AppIcons.uiRefresh,
          title: texts.brewStartOver,
          note: texts.brewStartOverNote,
          onTap: onRestart,
        ),
        _ResumeOption(
          icon: AppIcons.uiPlay,
          title: texts.brewContinueFromHere,
          note: texts.brewContinueFromHereNote,
          onTap: onContinue,
        ),
        _ResumeOption(
          icon: AppIcons.uiCheck,
          title: texts.brewCallItFinished,
          note: texts.brewCallItFinishedNote,
          onTap: onFinish,
        ),
      ],
    );
  }
}

/// Длительность словами: «13 ч», «4 минуты», «40 с».
///
/// Не метод экрана возврата: то же самое стоит под таймером длинного шага
/// («готово через 3 ч 20 мин»), и две записи одного и того же разошлись бы.
/// Склонение — на стороне словаря: у английского формы другие, и собирать их
/// в коде значит собирать их только для русского.
String brewAwayLabel(AppLocalizations texts, Duration away) {
  if (away.inHours > 0) {
    final hours = away.inHours;
    final minutes = away.inMinutes.remainder(60);

    return minutes == 0
        ? texts.brewAwayHours(hours)
        : texts.brewAwayHoursMinutes(hours, minutes);
  }
  if (away.inMinutes > 0) return texts.brewAwayMinutes(away.inMinutes);

  return texts.brewAwaySeconds(away.inSeconds);
}

class _ResumeOption extends StatelessWidget {
  const _ResumeOption({
    required this.icon,
    required this.title,
    required this.note,
    required this.onTap,
  });

  final String icon;
  final String title;
  final String note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s3),
      child: InkWell(
        borderRadius: AppRadius.medium,
        onTap: onTap,
        child: QuietSurface(
          child: Row(
            children: [
              AppIcon(icon,
                  size: AppSizes.icon20, color: context.colors.primary),
              const SizedBox(width: AppSpacing.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: context.texts.bodyMedium),
                    const SizedBox(height: AppSpacing.s1),
                    Text(note, style: context.texts.labelSmall),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Рамка заваривания: прогресс шага по периметру и крупный таймер внутри.
///
/// Линия стартует с середины верхней грани, а не из угла: у середины есть
/// смысл — это двенадцать часов на циферблате, — а у угла его нет.
///
/// До старта та же рамка занята подготовкой: пока таймер не пошёл, показывать
/// ему нечего, а «сколько молоть и на чём» — единственный вопрос момента.
/// Отдельного экрана под это не заводится: главное место экрана отдаётся
/// главному вопросу и возвращается обратно, как только заваривание началось.
///
/// Шаблон меняет содержимое рамки, а не экран целиком: у «часов» вместо
/// отсчёта — время готовности, у «выстрела» секундомер считает вверх,
/// у «признака» время — ориентир, а не срок.
class _BrewFrame extends StatelessWidget {
  const _BrewFrame({
    required this.step,
    required this.snapshot,
    required this.live,
    required this.params,
    this.template = BrewTemplate.pour,
    this.stepTypes,
  });

  final BrewStep step;
  final BrewSnapshot snapshot;

  /// Покадровый снимок — только для линии прогресса: она перерисовывается
  /// без перестройки виджетов, поэтому едет плавно и ничего не стоит.
  final ValueListenable<BrewSnapshot> live;

  final BrewParams params;
  final BrewTemplate template;

  /// Справочник типов шагов: по нему берётся значок. null — ещё не приехал.
  final StepTypeReference? stepTypes;

  bool get _isPrep => snapshot.status == BrewStatus.idle && params.hasPrep;

  /// «Часы»: шаг длиннее получаса — показываем не отсчёт, а «готово в».
  bool get _clockStep =>
      template == BrewTemplate.long &&
      step.duration > const Duration(minutes: 30);

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    final icon = _isPrep ? AppIcons.stepGrind : brewStepIcon(step, stepTypes);

    final hint = _isPrep ? params.prepHint : _subtitle(texts);
    final central = _centralValue(texts);

    return LayoutBuilder(
      builder: (context, constraints) => Container(
        width: constraints.maxWidth,
        constraints:
            BoxConstraints(minHeight: constraints.maxWidth * 200 / 350),
        decoration: BoxDecoration(
          color: context.colors.secondaryContainer,
          borderRadius: AppRadius.large,
          boxShadow: context.shadows.level2,
        ),
        child: CustomPaint(
          painter: _FrameProgressPainter(
            live: live,
            track: _isPrep ? context.colors.primary : context.palette.border,
            run: context.colors.primary,
            idle: snapshot.status == BrewStatus.idle,
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.s5),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AppIcon(
                  icon,
                  size: AppSizes.icon32,
                  color:
                      _isPrep ? context.metrics.grind : context.metrics.water,
                ),
                const SizedBox(height: AppSpacing.s2),
                Text(
                  _isPrep ? texts.brewGrindCoffee : step.label,
                  style: context.texts.titleLarge,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: AppSpacing.s1),
                // Доза и помол крупным кеглем таймера: до старта именно они
                // и есть то, что читают с расстояния вытянутой руки.
                if (_waitingLabel(texts) case final waiting?)
                  Text(
                    waiting,
                    style: context.texts.headlineSmall,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  )
                else
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      central,
                      style: context.texts.displayLarge?.copyWith(
                        height: 1,
                        // Таймеру — цифры равной ширины, чтобы секунды не
                        // дёргались. Дозе с помолом и «готово в 08:40»
                        // они ни к чему.
                        fontFeatures: AppFonts.tabularFor(central),
                      ),
                    ),
                  ),
                if (hint != null) ...[
                  const SizedBox(height: AppSpacing.s1),
                  // Две строки: «Comandante C40 · выберите свою · было 14»
                  // в одну не влезало, и многоточие съедало «было 14» —
                  // ровно то, ради чего подпись после пересчёта и стоит.
                  Text(
                    hint,
                    style: context.texts.bodySmall,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Что стоит в центре рамки, когда таймера там нет.
  ///
  /// У шага «пока не скажете сделал» длительности не существует, и ноль на
  /// главном месте экрана читается как сбой приложения. Если у шага задан
  /// признак окончания — показываем признак: он и есть ответ на вопрос
  /// «когда это кончится».
  ///
  /// null — ждать нечего, в центре будет число.
  String? _waitingLabel(AppLocalizations texts) {
    if (_isPrep || !step.waitsForTap) return null;
    if (snapshot.status == BrewStatus.finished) return null;

    // Пока таймер-ориентир такого шага ещё идёт, в центре остаётся он:
    // время человеку тоже нужно.
    if (!snapshot.isAwaitingUser && step.duration > Duration.zero) return null;

    return step.untilSign.isNotEmpty ? step.untilSign : texts.brewWaitingForYou;
  }

  /// Крупное число в центре рамки. Что это за число — решает шаблон.
  String _centralValue(AppLocalizations texts) {
    if (_isPrep) return params.prepValue!;

    final idle = snapshot.status == BrewStatus.idle;

    // «Выстрел»: секундомер вверх — следят за первой каплей на 5–7 секунде,
    // и «осталось 19» об этом не говорит ничего.
    if (template == BrewTemplate.shot && !idle) {
      return formatDuration(snapshot.elapsedInStep);
    }

    // «Часы»: к экрану вернутся через полдня, и важно не «осталось 11:58:03»,
    // а «готово в 08:40» — это число сверяют с будильником.
    if (_clockStep && !idle && snapshot.status != BrewStatus.finished) {
      final readyAt = DateTime.now().add(snapshot.remainingInStep);
      final hh = readyAt.hour.toString().padLeft(2, '0');
      final mm = readyAt.minute.toString().padLeft(2, '0');
      return texts.brewReadyAt('$hh:$mm');
    }

    return formatDuration(idle ? step.duration : snapshot.remainingInStep);
  }

  String _subtitle(AppLocalizations texts) {
    final water = snapshot.waterTotalG <= 0
        ? null
        : texts.brewPouredOf(
            '${snapshot.waterPouredG.round()}',
            '${snapshot.waterTotalG.round()}',
          );

    // «Выстрел»: цель — вес напитка, вода тут не «наливается».
    if (template == BrewTemplate.shot && snapshot.waterTotalG > 0) {
      final grams = '${snapshot.waterTotalG.round()}';

      return switch (snapshot.status) {
        BrewStatus.idle => texts.brewTargetInCup(grams),
        BrewStatus.finished => texts.brewTargetInCupDone(grams),
        _ => texts.brewTargetInCupFirstDrops(grams),
      };
    }

    // «По признаку»: секундомер — ориентир, конец шага слышно и видно.
    if (template == BrewTemplate.cue && snapshot.status == BrewStatus.running) {
      return water == null
          ? texts.brewTimeIsAGuide
          : texts.brewTimeIsAGuideWithWater(water);
    }

    // «Часы»: под «готово в 08:40» — когда это будет по-человечески.
    if (_clockStep && snapshot.status == BrewStatus.running) {
      return texts.brewReadyIn(brewAwayLabel(texts, snapshot.remainingInStep));
    }

    final head = switch (snapshot.status) {
      BrewStatus.idle => texts.brewStepNotStarted,
      BrewStatus.running => texts.brewLeft,
      BrewStatus.paused => texts.brewOnPause,
      BrewStatus.awaitingUser => texts.brewTapDidIt,
      BrewStatus.finished => texts.brewFinished,
    };

    // У ждущего шага подпись — указание, куда нажимать; дописывать к нему
    // граммы значит утопить указание в цифрах.
    if (snapshot.isAwaitingUser) return head;

    return water == null ? head : '$head · $water';
  }
}

/// Дорожка и бегущая линия по периметру рамки.
///
/// Перерисовывается от `live` напрямую (`super.repaint`), а не от перестройки
/// виджета: линия обязана ехать покадрово, а список шагов над ней — нет.
class _FrameProgressPainter extends CustomPainter {
  _FrameProgressPainter({
    required this.live,
    required this.track,
    required this.run,
    required this.idle,
  }) : super(repaint: live);

  final ValueListenable<BrewSnapshot> live;
  final Color track;
  final Color run;

  /// До старта дорожка пуста: показывать нечего, а линия в нуле выглядела бы
  /// как «уже началось».
  final bool idle;

  double get progress => idle ? 0 : live.value.stepProgress;

  @override
  void paint(Canvas canvas, Size size) {
    const radius = AppRadius.l;
    const inset = AppStroke.thick;
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
          inset, inset, size.width - inset * 2, size.height - inset * 2),
      const Radius.circular(radius),
    );

    canvas.drawRRect(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = track,
    );

    if (progress <= 0) return;

    // Периметр обходится с середины верхней грани по часовой стрелке.
    // Path.addRRect начинает с левого верхнего угла, поэтому путь строится
    // руками: сдвинуть готовый контур нечем.
    final path = _perimeterFromTopCenter(rect, radius);
    final metrics = path.computeMetrics().toList();
    final total = metrics.fold<double>(0, (sum, metric) => sum + metric.length);

    var remaining = total * progress.clamp(0.0, 1.0);
    final line = Path();

    for (final metric in metrics) {
      if (remaining <= 0) break;
      final take = math.min(remaining, metric.length);
      line.addPath(metric.extractPath(0, take), Offset.zero);
      remaining -= take;
    }

    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..color = run,
    );
  }

  Path _perimeterFromTopCenter(RRect rect, double radius) {
    final left = rect.left;
    final top = rect.top;
    final right = rect.right;
    final bottom = rect.bottom;
    final centerX = (left + right) / 2;

    return Path()
      ..moveTo(centerX, top)
      ..lineTo(right - radius, top)
      ..arcToPoint(Offset(right, top + radius), radius: Radius.circular(radius))
      ..lineTo(right, bottom - radius)
      ..arcToPoint(Offset(right - radius, bottom),
          radius: Radius.circular(radius))
      ..lineTo(left + radius, bottom)
      ..arcToPoint(Offset(left, bottom - radius),
          radius: Radius.circular(radius))
      ..lineTo(left, top + radius)
      ..arcToPoint(Offset(left + radius, top), radius: Radius.circular(radius))
      ..lineTo(centerX, top);
  }

  @override
  bool shouldRepaint(_FrameProgressPainter oldDelegate) {
    // Прогресс сюда не входит намеренно: за него отвечает `repaint`, и
    // сравнивать его здесь значило бы ждать перестройки виджета.
    return oldDelegate.run != run ||
        oldDelegate.track != track ||
        oldDelegate.idle != idle;
  }
}

/// Список шагов под неподвижной рамкой.
class _StepList extends StatelessWidget {
  const _StepList({
    this.preparationDevice,
    required this.controller,
    required this.steps,
    required this.snapshot,
    required this.activeCard,
    this.stepTypes,
  });

  final String? preparationDevice;
  final ScrollController controller;
  final List<BrewStep> steps;
  final BrewSnapshot snapshot;

  /// Ключ карточки текущего шага — им список подводят к глазам.
  final GlobalKey activeCard;

  /// Справочник типов шагов: значок и описание шага. null — ещё не приехал.
  final StepTypeReference? stepTypes;

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);

    // Растушёвка сверху говорит, что там что-то есть: без неё список выглядит
    // начинающимся с текущего шага, и назад никто не прокручивает.
    return ShaderMask(
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.transparent, Colors.black],
        stops: [0, 0.06],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: ListView.builder(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.s5,
          AppSpacing.s2,
          AppSpacing.s5,
          AppSpacing.s5,
        ),
        itemCount: steps.length,
        itemBuilder: (context, index) {
          final phase = brewPhaseOf(texts, steps[index]);
          final newPhase =
              index == 0 || brewPhaseOf(texts, steps[index - 1]) != phase;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (index == 0 && preparationDevice != null)
                RecipePreparationGuide(device: preparationDevice!),
              // Заголовок фазы ставится только на её первом шаге, и только
              // если фаз в рецепте больше одной: у трёхшагового дрип-пакета
              // разделители были бы длиннее самих шагов.
              if (newPhase && _hasPhases(texts, steps)) _PhaseLabel(phase),
              _StepCard(
                key: index == snapshot.stepIndex ? activeCard : null,
                step: steps[index],
                index: index,
                snapshot: snapshot,
                stepTypes: stepTypes,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Есть ли в рецепте больше одной фазы.
bool _hasPhases(AppLocalizations texts, List<BrewStep> steps) {
  final phases = <String>{for (final step in steps) brewPhaseOf(texts, step)};
  return phases.length > 1;
}

/// Разделитель фазы: подпись и линия до края.
class _PhaseLabel extends StatelessWidget {
  const _PhaseLabel(this.phase);

  final String phase;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.s2, bottom: AppSpacing.s2),
      child: Row(
        children: [
          Text(
            phase.toUpperCase(),
            style: context.texts.labelSmall?.copyWith(letterSpacing: 1.2),
          ),
          const SizedBox(width: AppSpacing.s3),
          Expanded(child: Divider(color: context.palette.border, height: 1)),
        ],
      ),
    );
  }
}

/// Карточка шага: значок, подпись, время, вода и подсказка.
class _StepCard extends StatelessWidget {
  const _StepCard({
    super.key,
    required this.step,
    required this.index,
    required this.snapshot,
    this.stepTypes,
  });

  /// Справочник типов шагов: значок и описание шага. null — ещё не приехал.
  final StepTypeReference? stepTypes;

  /// Наименьшая высота карточки вместе с отступом.
  ///
  /// Ровно такая же у всех карточек, кроме тех, где подсказка раскрыта:
  /// у шага может не быть ни воды, ни подсказки, и от «сжатых» строк список
  /// превращается в лесенку. Высота посчитана по самой полной свёрнутой
  /// карточке — подпись, метки и строка подсказки. Раскрытая перерастает её,
  /// и прокрутка поэтому ищет карточку по ключу, а не умножением.
  static const double collapsedHeight = 116;

  final BrewStep step;
  final int index;
  final BrewSnapshot snapshot;

  bool get _isActive => snapshot.stepIndex == index && !snapshot.isFinished;
  bool get _isDone => snapshot.stepIndex > index || snapshot.isFinished;

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    final icon = brewStepIcon(step, stepTypes);
    final hint = brewStepHint(step, stepTypes);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s2),
      child: AnimatedOpacity(
        duration: AppDuration.base,
        curve: AppCurves.out,
        opacity: _isDone ? 0.5 : 1,
        child: AnimatedContainer(
          duration: AppDuration.base,
          curve: AppCurves.out,
          constraints: const BoxConstraints(
            minHeight: collapsedHeight - AppSpacing.s2,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s4,
            vertical: AppSpacing.s3,
          ),
          decoration: BoxDecoration(
            color: context.colors.secondaryContainer,
            borderRadius: AppRadius.large,
            border: Border.all(
              color: _isActive ? context.colors.primary : Colors.transparent,
            ),
            boxShadow:
                _isActive ? context.shadows.level2 : context.shadows.level1,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                children: [
                  AppIcon(
                    // Пройденный шаг помечается галочкой: тот же значок в
                    // зелёном читается как «идёт», а не как «сделано».
                    _isDone ? AppIcons.uiCheck : icon,
                    size: AppSizes.icon24,
                    color: _isDone
                        ? context.palette.success
                        : (_isActive
                            ? context.metrics.water
                            : context.colors.onSurface),
                  ),
                  const SizedBox(width: AppSpacing.s3),
                  Expanded(
                    child: Text(
                      step.label,
                      style: context.texts.bodyMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  // Зазор до времени: длинное «Смолоть и засыпать · 1/2»
                  // иначе упирается в «0:40» и читается как «1/20:40».
                  const SizedBox(width: AppSpacing.s2),
                  // Место справа отвечает на вопрос «сколько это длится».
                  // У шага, который ждёт человека, длительности нет, и «0:00»
                  // отвечало на этот вопрос неправдой — поэтому там стоит то,
                  // чем шаг кончится.
                  if (brewStepEndNote(texts, step) case final note
                      when note.isNotEmpty)
                    Text(
                      note,
                      style: context.texts.labelSmall?.copyWith(
                        color: context.colors.primary,
                      ),
                    )
                  else
                    Text(
                      _isActive
                          ? formatDuration(snapshot.remainingInStep)
                          : formatDuration(step.duration),
                      style: _isActive
                          ? context.texts.bodySmall
                          : context.texts.labelSmall,
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.s2),
              SizedBox(
                height: AppSizes.icon24,
                child: Row(
                  children: [
                    if (step.showsWater) ...[
                      MetricTag(
                        kind: MetricKind.water,
                        label: texts.unitGrams('${step.waterG.round()}'),
                      ),
                      const SizedBox(width: AppSpacing.s2),
                    ],
                    if (step.isOptional) ...[
                      AppChip(label: texts.brewOptional),
                      const SizedBox(width: AppSpacing.s2),
                    ],
                    // Три механики конца шага — таймер, действие человека и
                    // признак — выглядели одинаково, хотя ведут себя
                    // по-разному. Отсюда вопрос «почему таймер стоит».
                    _EndMark(step: step),
                  ],
                ),
              ),
              if (step.warning.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.s1),
                _WarningNote(text: step.warning),
              ] else if (hint.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.s1),
                BrewStepTip(text: hint, alwaysOpen: _isActive),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Подсказка шага, которая помещается не всегда.
///
/// У текущего шага она раскрыта всегда: это тот самый шаг, который человек
/// делает прямо сейчас, и обрывать ему фразу на середине — то же, что не
/// показать её вовсе. Так решает и макет (design/night4/brew.html): подсказка
/// стоит только у текущего шага и целиком.
///
/// У остальных шагов длинная подсказка свёрнута в строку и раскрывается
/// шевроном. Шеврон появляется, только если строка действительно не влезла:
/// у коротких подсказок он превратил бы список в частокол стрелок.
///
/// Не приватный намеренно: решение «влезло или нет» проверяется тестом.
class BrewStepTip extends StatefulWidget {
  const BrewStepTip({super.key, required this.text, required this.alwaysOpen});

  final String text;

  /// Подсказка текущего шага: раскрыта всегда, шеврон ей не нужен.
  final bool alwaysOpen;

  @override
  State<BrewStepTip> createState() => _BrewStepTipState();
}

class _BrewStepTipState extends State<BrewStepTip> {
  bool _open = false;

  /// Ширина, которую занимает шеврон вместе со своей мишенью для пальца.
  static const double _chevron = AppSizes.icon16 + AppSpacing.s1 * 2;

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    final style = context.texts.labelSmall;
    final open = widget.alwaysOpen || _open;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Меряем по той ширине, в которой текст живёт вместе с шевроном.
        // Без шеврона текста поместилось бы только больше, поэтому решение
        // «не влезло» само себя не переворачивает.
        final free =
            constraints.maxWidth - (AppSizes.icon16 + AppSpacing.s1) - _chevron;

        // Мерить надо ровно тем, чем рисуем: Text домешивает стиль по
        // умолчанию, и без него замер разойдётся с разметкой на пограничных
        // подсказках — там, где как раз и решается судьба шеврона.
        //
        // И тем же размером шрифта из настроек телефона. Без него замер шёл
        // обычным шрифтом, а рисовалось крупным: подсказка обрывалась
        // многоточием, а шеврона, чтобы её раскрыть, не было.
        final painter = TextPainter(
          text: TextSpan(
            text: widget.text,
            style: DefaultTextStyle.of(context).style.merge(style),
          ),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: free < 0 ? 0 : free);

        final clipped = painter.didExceedMaxLines;
        painter.dispose();

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppIcon(
              AppIcons.stepNote,
              size: AppSizes.icon16,
              color: context.colors.secondary,
            ),
            const SizedBox(width: AppSpacing.s1),
            Expanded(
              child: Text(
                widget.text,
                style: style,
                maxLines: open ? null : 1,
                overflow: open ? TextOverflow.clip : TextOverflow.ellipsis,
              ),
            ),
            if (clipped && !widget.alwaysOpen)
              Tooltip(
                message: _open ? texts.brewTipCollapse : texts.brewTipExpand,
                child: InkWell(
                  borderRadius: AppRadius.rounded,
                  onTap: () => setState(() => _open = !_open),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.s1),
                    child: AppIcon(
                      _open ? AppIcons.uiChevronUp : AppIcons.uiChevronDown,
                      size: AppSizes.icon16,
                      color: context.colors.secondary,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Фаза заваривания, к которой относится шаг.
///
/// Семь шагов Origami читаются как семь дел; те же семь, разбитые на три
/// фазы, — как три. Фаза выводится из типа шага: справочник её не хранит,
/// а порядок в рецепте всегда один и тот же — подготовка, заваривание, финал.
/// Значок шага — тот, что владелец выбрал его типу в кабинете.
///
/// Раньше значок брался по самому типу: «pour» — значит ico-step-pour, и
/// сменить его можно было только новой сборкой. Теперь ключ значка приезжает
/// справочником типов (`icon_key`), и правка в кабинете видна после запуска.
/// Пока справочник не приехал (нет сети, старый сервер) — как раньше, по типу.
String brewStepIcon(BrewStep step, StepTypeReference? reference) {
  final key = reference?.bySlug(step.type.wireName)?.iconKey ?? '';
  return AppIcons.step(key.isEmpty ? step.type.wireName : key);
}

/// Подсказка под шагом: своя, из рецепта, а если её нет — описание шага из
/// справочника типов.
///
/// Описание пишет владелец в кабинете, и оно общее на все рецепты: «Пауза»
/// без подсказки в рецепте всё равно объяснит, чего ждать. Своя подсказка
/// рецепта главнее — она про это зерно и этот рецепт, а не про шаг вообще.
///
/// У своего шага (и шага без типа — так записаны старые рецепты) описания из
/// справочника не берётся: что это за шаг, сказано в его названии, а общее
/// описание «свой шаг» под «Смахнуть пыль с фильтра» было бы невпопад.
String brewStepHint(BrewStep step, StepTypeReference? reference) {
  if (step.tip.isNotEmpty) return step.tip;
  if (step.type == BrewStepType.custom) return '';
  return reference?.bySlug(step.type.wireName)?.description ?? '';
}

String brewPhaseOf(AppLocalizations texts, BrewStep step) {
  if (step.id.startsWith('prep-')) return texts.brewPhasePrep;
  return switch (step.type) {
    BrewStepType.grind || BrewStepType.addIce => texts.brewPhasePrep,
    BrewStepType.serve ||
    BrewStepType.dilute ||
    BrewStepType.removeFilter =>
      texts.brewPhaseFinish,
    _ => texts.brewPhaseBrewing,
  };
}

/// Надпись второй кнопки: чем закончить текущий шаг.
///
/// Раньше выбиралась по шаблону всего рецепта — и на шаге «пока не скажете
/// сделал» получалось «Пропустить», то есть слово, обещающее выбросить шаг,
/// а не подтвердить его. Шаблон отвечает за рецепт целиком, а на вопрос
/// «что я делаю прямо сейчас» отвечает шаг.
String brewSkipLabel(AppLocalizations texts, BrewStep step) {
  // На ждущем шаге «Сделал» уже стоит на главной кнопке, и второй остаётся
  // честный пропуск: шаг не сделан, а выброшен.
  if (step.waitsForTap) return texts.brewSkip;

  // Признак видно и слышно — «случилось» это про него.
  if (step.untilSign.isNotEmpty) return texts.brewHappened;

  return switch (step.type) {
    // Усилие руки: конец шага определяет рука, а не секундомер.
    BrewStepType.press ||
    BrewStepType.invert ||
    BrewStepType.flip =>
      texts.brewDidIt,
    _ => texts.brewSkip,
  };
}

/// Коротко, на место таймера: чем кончается шаг, у которого нет длительности.
///
/// Пусто — показывать нечего: у шага есть время, и оно там и стоит.
String brewStepEndNote(AppLocalizations texts, BrewStep step) {
  if (step.showsDuration) return '';
  if (step.untilSign.isNotEmpty) return texts.brewEndsBySign;
  if (step.waitsForTap) return texts.brewEndsByTap;
  return '';
}

/// Чем шаг кончится: таймером, действием человека или признаком.
///
/// Молча ничего не показываем только у обычного шага по таймеру — там метка
/// была бы шумом: время и так стоит справа.
class _EndMark extends StatelessWidget {
  const _EndMark({required this.step});

  final BrewStep step;

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);

    final (icon, label) = switch (step) {
      _ when step.untilSign.isNotEmpty => (AppIcons.uiEye, step.untilSign),
      _ when step.untilUser => (AppIcons.uiCheck, texts.brewUntilYouSayDidIt),
      _ => (null, ''),
    };

    if (icon == null) return const SizedBox.shrink();

    return Flexible(
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s2,
          vertical: AppSpacing.s1 / 2,
        ),
        decoration: BoxDecoration(
          borderRadius: AppRadius.rounded,
          color: context.colors.primary.withValues(alpha: 0.12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(icon, size: AppSizes.icon16, color: context.colors.primary),
            const SizedBox(width: AppSpacing.s1),
            Flexible(
              child: Text(
                label,
                style: context.texts.labelSmall
                    ?.copyWith(color: context.colors.primary),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Предупреждение обжарщика — пометкой на полях.
///
/// Красная плашка на шаге пугает и читается как ошибка приложения; полоска
/// на поле — как заметка на полях книги, которой она и является.
class _WarningNote extends StatelessWidget {
  const _WarningNote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: AppStroke.thick,
          height: AppSizes.icon16,
          margin: const EdgeInsets.only(right: AppSpacing.s2),
          color: context.colors.tertiary,
        ),
        Expanded(
          child: Text(
            text,
            style: context.texts.labelSmall
                ?.copyWith(color: context.colors.tertiary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// Числа рецепта, которые нужны до старта и во время заваривания.
///
/// Собраны одним объектом, потому что показывают их два места сразу — строка
/// под шапкой и рамка до старта, — и расходиться им нельзя. Разбор вынесен
/// сюда же: это единственная часть экрана, которую можно проверить тестом.
///
/// Пустое поле означает «рецепт этого не знает»: у исторических записей нет
/// ни температуры, ни дескриптора помола, и подставлять вместо них
/// придуманное число хуже, чем не показывать ничего.
class BrewParams {
  const BrewParams({
    this.dose,
    this.grind,
    this.water,
    this.temperature,
    this.prepValue,
    this.prepHint,
  });

  /// Доза кофе: «15 г».
  final String? dose;

  /// Помол щелчками кофемолки: «14 кликов», «7,5 клика», «2 круг + 3». Без
  /// выбранной кофемолки — слово справочника: «Средне-тонкий».
  final String? grind;

  /// Вода: «250 мл».
  final String? water;

  /// Температура: «93 °C».
  final String? temperature;

  /// Крупная строка рамки до старта: «15 г · 14 кликов» или
  /// «15 г · Средне-тонкий».
  final String? prepValue;

  /// Подпись под ней: «Comandante C40 · средне-тонкий».
  final String? prepHint;

  /// Ни одного числа — строку и подготовку показывать не из чего.
  bool get isEmpty =>
      dose == null && grind == null && water == null && temperature == null;

  /// Есть что молоть: доза или помол известны.
  bool get hasPrep => prepValue != null;

  /// Те же числа с другой подписью под подготовкой: «… · было 60» после
  /// пересчёта на другой объём воды.
  BrewParams withPrepHint(String? hint) => copyWith(prepHint: hint);

  /// Те же числа с заменой части: доза «2 × 18 г» у заходов.
  BrewParams copyWith({String? dose, String? prepValue, String? prepHint}) =>
      BrewParams(
        dose: dose ?? this.dose,
        grind: grind,
        water: water,
        temperature: temperature,
        prepValue: prepValue ?? this.prepValue,
        prepHint: prepHint ?? this.prepHint,
      );

  /// Собирает параметры из рецепта.
  ///
  /// [grind] — помол, уже переведённый в деления кофемолки человека. Разбор
  /// вынесен в grind_translation.dart: то же преобразование показывают ещё
  /// три экрана, и расходиться им нельзя. Без него берётся то, что записано
  /// в самом рецепте, — так разбор остаётся проверяемым без кофемолки.
  static BrewParams of(
    AppLocalizations texts,
    RecipeData recipe, {
    GrindReading? grind,
    bool inCup = false,
  }) {
    final dose =
        recipe.load > 0 ? texts.unitGrams(formatAmount(recipe.load)) : null;

    final reading = grind ??
        grindReading(
          descriptorSlug: recipe.grindDescriptor,
          recipeGrinderId: recipe.grinderId,
          recipeGrindStep: recipe.grindStep,
          texts: texts,
        );
    final prepacked = recipe.device == 'drip_bag' || recipe.device == 'capsule';
    final grindValue = prepacked || reading.isEmpty ? null : reading.label;

    // У эспрессо-семейства вода — вес напитка в чашке, и «мл» тут врали бы
    // дважды: и единицей, и смыслом (water_meaning = in_cup).
    final water = recipe.water <= 0
        ? null
        : (inCup
            ? texts.unitGrams('${recipe.water}')
            : texts.unitMillilitres('${recipe.water}'));
    final temperature = recipe.temperature == null
        ? null
        : '${formatAmount(recipe.temperature!)} °C';

    return BrewParams(
      dose: dose,
      grind: grindValue,
      water: water,
      temperature: temperature,
      prepValue: prepacked || recipe.steps.any((s) => s.stepType == 'grind')
          ? null
          : _join([dose, grindValue]),
      prepHint: reading.hint,
    );
  }
}

String? _join(List<String?> parts) {
  final kept = parts.whereType<String>().where((it) => it.isNotEmpty).toList();
  return kept.isEmpty ? null : kept.join(' · ');
}

/// Число без лишнего хвоста: 15 вместо 15.0, но 15,5 остаётся 15,5.
String formatAmount(double value) {
  final rounded = (value * 10).round() / 10;
  if (rounded == rounded.roundToDouble()) return rounded.round().toString();
  return rounded.toStringAsFixed(1).replaceAll('.', ',');
}

/// Формат м:сс. Часы появляются только когда они есть — у колд брю.
String formatDuration(Duration duration) {
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (duration.inHours > 0) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    return '${duration.inHours}:$minutes:$seconds';
  }
  return '${duration.inMinutes}:$seconds';
}
