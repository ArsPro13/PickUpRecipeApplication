// Форма пачки без кода: всё, что человек видит на чужой упаковке.
//
// Экран собран из набора: подписи над полями, метки-подсказки, поднятая
// поверхность под главным блоком — как на остальных экранах. Раньше форма
// жила по своим правилам: половина подписей по-английски, свои скругления,
// свой выпадающий список и старая кнопка из другого набора.
//
// Имя пачки собирается из заполненных полей формы.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:pick_up_recipe/src/features/inserting_pack_info/domain/models/pack_recognition.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:pick_up_recipe/l10n/app_localizations.dart';
import 'package:pick_up_recipe/src/features/inserting_pack_info/application/inserting_pack_info_state.dart';
import 'package:pick_up_recipe/src/features/reference/application/reference_state.dart';
import 'package:pick_up_recipe/src/features/reference/domain/reference_term.dart';
import 'package:pick_up_recipe/src/features/inserting_pack_info/presentation/info_inserting_camera_widget.dart';
import 'package:pick_up_recipe/src/features/inserting_pack_info/presentation/info_inserting_date_widget.dart';
import 'package:pick_up_recipe/src/features/inserting_pack_info/presentation/info_inserting_line_widget.dart';
import 'package:pick_up_recipe/src/features/inserting_pack_info/presentation/info_inserting_number_widget.dart';
import 'package:pick_up_recipe/src/general_widgets/app_icon.dart';
import 'package:pick_up_recipe/src/general_widgets/app_kit.dart';
import 'package:pick_up_recipe/src/general_widgets/app_layout.dart';
import 'package:pick_up_recipe/src/themes/app_icons.dart';
import 'package:pick_up_recipe/src/themes/app_theme.dart';
import 'package:pick_up_recipe/src/themes/app_tokens.dart';

class InsertingPackInfoWidget extends ConsumerStatefulWidget {
  const InsertingPackInfoWidget({super.key});

  @override
  ConsumerState<InsertingPackInfoWidget> createState() =>
      _InsertingPackInfoWidgetState();
}

