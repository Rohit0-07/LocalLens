class FlagSummary {
  const FlagSummary({this.counts = const {}, this.hasFlagged = false});

  final Map<String, int> counts;
  final bool hasFlagged;
  int get total => counts.values.fold(0, (sum, value) => sum + value);

  static const labels = {
    'spam': 'flag_category_spam',
    'abuse': 'flag_category_abuse',
    'pii': 'flag_category_pii',
    'fake_report': 'flag_category_fake',
    'other': 'flag_category_other',
  };

  factory FlagSummary.fromJson(Map<String, dynamic>? json) {
    final counts = json?['counts'] as Map<String, dynamic>? ?? const {};
    return FlagSummary(
      counts: {
        for (final key in labels.keys)
          if (counts[key] case int value when value > 0) key: value,
      },
      hasFlagged: json?['has_flagged'] == true,
    );
  }
}
