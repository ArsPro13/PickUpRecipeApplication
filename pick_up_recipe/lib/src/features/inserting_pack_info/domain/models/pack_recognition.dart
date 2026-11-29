class PackRecognition {
  const PackRecognition(this.status,
      {this.runId,
      this.fields = const {},
      this.raw = const {},
      this.candidates = const []});

  final String status;
  final int? runId;
  final Map<String, dynamic> fields;
  final Map<String, dynamic> raw;
  final List<Map<String, dynamic>> candidates;

  bool get succeeded => status == 'ok' || status == 'fallback_ok';

  factory PackRecognition.fromJson(Map<String, dynamic> json) =>
      PackRecognition(
        json['status'] as String,
        runId: json['run_id'] as int?,
        fields: json['fields'] as Map<String, dynamic>? ?? const {},
        raw: json['raw'] as Map<String, dynamic>? ?? const {},
        candidates: (json['candidates'] as List? ?? [])
            .whereType<Map<String, dynamic>>()
            .toList(),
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

  Iterable<String> get unmatched sync* {
    final score = raw['sca'] ?? fields['sca'];
    if (score is num && score != score.roundToDouble()) yield 'SCA $score';
    for (final key in ['country', 'region', 'variety', 'processing']) {
      final found = words(fields[key]).map((s) => s.toLowerCase()).toSet();
      for (final word in words(raw[key])) {
        if (!found.contains(word.toLowerCase()) &&
            found.length < words(raw[key]).length) {
          yield word;
        }
      }
    }
  }
}
