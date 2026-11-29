// Форма пачки без кода: всё, что человек видит на чужой упаковке.
//
// Экран собран из набора: подписи над полями, метки-подсказки, поднятая
// поверхность под главным блоком — как на остальных экранах. Раньше форма
// жила по своим правилам: половина подписей по-английски, свои скругления,
// свой выпадающий список и старая кнопка из другого набора.
//
// При ручном вводе имя пачки собирается из страны и региона. После чтения
// этикетки можно уточнить распознанное название лота.

import 'package:flutter/foundation.dart';
import 'package:pick_up_recipe/src/features/inserting_pack_info/domain/models/pack_recognition.dart';
import 'package:pick_up_recipe/src/features/packs/data_sources/remote/pack_service.dart';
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

  final _lot = TextEditingController();
  final _roaster = TextEditingController();
  final _roast = TextEditingController();
  final _weight = TextEditingController();
  final _filled = <String, String>{};
  final _filledLists = <String, List<String>>{};
  PackRecognition? _recognition;
  bool _reading = false;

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
    _recognition = form.recognition;
    _lot.text = form.labelDetails['title'] ?? '';
    _roaster.text = form.labelDetails['roaster'] ?? '';
    _roast.text = form.labelDetails['roast_level'] ?? '';
    _weight.text = form.labelDetails['weight_g'] ?? '';
    _seedFields(form);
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

    while (controllers.length <= incoming.length) {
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
    for (final controller in [_lot, _roaster, _roast, _weight]) {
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

  Future<void> _readLabel() async {
    final image = ref.read(formNotifierProvider).image;
    if (image == null || _reading) return;
    setState(() => _reading = true);
    PackRecognition result;
    try {
      result = await PackService().recognizeLabel(image);
    } catch (_) {
      result = const PackRecognition('error');
    }
    if (!mounted) return;
    setState(() {
      _reading = false;
      _recognition = result;
      if (result.succeeded) _applyLabel(result.fields);
      _keepLabel();
    });
  }

  // Only replace a value we filled, or one that is still empty. This also
  // preserves text being edited while the remote request is in flight.
  void _applyLabel(Map<String, dynamic> fields,
      {bool chooseCandidate = false}) {
    void fill(String key, TextEditingController controller, String text) {
      if (chooseCandidate ||
          controller.text.isEmpty ||
          controller.text == _filled[key]) {
        controller.text = text;
        _filled[key] = text;
      } else {
        _filled.remove(key);
      }
    }

    void fillList(String key, List<TextEditingController> controllers) {
      final current = _valuesOf(controllers);
      if (chooseCandidate ||
          current.isEmpty ||
          listEquals(current, _filledLists[key])) {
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
    final score = fields['sca'] as num?;
    fill(
        'sca',
        _scaScoreController,
        score != null &&
                score == score.roundToDouble() &&
                score >= 70 &&
                score <= 100
            ? score.toInt().toString()
            : '');
    fill('variety', _varietyController,
        PackRecognition.words(fields['variety']).join(', '));
    fill('title', _lot, fields['title']?.toString() ?? '');
    fill('roaster', _roaster, fields['roaster']?.toString() ?? '');
    fill('roast_level', _roast, fields['roast_level']?.toString() ?? '');
    fill('weight_g', _weight, fields['weight_g']?.toString() ?? '');
    fillList('descriptors', _descriptorControllers);
    fillList('processing', _processingMethodControllers);
    _commitFields();
  }

  void _keepLabel() {
    ref.read(formNotifierProvider.notifier).updateLabel(_recognition, {
      'title': _lot.text,
      'roaster': _roaster.text,
      'roast_level': _roast.text,
      'weight_g': _weight.text,
    });
  }

  void _replacePhoto() {
    setState(() {
      _applyLabel({});
      _recognition = null;
      _keepLabel();
    });
  }

  void _useCandidate(Map<String, dynamic> pack) {
    setState(() => _applyLabel({
          'title': pack['pack_name'], 'roaster': pack['roaster_name'],
          'roast_level': pack['roast_level'], 'country': pack['pack_country'],
          'region': pack['region'], 'weight_g': pack['weight_g'],
          'variety': pack['pack_variety'],
          'processing': pack['pack_processing_method'],
          'descriptors': pack['pack_descriptors'],
          'sca': pack['pack_sca_score'],
          // The photo shows this bag's roast date, even when the lot is known.
          'roast_date': _recognition?.fields['roast_date'],
        }, chooseCandidate: true));
    _keepLabel();
  }

  void _onSubmitTap() async {
    if (_reading) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    // Сначала собираем набранное: последнее поле человек мог не закрыть —
    // с открытой клавиатурой ввод в нём формально не закончен.
    _commitFields();

    await ref.read(formNotifierProvider.notifier).submitForm(
          recognitionRunId:
              _recognition?.succeeded == true ? _recognition?.runId : null,
          lotTitle: _lot.text,
          roaster: _roaster.text.trim(),
          roastLevel: _roast.text.trim(),
          weightGrams: int.tryParse(_weight.text.trim()),
          country: _countryInputController.text.trim(),
          region: _regionInputController.text.trim(),
          scaScore: int.tryParse(_scaScoreController.text.trim()) ?? 0,
          variety: _varietyController.text.trim(),
          processingMethod: _valuesToSend(_processingMethodControllers),
          roastDate: _dateInputController.text.trim(),
          descriptors: _valuesToSend(_descriptorControllers),
          image: ref.read(formNotifierProvider).image,
        );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(formNotifierProvider);
    final texts = AppLocalizations.of(context);

    // Подсказки — из справочников кабинета. Ни одна из пяти загрузок не
    // обязана удаться: пустой список означает поле без подсказок, а не
    // сломанную форму, и в этом виде она работала до появления словарей.
    String marked(String label, String key, TextEditingController controller) =>
        controller.text.isNotEmpty && _filled[key] == controller.text
            ? '$label ✓'
            : label;
    String markedGroup(String label, String key,
            List<TextEditingController> controllers) =>
        _valuesOf(controllers).isNotEmpty &&
                listEquals(_filledLists[key], _valuesOf(controllers))
            ? '$label ✓'
            : label;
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
          InsertingPackInfoCameraWidget(
              recognition: _recognition,
              reading: _reading,
              onRead: _readLabel,
              onReplace: _replacePhoto),
          if (_recognition?.candidates.isNotEmpty == true) ...[
            SectionTitle(texts.packRecognitionCandidate),
            for (final candidate in _recognition!.candidates)
              AppButton(
                  label: [candidate['pack_name'], candidate['roaster_name']]
                      .whereType<String>()
                      .where((s) => s.isNotEmpty)
                      .join(' · '),
                  kind: AppButtonKind.secondary,
                  onPressed: () => _useCandidate(candidate)),
          ],
          const SizedBox(height: AppSpacing.s5),
          HeroSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_recognition?.succeeded == true ||
                    [_lot, _roaster, _roast, _weight]
                        .any((field) => field.text.isNotEmpty))
                  for (final (key, label, controller) in [
                    ('title', texts.packRecognitionLot, _lot),
                    ('roaster', texts.packRecognitionRoaster, _roaster),
                    ('roast_level', texts.packRecognitionRoast, _roast),
                    ('weight_g', texts.packRecognitionWeight, _weight),
                  ]) ...[
                    TextInputWithHints(
                        key: ValueKey(key),
                        hintsArray: const [],
                        labelText: marked(label, key, controller),
                        controller: controller,
                        onEditingFinished: _keepLabel,
                        keyboardType: key == 'weight_g'
                            ? TextInputType.number
                            : TextInputType.text,
                        validator: key == 'weight_g'
                            ? (v) {
                                final grams = int.tryParse(v ?? '');
                                if (v == null ||
                                    v.isEmpty ||
                                    (grams != null &&
                                        grams > 0 &&
                                        grams <= 100000)) {
                                  return null;
                                }
                                return texts.packRecognitionWeight;
                              }
                            : null),
                    const SizedBox(height: AppSpacing.s4),
                  ],
                TextInputWithHints(
                  key: const ValueKey('country'),
                  hintsArray: possibleCountries,
                  labelText: marked(texts.packFormCountry, 'country',
                      _countryInputController),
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
                  labelText: marked(
                      texts.packFormRegion, 'region', _regionInputController),
                  hintText: texts.packFormRegionHint,
                  controller: _regionInputController,
                  onEditingFinished: _commitFields,
                ),
                const SizedBox(height: AppSpacing.s4),
                TextInputWithHints(
                  key: const ValueKey('variety'),
                  hintsArray: possibleVariety,
                  labelText: marked(
                      texts.packFormVariety, 'variety', _varietyController),
                  hintText: texts.packFormVarietyHint,
                  controller: _varietyController,
                  onEditingFinished: _commitFields,
                ),
                const SizedBox(height: AppSpacing.s4),
                NumberInput(
                  key: const ValueKey('sca'),
                  controller: _scaScoreController,
                  labelText: marked(
                      texts.packFormScaScore, 'sca', _scaScoreController),
                  hintText: '86',
                  minimalPercentageNumber: 70,
                  onEditingFinished: _commitFields,
                ),
                const SizedBox(height: AppSpacing.s4),
                DateInputField(
                  key: const ValueKey('roast-date'),
                  missingDateMessage: _recognition?.succeeded == true
                      ? texts.packRecognitionChooseDate
                      : null,
                  labelText: marked(texts.packFormRoastDate, 'roast_date',
                      _dateInputController),
                  controller: _dateInputController,
                  onEditingFinished: _commitFields,
                ),
              ],
            ),
          ),
          _listSection(
            title: markedGroup(texts.packFormDescriptors, 'descriptors',
                _descriptorControllers),
            keyPrefix: 'descriptor',
            controllers: _descriptorControllers,
            hints: possibleDescriptors,
            fieldLabel: texts.packFormDescriptorNumbered,
            hintText: texts.packFormDescriptorHint,
            addLabel: texts.packFormAddDescriptor,
            colored: true,
          ),
          _listSection(
            title: markedGroup(texts.packFormProcessing, 'processing',
                _processingMethodControllers),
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
            onPressed: _reading ? null : _onSubmitTap,
          ),
        ],
      ),
    );
  }

  /// Раздел со списком значений: поля, кнопка «добавить ещё» и корзина у
  /// лишней строки.
  Widget _listSection({
    required String title,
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
