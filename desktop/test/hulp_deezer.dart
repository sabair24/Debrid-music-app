/// Deezer zonder internet: de antwoorden uit `fixtures/deezer.json`, voor `CatalogService(haalVoorToets:)` en
/// `RecommendService(haal:)`. Geen toets zelf.
///
/// **Waarom (17-12-2026).** De uitgavebouw van 3.9.819 viel om op vier toetsen die api.deezer.com echt bevroegen en nul
/// treffers kregen; dezelfde code was een half uur eerder groen. Een toets bewaakt hier het ontleden, niet of Deezer op
/// dat moment antwoordt. Tegen de echte Deezer: `recommend_live_test.dart`.
///
/// **De opname** is van 18-12-2026: wat `api.deezer.com` op deze adressen gaf, ingekort tot een paar regels per lijst en
/// tot de velden die de app leest. `total` is mee ingekort, en van `preview` is de tijdelijke handtekening weg.
library;

import 'dart:convert';
import 'dart:io';

class DeezerOpname {
  final Map<String, dynamic> _antwoorden =
      jsonDecode(File('test/fixtures/deezer.json').readAsStringSync()) as Map<String, dynamic>;

  /// Wat er gevraagd is en niet in de opname staat. De diensten slikken een fout in en geven een lege lijst; een toets
  /// kijkt daarom hier of hij leeg is, anders staat er alleen "0 treffers".
  final List<String> onbekend = [];

  Future<Map<String, dynamic>?> haal(String url) async {
    final antwoord = _antwoorden[_sleutel(url)];
    if (antwoord == null) {
      onbekend.add(url);
      throw StateError('niet opgenomen: $url');
    }
    return antwoord as Map<String, dynamic>;
  }

  /// Het pad en de zoektekst. `limit` telt niet mee, want de opname is zelf ingekort; een volgende pagina (`index`) wel,
  /// want die is er niet.
  static String _sleutel(String url) {
    final u = Uri.parse(url);
    if (u.origin != 'https://api.deezer.com') return url;
    final index = u.queryParameters['index'] ?? '0';
    final q = u.queryParameters['q'];
    return '${u.path}${q == null ? '' : '?q=$q'}${index == '0' ? '' : '#$index'}';
  }
}
