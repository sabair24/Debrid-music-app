/// Je luistergeschiedenis van vóór deze app, blijvend.
///
/// Saber scrobbelde van 2017 tot november 2023 naar Last.fm (10.722 keer). De app haalde daar de 1000 meest gespeelde nummers en
/// 50 artiesten van op en bewaarde ze een dag. Sinds 01-12-2026 geeft Last.fm zonder betaald account niets meer (zie
/// [LastfmWeigering]), en was die geschiedenis overal weg: "Vroeger veel gespeeld", het profiel van de radio en van Claude. Saber,
/// 23-12-2026: *"Zonder Last.fm verder"*, en alles telt even zwaar, hoe oud ook. Dus één keer halen — op de pc uit wat er nog
/// bewaard is, op een toestel bij de pc — en daarna altijd uit het eigen bestand.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'lastfm.dart' show LastfmGespeeld;
import 'nieuwe_releases.dart' show hoofdartiest;
import 'organize.dart' show artistKey;

/// De meest gespeelde nummers en artiesten, elk met hoe vaak.
class Luistergeschiedenis {
  Luistergeschiedenis({this.nummers = const [], this.artiesten = const []});

  final List<LastfmGespeeld> nummers;
  final List<({String naam, int keer})> artiesten;

  bool get leeg => nummers.isEmpty && artiesten.isEmpty;

  /// Hoe vaak je elke artiest speelde ([artistKey] → keer), gasten bij de hoofdartiest. De artiestenlijst telt al zijn nummers,
  /// ook die niet bij de eerste duizend zitten: het hoogste van de twee geldt.
  late final Map<String, int> perArtiest = _telPerArtiest();

  Map<String, int> _telPerArtiest() {
    final uit = <String, int>{};
    for (final n in nummers) {
      final k = artistKey(hoofdartiest(n.artiest));
      if (k.isNotEmpty) uit[k] = (uit[k] ?? 0) + n.keer;
    }
    for (final a in artiesten) {
      final k = artistKey(hoofdartiest(a.naam));
      if (k.isNotEmpty) uit[k] = math.max(uit[k] ?? 0, a.keer);
    }
    return uit;
  }

  Map<String, dynamic> toJson() => {
        'nummers': [for (final n in nummers) [n.artiest, n.titel, n.keer]],
        'artiesten': [for (final a in artiesten) [a.naam, a.keer]],
      };

  static Luistergeschiedenis? fromJson(Object? j) {
    if (j is! Map) return null;
    final g = Luistergeschiedenis(
      nummers: [
        for (final n in (j['nummers'] as List? ?? const []))
          if (n is List && n.length == 3 && n[2] is num)
            (artiest: '${n[0]}', titel: '${n[1]}', keer: (n[2] as num).toInt()),
      ],
      artiesten: [
        for (final a in (j['artiesten'] as List? ?? const []))
          if (a is List && a.length == 2 && a[1] is num) (naam: '${a[0]}', keer: (a[1] as num).toInt()),
      ],
    );
    return g.leeg ? null : g;
  }
}

/// Waar de geschiedenis woont: [bestand], en zolang dat er niet is, [bron]. Een leeg of mislukt antwoord wordt nooit bewaard.
class Geschiedeniskast {
  Geschiedeniskast({required this.bestand, required this.bron});

  final File bestand;
  final Future<Luistergeschiedenis?> Function() bron;

  Luistergeschiedenis? _nu;
  Future<Luistergeschiedenis?>? _bezig;

  /// Wat er al gelezen is, zonder te wachten.
  Luistergeschiedenis? get nu => _nu;

  Future<Luistergeschiedenis?> haal() async {
    if (_nu case final g?) return g;
    final werk = _bezig ??= _haal();
    try {
      return await werk;
    } finally {
      _bezig = null;
    }
  }

  Future<Luistergeschiedenis?> _haal() async {
    try {
      if (await bestand.exists()) {
        final g = Luistergeschiedenis.fromJson(jsonDecode(await bestand.readAsString()));
        if (g != null) return _nu = g;
      }
    } catch (_) {/* kapot: dan de bron */}
    Luistergeschiedenis? g;
    try {
      g = await bron();
    } catch (_) {/* later opnieuw */}
    if (g == null || g.leeg) return null;
    _nu = g;
    try {
      await bestand.parent.create(recursive: true);
      final tmp = File('${bestand.path}.nieuw');
      await tmp.writeAsString(jsonEncode(g.toJson()), flush: true);
      await tmp.rename(bestand.path);
    } catch (_) {/* de volgende start opnieuw */}
    return g;
  }
}
