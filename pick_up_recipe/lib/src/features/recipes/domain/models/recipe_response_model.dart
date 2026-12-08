import 'package:json_annotation/json_annotation.dart';
import 'package:pick_up_recipe/src/features/recipes/domain/models/recipe_response_step_model.dart';

part 'recipe_response_model.g.dart';

@JsonSerializable()
class RecipeResponseModel {
  late int id;

  // 0 — у рецепта нет пачки: так устроен справочный рецепт метода.
  // null в JSON именно это и означает, а не ошибку данных.
  @JsonKey(name: "pack_id", defaultValue: 0)
  late int packId;

  @JsonKey(name: "grinder_id")
  late int grinderId;

  @JsonKey(name: "grind_step")
  late String grindStep;

  @JsonKey(name: "grind_sub_step")
  late String? grindSubStep;

  /// Исходные параметры пересчёта и отпечаток полученной версии.
  @JsonKey(name: 'scale_basis', includeIfNull: false)
  Map<String, dynamic>? scaleBasis;

  late int water;

  late double load;

  late int time;

  late String date;

  late String device;

  // Поля формата рецепта v1. Все необязательные: у исторических рецептов их
  // нет, и запрашивать их у сервера как обязательные значит уронить разбор
  // на первой же старой записи.

  /// Название рецепта. Пусто — показываем метод заваривания.
  @JsonKey(defaultValue: '')
  late String title;

  @JsonKey(defaultValue: '')
  late String notes;

  /// Температура воды. Раньше клиент подставлял сюда 95 для всех рецептов.
  late double? temperature;

  /// Крупность помола словами — slug из справочника.
  @JsonKey(name: "grind_descriptor", defaultValue: '')
  late String grindDescriptor;

  /// Уровень агитации 0…4.
  @JsonKey(name: "agitation_level")
  late int? agitationLevel;

  @JsonKey(name: "brew_method_id")
  late int? brewMethodId;

  /// У чашки уже есть оценка.
  ///
  /// Считает сервер вместе со списком (см. recipeColumns в reciperepo): иначе
  /// список не отличит неоценённую чашку от оценённой, не спросив про каждую
  /// карточку отдельно. Умолчание false: у старых ответов поля нет, и «не
  /// знаем» здесь безопаснее трактовать как «не оценено» — человек увидит
  /// предложение оценить, а не молчание.
  @JsonKey(name: "has_estimation", defaultValue: false)
  late bool hasEstimation;

  /// Когда по рецепту заваривали последний раз — время старта, как его
  /// записал сервер. null — не заваривали ни разу, либо сервер ещё не умеет
  /// это считать: тогда карточка показывает дату сохранения версии.
  @JsonKey(name: "last_brewed_at")
  late String? lastBrewedAt;

  late List<RecipeResponseStepModel> steps;

  RecipeResponseModel({
    required this.id,
    required this.packId,
    required this.grinderId,
    required this.grindStep,
    required this.grindSubStep,
    required this.water,
    this.scaleBasis,
    required this.load,
    required this.time,
    required this.date,
    required this.device,
    required this.title,
    required this.notes,
    required this.temperature,
    required this.grindDescriptor,
    required this.agitationLevel,
    required this.brewMethodId,
    required this.steps,
    this.lastBrewedAt,
  });

  factory RecipeResponseModel.fromJson(Map<String, dynamic> json) =>
      _$RecipeResponseModelFromJson(json);

  Map<String, dynamic> toJson() => _$RecipeResponseModelToJson(this);
}
