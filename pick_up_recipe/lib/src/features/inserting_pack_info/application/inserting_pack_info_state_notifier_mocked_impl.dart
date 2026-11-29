import 'inserting_pack_info_state_notifier_impl.dart';

class PackInfoFormStateMockedNotifierImpl
    extends PackInfoFormStateNotifierImpl {
  @override
  Future<void> submitForm({
    int? recognitionRunId,
    required String country,
    required String region,
    required int scaScore,
    required String variety,
    required List<String>? processingMethod,
    required String roastDate,
    required List<String> descriptors,
    required String? image,
  }) async {
    if (state.isBusy || state.isSent) return;
    state = state.copyWith(isSubmitting: true);

    try {
      await Future.delayed(const Duration(milliseconds: 3000));
      if (mounted) {
        state = state.copyWith(isSubmitting: false, savedPackId: 1);
      }
    } catch (e) {
      if (mounted) {
        state = state.copyWith(isSubmitting: false, errorMessage: e.toString());
      }
    }
  }
}
