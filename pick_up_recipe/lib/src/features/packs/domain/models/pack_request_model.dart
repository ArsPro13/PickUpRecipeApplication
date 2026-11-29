import 'package:intl/intl.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:pick_up_recipe/core/converters.dart';

part 'pack_request_model.g.dart';

@JsonSerializable()
class PackRequestModel {
  @JsonKey(name: "pack_country")
  late String packCountry;

  @JsonKey(name: "pack_date")
  late String packDate;

  @JsonKey(name: "pack_descriptors")
  late List<String> packDescriptors;

  @JsonKey(name: "pack_image")
  late String packImage;

  @JsonKey(name: "pack_name")
  late String packName;

  @JsonKey(name: "pack_processing_method")
  late List<String> packProcessingMethod;

  @JsonKey(name: "pack_sca_score")
  late int packScaScore;

  @JsonKey(name: "pack_variety")
  late String packVariety;

  @JsonKey(name: 'recognition_run_id', includeIfNull: false)
  final int? recognitionRunId;
  @JsonKey(includeIfNull: false)
  final String? region;
  @JsonKey(name: 'weight_g', includeIfNull: false)
  final int? weightGrams;
  @JsonKey(name: 'roaster_name', includeIfNull: false)
  final String? roasterName;
  @JsonKey(name: 'roast_level', includeIfNull: false)
  final String? roastLevel;

  PackRequestModel({
    this.recognitionRunId,
    this.region,
    this.weightGrams,
    this.roasterName,
    this.roastLevel,
    required this.packCountry,
    required this.packDate,
    required this.packDescriptors,
    required this.packImage,
    required this.packName,
    required this.packProcessingMethod,
    required this.packScaScore,
    required this.packVariety,
  });

  Map<String, dynamic> toStringMap() {
    final date = DateFormat('dd.MM.yyyy').tryParseStrict(packDate);
    if (date == null && recognitionRunId != null) {
      throw const FormatException(
          'Choose the roast date before saving the recognized label.');
    }
    return {
      if (recognitionRunId != null) 'recognition_run_id': recognitionRunId,
      if (region?.isNotEmpty == true) 'region': region,
      if (weightGrams != null) 'weight_g': weightGrams,
      if (roasterName?.isNotEmpty == true) 'roaster_name': roasterName,
      if (roastLevel?.isNotEmpty == true) 'roast_level': roastLevel,
      'pack_country': packCountry,
      'pack_date': convertDateToString(date ?? DateTime.now()),
      'pack_descriptors': packDescriptors,
      'pack_image': packImage,
      'pack_name': packName,
      'pack_processing_method': packProcessingMethod,
      'pack_sca_score': packScaScore,
      'pack_variety': packVariety,
    };
  }

  @override
  String toString() {
    return 'pack_country: $packCountry, pack_date: $packDate, pack_descriptors: $packDescriptors, pack_image: $packImage, pack_name: $packName, pack_processing_method: $packProcessingMethod, pack_sca_score: $packScaScore, pack_variety: $packVariety';
  }

  factory PackRequestModel.fromJson(Map<String, dynamic> json) =>
      _$PackRequestModelFromJson(json);

  Map<String, dynamic> toJson() => _$PackRequestModelToJson(this);
}