class _InsertingPackInfoWidgetState
    extends ConsumerState<InsertingPackInfoWidget> {
  final List<TextEditingController> _descriptorControllers = [];
  final List<TextEditingController> _processingMethodControllers = [];
  final TextEditingController _countryInputController = TextEditingController();
  final TextEditingController _regionInputController = TextEditingController();
  final TextEditingController _dateInputController = TextEditingController();
  final TextEditingController _scaScoreController = TextEditingController();
  final TextEditingController _varietyController = TextEditingController();

  final _filled = <String, String>{};
  final _filledLists = <String, List<String>>{};

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  /// Снимок значений, которыми поля уже заполнены. Пока он не изменился,
  /// поля трогать нельзя: в них печатает человек.
  String? _seededFrom;

  @override
  void initState() {
    super.initState();
    _descriptorControllers.add(TextEditingController());
    _processingMethodControllers.add(TextEditingController());
    final form = ref.read(formNotifierProvider);
    _filled.addAll(form.recognizedValues);
    _filledLists.addAll(form.recognizedLists);
    _seedFields(form);
    ref.listenManual<PackRecognition?>(
      formNotifierProvider.select((state) => state.pendingRecognition),
      (_, result) {
        if (result == null) return;
        scheduleMicrotask(() {
          if (!mounted ||
              ref.read(formNotifierProvider).pendingRecognition != result) {
            return;
          }
          if (result.succeeded) _applyLabel(result);
          ref.read(formNotifierProvider.notifier).completeRecognition(
                values: _filled,
                lists: _filledLists,
              );
        });
      },
      fireImmediately: true,
    );
  }

  /// Заполнить поля тем, что пришло в состояние извне, — например, разобранным
  /// с фотографии пачки.
  ///
  /// Раньше это делалось на каждой перерисовке, и отсюда бралась «м» на
  /// карточке пачки: форма клала в состояние текст поля на каждое нажатие
  /// клавиши, а следующая перерисовка возвращала огрызок обратно в поле.
  void _seedFields(PackInfoFormState formState) {
    final snapshot = [
      formState.country,
      formState.region,
      formState.roastDate,
      formState.scaScore,
      formState.variety,
      formState.descriptors?.join(','),
      formState.processingMethod?.join(','),
    ].join('|');

    if (snapshot == _seededFrom) return;
    _seededFrom = snapshot;

    _seedField(_countryInputController, formState.country);
    _seedField(_regionInputController, formState.region);
    _seedField(_dateInputController, formState.roastDate);
    _seedField(_scaScoreController, formState.scaScore);
    _seedField(_varietyController, formState.variety);

    _seedList(_descriptorControllers, formState.descriptors);
    _seedList(_processingMethodControllers, formState.processingMethod);
  }

  static void _seedField(TextEditingController controller, String? value) {
    final text = value ?? '';
    if (controller.text == text) return;
    controller.text = text;
  }

  /// Заполнить список полей. Если в полях уже стоит ровно то же самое — это
  /// вернулась наша собственная запись, и трогать их незачем.
  void _seedList(
    List<TextEditingController> controllers,
    List<String>? values,
  ) {
    final incoming = values ?? const <String>[];
    if (listEquals(_valuesOf(controllers), incoming)) return;

    while (controllers.length < incoming.length) {
      controllers.add(TextEditingController());
    }
    for (var i = 0; i < controllers.length; ++i) {
      controllers[i].text = i < incoming.length ? incoming[i] : '';
    }
  }

  /// Что набрано в списке полей: без пустых и без крайних пробелов.
  static List<String> _valuesOf(List<TextEditingController> controllers) => [
        for (final controller in controllers)
          if (controller.text.trim().isNotEmpty) controller.text.trim(),
      ];

  /// Что из списка не стыдно отправить на сервер.
  ///
  /// Одиночная буква — не дескриптор, а огрызок недопечатанного слова: такие
  /// «м» и висели на карточке пачки в разделе «Обжарщик обещает».
  /// Однобуквенных дескрипторов у кофе не бывает, и проще не пускать их вовсе.
  static List<String> _valuesToSend(List<TextEditingController> controllers) =>
      _valuesOf(controllers).where((value) => value.length > 1).toList();

  @override
  void dispose() {
    for (final controller in _descriptorControllers) {
      controller.dispose();
    }
    for (final controller in _processingMethodControllers) {
      controller.dispose();
    }
    _countryInputController.dispose();
    _regionInputController.dispose();
    _dateInputController.dispose();
    _scaScoreController.dispose();
    _varietyController.dispose();
    super.dispose();
  }

  /// Набранное уезжает в состояние формы, когда ввод в поле закончен: по
  /// «далее», по уходу в соседнее поле или по выбору подсказки. Посимвольно
  /// этого делать нельзя — слово ещё не набрано.
  void _commitFields() {
    ref.read(formNotifierProvider.notifier).updateForm(
          country: _countryInputController.text,
          region: _regionInputController.text,
          scaScore: _scaScoreController.text,
          variety: _varietyController.text,
          processingMethod: _valuesOf(_processingMethodControllers),
          roastDate: _dateInputController.text,
          descriptors: _valuesOf(_descriptorControllers),
          image: ref.read(formNotifierProvider).image,
        );
  }

  /// Ещё одно поле по кнопке или после выбора подсказки в последней строке.
  void _addField(List<TextEditingController> controllers) {
    setState(() => controllers.add(TextEditingController()));
  }

  void _removeField(List<TextEditingController> controllers, int index) {
    final removed = controllers[index];
    setState(() => controllers.removeAt(index));
    _commitFields();

    // Освобождаем после перерисовки: пока кадр не собран заново, поле с этим
    // контроллером ещё висит в дереве.
    WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
  }

  Future<void> _readLabel(String image) async {
    final form = ref.read(formNotifierProvider);
    if (form.isRecognizing || form.isSubmitting || form.isSent) return;
    _applyLabel(null);
    _filled.clear();
    _filledLists.clear();
    await ref.read(formNotifierProvider.notifier).recognizePhoto(image);
  }

  // Only replace a value we filled, or one that is still empty. This also
  // preserves text being edited while the remote request is in flight.
  void _applyLabel(PackRecognition? recognition) {
    final fields = recognition?.fields ?? const <String, dynamic>{};

    void fill(String key, TextEditingController controller, String text) {
      if (controller.text.isEmpty || controller.text == _filled[key]) {
        controller.text = text;
        _filled[key] = text;
      } else {
        _filled.remove(key);
      }
    }

    void fillList(String key, List<TextEditingController> controllers) {
      final current = _valuesOf(controllers);
      if (current.isEmpty || listEquals(current, _filledLists[key])) {
        final values = PackRecognition.words(fields[key]);
        _seedList(controllers, values);
        _filledLists[key] = values;
      } else {
        _filledLists.remove(key);
      }
    }

    final date = DateTime.tryParse(fields['roast_date']?.toString() ?? '');
    final day = date == null
        ? ''
        : '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';
    fill('country', _countryInputController,
        fields['country']?.toString() ?? '');
    fill('region', _regionInputController, fields['region']?.toString() ?? '');
    fill('roast_date', _dateInputController, day);
    fill('sca', _scaScoreController, recognition?.scaScore?.toString() ?? '');
    fill('variety', _varietyController,
        PackRecognition.words(fields['variety']).join(', '));
    fillList('descriptors', _descriptorControllers);
    fillList('processing', _processingMethodControllers);
    _commitFields();
  }

  void _onSubmitTap() async {
    final form = ref.read(formNotifierProvider);
    if (form.isBusy || form.isSent) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    // Сначала собираем набранное: последнее поле человек мог не закрыть —
    // с открытой клавиатурой ввод в нём формально не закончен.
    _commitFields();

    await ref.read(formNotifierProvider.notifier).submitForm(
          recognitionRunId: form.recognition?.succeeded == true
              ? form.recognition?.runId
              : null,
          country: _countryInputController.text.trim(),
          region: _regionInputController.text.trim(),
          scaScore: int.tryParse(_scaScoreController.text.trim()) ?? 0,
          variety: _varietyController.text.trim(),
          processingMethod: _valuesToSend(_processingMethodControllers),
          roastDate: _dateInputController.text.trim(),
          descriptors: _valuesToSend(_descriptorControllers),
          image: form.image,
        );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(formNotifierProvider);
    final texts = AppLocalizations.of(context);
    final highlightWhenEmpty = state.recognition?.succeeded == true;

    // Подсказки — из справочников кабинета. Ни одна из пяти загрузок не
    // обязана удаться: пустой список означает поле без подсказок, а не
    // сломанную форму, и в этом виде она работала до появления словарей.
    final locale = Localizations.localeOf(context);
    final english = locale.languageCode != 'ru';
    List<String> hints(String kind) => termLabels(
          ref.watch(referenceTermsProvider(kind)).valueOrNull ?? const [],
          locale,
        );
    final possibleCountries = hints('country');
    final possibleRegions = hints('region');
    final possibleVariety = hints('variety');
    final possibleProcessingMethods = hints('processing');
    final possibleDescriptors = ref.watch(descriptorHintsProvider(english));

    // Поля заполняются, только когда значения пришли извне. Прежний код звал
    // это из каждой перерисовки и затирал то, что человек набирает.
    ref.listen<PackInfoFormState>(
      formNotifierProvider,
      (_, next) => _seedFields(next),
    );

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InsertingPackInfoCameraWidget(onPhotoPicked: _readLabel),
          const SizedBox(height: AppSpacing.s5),
          HeroSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextInputWithHints(
                  key: const ValueKey('country'),
                  hintsArray: possibleCountries,
                  labelText: texts.packFormCountry,
                  highlightWhenEmpty: highlightWhenEmpty,
                  hintText: texts.packFormCountryHint,
                  controller: _countryInputController,
                  onEditingFinished: _commitFields,
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? texts.packFormCountryRequired
                      : null,
                ),
                const SizedBox(height: AppSpacing.s4),
                TextInputWithHints(
                  key: const ValueKey('region'),
                  hintsArray: possibleRegions,
                  labelText: texts.packFormRegion,
                  highlightWhenEmpty: highlightWhenEmpty,
                  hintText: texts.packFormRegionHint,
                  controller: _regionInputController,
                  onEditingFinished: _commitFields,
                ),
                const SizedBox(height: AppSpacing.s4),
                TextInputWithHints(
                  key: const ValueKey('variety'),
                  hintsArray: possibleVariety,
                  labelText: texts.packFormVariety,
                  highlightWhenEmpty: highlightWhenEmpty,
                  hintText: texts.packFormVarietyHint,
                  controller: _varietyController,
                  onEditingFinished: _commitFields,
                ),
                const SizedBox(height: AppSpacing.s4),
                NumberInput(
                  key: const ValueKey('sca'),
                  controller: _scaScoreController,
                  labelText: texts.packFormScaScore,
                  highlightWhenEmpty: highlightWhenEmpty,
                  hintText: '86',
                  minimalPercentageNumber: 70,
                  onEditingFinished: _commitFields,
                ),
                const SizedBox(height: AppSpacing.s4),
                DateInputField(
                  key: const ValueKey('roast-date'),
                  missingDateMessage: highlightWhenEmpty
                      ? texts.packRecognitionChooseDate
                      : null,
                  labelText: texts.packFormRoastDate,
                  highlightWhenEmpty: highlightWhenEmpty,
                  controller: _dateInputController,
                  onEditingFinished: _commitFields,
                ),
              ],
            ),
          ),
          _listSection(
            title: texts.packFormDescriptors,
            highlightWhenEmpty: highlightWhenEmpty,
            keyPrefix: 'descriptor',
            controllers: _descriptorControllers,
            hints: possibleDescriptors,
            fieldLabel: texts.packFormDescriptorNumbered,
            hintText: texts.packFormDescriptorHint,
            addLabel: texts.packFormAddDescriptor,
            colored: true,
          ),
          _listSection(
            title: texts.packFormProcessing,
            highlightWhenEmpty: highlightWhenEmpty,
            keyPrefix: 'processing',
            controllers: _processingMethodControllers,
            hints: possibleProcessingMethods,
            fieldLabel: texts.packFormProcessingNumbered,
            hintText: texts.packFormProcessingHint,
            addLabel: texts.packFormAddProcessing,
          ),
          if (state.errorMessage != null) ...[
            const SizedBox(height: AppSpacing.s4),
            _FailurePlate(reason: state.errorMessage!),
          ],
          const SizedBox(height: AppSpacing.s6),
          AppButton(
            label: texts.packFormSubmit,
            icon: AppIcons.uiCheck,
            loading: state.isSubmitting,
            onPressed: state.isBusy || state.isSent ? null : _onSubmitTap,
          ),
        ],
      ),
    );
  }

  /// Раздел со списком значений: поля, кнопка «добавить ещё» и корзина у
  /// лишней строки.
  Widget _listSection({
    required String title,
    required bool highlightWhenEmpty,
    required String keyPrefix,
    required List<TextEditingController> controllers,
    required List<String> hints,
    required String Function(int number) fieldLabel,
    required String hintText,
    required String addLabel,
    bool colored = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(title),
        for (var index = 0; index < controllers.length; ++index) ...[
          if (index > 0) const SizedBox(height: AppSpacing.s4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextInputWithHints(
                  key: ValueKey('$keyPrefix-$index'),
                  hintsArray: hints,
                  colored: colored,
                  labelText: fieldLabel(index + 1),
                  highlightWhenEmpty: highlightWhenEmpty,
                  hintText: hintText,
                  controller: controllers[index],
                  onEditingFinished: _commitFields,
                  onHintSelected: () {
                    if (index == controllers.length - 1) _addField(controllers);
                  },
                ),
              ),
              if (controllers.length > 1)
                Padding(
                  // Ровняем корзину по самому полю, а не по подписи над ним.
                  padding: const EdgeInsets.only(top: AppSpacing.s4),
                  child: IconButton(
                    onPressed: () => _removeField(controllers, index),
                    tooltip: AppLocalizations.of(context).packFormRemoveLine,
                    icon: AppIcon(
                      AppIcons.uiTrash,
                      size: AppSizes.icon20,
                      color: context.colors.secondary,
                    ),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.s3),
        AppButton(
          label: addLabel,
          icon: AppIcons.uiPlus,
          kind: AppButtonKind.secondary,
          onPressed: () => _addField(controllers),
        ),
      ],
    );
  }
}

/// Пачка не уехала: сеть или сервер. Не тупик — набранное осталось в полях.
class _FailurePlate extends StatelessWidget {
  const _FailurePlate({required this.reason});

  final String reason;

  @override
  Widget build(BuildContext context) {
    return QuietSurface(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIcon(
            AppIcons.uiWarning,
            size: AppSizes.icon20,
            color: context.colors.error,
          ),
          const SizedBox(width: AppSpacing.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppLocalizations.of(context).packFormSubmitFailed,
                  style: context.texts.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: context.colors.onSurface,
                  ),
                ),
                const SizedBox(height: AppSpacing.s1),
                // Набранное никуда не делось: повторить можно той же кнопкой.
                Text(
                  AppLocalizations.of(context).packFormSubmitFailedNote(reason),
                  style: context.texts.labelSmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
