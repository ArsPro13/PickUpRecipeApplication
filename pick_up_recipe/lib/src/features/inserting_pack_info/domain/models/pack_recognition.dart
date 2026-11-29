class PackRecognition {
  const PackRecognition(this.status, {this.runId, this.fields = const {}});

  final String status;
  final int? runId;
  final Map<String, dynamic> fields;
  bool get succeeded => status == 'ok' || status == 'fallback_ok';

  int? get scaScore {
    final score = fields['sca'];
    if (score is num &&
        score >= 70 &&
        score <= 100 &&
        score == score.roundToDouble()) {
      return score.toInt();
    }
    return null;
  }

  bool get hasFormValues =>
      scaScore != null ||
      const [
        'country',
        'region',
        'variety',
        'roast_date',
        'descriptors',
        'processing'
      ].any((key) => words(fields[key]).isNotEmpty);

  factory PackRecognition.fromJson(Map<String, dynamic> json) =>
      PackRecognition(
        json['status'] as String,
        runId: json['run_id'] as int?,
        fields: json['fields'] as Map<String, dynamic>? ?? const {},
      );

  static List<String> words(Object? value) {
    if (value is String) return value.trim().isEmpty ? [] : [value.trim()];
    if (value is List) {
      return value
          .whereType<String>()
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }
    return [];
  }
}
