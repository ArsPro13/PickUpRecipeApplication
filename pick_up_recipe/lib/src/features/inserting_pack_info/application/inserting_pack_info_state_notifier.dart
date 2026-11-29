import '../domain/models/pack_recognition.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pick_up_recipe/src/features/inserting_pack_info/application/inserting_pack_info_state.dart';

abstract interface class PackInfoFormStateNotifier
    implements StateNotifier<PackInfoFormState> {
  /// Сохранить проверенную карточку и связать её с распознаванием, если оно было.
  Future<void> submitForm({
    String? lotTitle,
    int? recognitionRunId,
    String? roaster,
    String? roastLevel,
    int? weightGrams,
    required String country,
    required String region,
    required int scaScore,
    required String variety,
    required List<String>? processingMethod,
    required String roastDate,
    required List<String> descriptors,
    required String? image,
  });

  Future<void> updateForm({
    required String? country,
    required String? region,
    required String? scaScore,
    required String? variety,
    required List<String>? processingMethod,
    required String? roastDate,
    required List<String>? descriptors,
    required String? image,
  });

  Future<void> updateImage({
    required String image,
  });

  void updateLabel(PackRecognition? result, Map<String, String> details);

  Future<void> cleanForm();

  Future<void> startScanning();

  Future<void> finishScanning({String? error});

  Future<void> updateDescriptors({
    required List<String> descriptors,
  });

  Future<void> updateProcessingMethods({
    required List<String> processingMethods,
  });
}
