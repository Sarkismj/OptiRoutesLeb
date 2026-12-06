class ParsedQuery {
  const ParsedQuery({this.location, this.mode});

  final Map<String, dynamic>? location;

  /// 'Fastest', 'Cheapest' or 'Balanced'; null when the text doesn't say.
  final String? mode;
}

class QueryParser {
  static const Map<String, List<String>> _modeWords = {
    'Fastest': ['fastest', 'quickest', 'fast', 'quick', 'urgent', 'asap'],
    'Cheapest': ['cheapest', 'cheap', 'cheaper', 'save', 'saving', 'budget', 'economical'],
    'Balanced': ['balanced', 'balance', 'normal', 'default'],
  };

  static const Set<String> _stopWords = {
    'the', 'a', 'an', 'of', 'to', 'in', 'at', 'and', 'de', 'el', 'al',
  };

  static String _normalize(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static List<String> _tokens(String s) => _normalize(s)
      .split(' ')
      .where((t) => t.length > 1 && !_stopWords.contains(t))
      .toList();

  static ParsedQuery parse(
    String text,
    List<Map<String, dynamic>> locations,
  ) {
    final padded = ' ${_normalize(text)} ';

    String? mode;
    for (final entry in _modeWords.entries) {
      if (entry.value.any((word) => padded.contains(' $word '))) {
        mode = entry.key;
        break;
      }
    }

    final queryTokens = _tokens(text).toSet();

    Map<String, dynamic>? best;
    double bestScore = 0;
    int bestMatched = 0;

    for (final location in locations) {
      final name = location['name'];
      if (name is! String) continue;

      final nameTokens = _tokens(name);
      if (nameTokens.isEmpty) continue;

      final matched =
          nameTokens.where((t) => queryTokens.contains(t)).length;
      final score = matched / nameTokens.length;

      if (score > bestScore ||
          (score == bestScore && matched > bestMatched)) {
        best = location;
        bestScore = score;
        bestMatched = matched;
      }
    }

    return ParsedQuery(
      location: bestScore >= 0.5 ? best : null,
      mode: mode,
    );
  }
}