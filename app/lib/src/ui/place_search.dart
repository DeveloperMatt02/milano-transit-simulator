import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../sim/place_search.dart';
import '../theme/noorda.dart';
import 'line_badge.dart';

import 'package:transit_core/transit_core.dart';

/// The places search (Lite app: station search): returns the chosen place id.
class PlaceSearchDelegate extends SearchDelegate<String?> {
  PlaceSearchDelegate({required this.index, required this.lineModes, required AppLocalizations l10n})
    : _l10n = l10n,
      super(searchFieldLabel: l10n.searchPlaces, keyboardType: TextInputType.text);

  final PlaceIndex index;
  final Map<String, TransitMode> lineModes;
  final AppLocalizations _l10n;

  @override
  List<Widget> buildActions(BuildContext context) => [
    if (query.isNotEmpty)
      IconButton(
        tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
        icon: const Icon(Icons.clear),
        onPressed: () => query = '',
      ),
  ];

  @override
  Widget buildLeading(BuildContext context) => const BackButton();

  @override
  Widget buildResults(BuildContext context) => buildSuggestions(context);

  @override
  Widget buildSuggestions(BuildContext context) {
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    if (query.trim().isEmpty) return const SizedBox.shrink();
    final results = index.search(query);
    if (results.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(_l10n.stationsNoResults, style: TextStyle(color: p.fg2)),
      );
    }
    return ListView.separated(
      itemCount: results.length,
      separatorBuilder: (_, _) => Divider(height: 1, color: p.hair),
      itemBuilder: (context, i) {
        final match = results[i];
        return ListTile(
          minTileHeight: 56,
          title: Text(
            match.place.name,
            style: TextStyle(fontWeight: match.metro ? FontWeight.w800 : FontWeight.w600, color: p.fg),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final line in match.lines.take(8))
                  LineBadge(line, mode: lineModes[line] ?? TransitMode.metro, size: 20),
                if (match.lines.length > 8) Text('+${match.lines.length - 8}', style: TextStyle(color: p.fg3)),
              ],
            ),
          ),
          onTap: () => close(context, match.place.id),
        );
      },
    );
  }
}
