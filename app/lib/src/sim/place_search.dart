/// Search over the places served today (metro stations and surface stops), as in the Lite
/// app's station search but over the whole network the timetable knows. Pure Dart.
library;

import 'package:transit_core/transit_core.dart';

class PlaceMatch {
  const PlaceMatch({required this.place, required this.lines, required this.metro});

  final Place place;
  final List<String> lines;

  /// A metro station (listed first).
  final bool metro;
}

final _alphanumeric = RegExp(r'^[a-z0-9]$');

/// Lower case without accents or punctuation, so "liberta" finds "Libertà" and "s babila" finds
/// "S. Babila".
String foldForSearch(String text) {
  const accents = {
    'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ì': 'i', 'í': 'i', //
    'î': 'i', 'ï': 'i', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o', 'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ç': 'c',
  };
  final buffer = StringBuffer();
  var space = false;
  for (final rune in text.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    final folded = accents[char] ?? char;
    final alnum = _alphanumeric.hasMatch(folded);
    if (alnum) {
      if (space && buffer.isNotEmpty) buffer.write(' ');
      buffer.write(folded);
      space = false;
    } else {
      space = true;
    }
  }
  return buffer.toString();
}

class PlaceIndex {
  PlaceIndex(Iterable<PlaceMatch> places) : _entries = [for (final p in places) (foldForSearch(p.place.name), p)];

  final List<(String, PlaceMatch)> _entries;

  int get length => _entries.length;

  /// Places whose name contains every word of [query], each at the start of a word of the name.
  /// Metro stations first, then names that start with the query, then alphabetical.
  List<PlaceMatch> search(String query, {int limit = 30}) {
    final words = foldForSearch(query).split(' ').where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return const [];
    final hits = <(int, String, PlaceMatch)>[];
    for (final (name, match) in _entries) {
      final nameWords = name.split(' ');
      if (!words.every((w) => nameWords.any((n) => n.startsWith(w)))) continue;
      final rank = (match.metro ? 0 : 2) + (name.startsWith(words.first) ? 0 : 1);
      hits.add((rank, name, match));
    }
    hits.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    return [for (final h in hits.take(limit)) h.$3];
  }
}
