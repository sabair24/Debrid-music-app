/// De keuzes van Saber voor de foto van een artiest, en hoe ze veranderen ("Foto kiezen", 19-12-2026).
///
/// Alles van één artiest zit in één vak: soort → waarde, zoals het in `artist_art_choice.json` op de pc staat en met de
/// catalogus meereist ([kArtSoorten]). Hier staat alleen wat er met zo'n vak gebeurt; bewaren, ophalen en tekenen doen
/// anderen. Een vak wordt nooit ter plekke verbouwd: elke wijziging geeft een nieuw vak, en dat gaat in één keer naar de pc.
///
/// Een foto blijft een webadres, ook al bewaart de pc het origineel: een toestel dat nog niet bijgewerkt is, kan hem zo
/// nog tonen.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha1;

import 'beeldvorm.dart';
import 'lan/vaste_naam.dart' show kPcHost;

/// Een foto die je zelf vond of van je toestel haalde: het adres waaronder hij bewaard wordt, en de bytes.
typedef GevondenFoto = ({String adres, Uint8List bytes});

/// Waar een foto komt te staan. Saber koos één foto die de app overal op maat snijdt, "per plek iets anders kan".
enum Fotoplek { alle, breed, staand, rond }

/// Een andere foto voor één artiest, zoals de pc haar doorgeeft: de sleutel van de artiest, zijn hele vak, en het merk van alle
/// keuzes ervoor en erna (`LibraryStore.fotoMerk`).
typedef ArtiestFotoWissel = ({String sleutel, Map<String, String> vak, String van, String naar});

/// Hoeveel foto's er bij "Eerder gekozen" blijven staan, en hoeveel verwijderde de app onthoudt.
const int kEerderHoogstens = 5, kNooitMeerHoogstens = 60;

/// Onder welke naam de pc een foto bewaart, en waaronder een toestel ernaar vraagt.
String fotoHash(String adres) => sha1.convert(utf8.encode(adres)).toString();

final _eigen = RegExp('^https://${RegExp.escape(kPcHost)}/artiestfoto/[0-9a-f]{40}\\.jpg\$');

/// Het adres van een foto uit je eigen fotogalerij of van je schijf: die staat alleen op de pc. [hash] is die van de bytes.
String eigenFotoAdres(String hash) => 'https://$kPcHost/artiestfoto/$hash.jpg';
bool isEigenFoto(String adres) => _eigen.hasMatch(adres);

List<String> _regels(String? s) => s == null ? const [] : [for (final r in s.split('\n')) if (r.isNotEmpty) r];

List<String> eerdereFotos(Map<String, String> vak) => _regels(vak[kSoortEerder]);
Set<String> nooitMeer(Map<String, String> vak) => {..._regels(vak[kSoortNooitMeer])};
bool heeftGeenFoto(Map<String, String>? vak) => vak?[kSoortGeenFoto] == '1';

/// De foto's die er nu gekozen zijn, elk één keer.
Set<String> gekozenFotos(Map<String, String> vak) => {
      for (final s in const [kSoortLiggend, kSoortStaand, 'portrait'])
        if (vak[s] case final u? when u.isNotEmpty) u,
    };

/// De foto voor het rondje en de kaarten: je eigen portret, en anders dezelfde foto als in de kop.
String? rondAdres(Map<String, String>? vak) {
  if (vak == null || heeftGeenFoto(vak)) return null;
  for (final s in const ['portrait', kSoortLiggend, kSoortStaand]) {
    if (vak[s] case final u? when u.isNotEmpty) return u;
  }
  return null;
}

void _zetLijst(Map<String, String> vak, String soort, Iterable<String> regels) {
  if (regels.isEmpty) {
    vak.remove(soort);
  } else {
    vak[soort] = regels.join('\n');
  }
}

/// [vak] bijwerken nadat de foto's van [voor] naar de huidige gingen: wat weg is, staat vooraan bij "Eerder gekozen".
void _onthoud(Map<String, String> vak, Set<String> voor) {
  final nu = gekozenFotos(vak);
  _zetLijst(vak, kSoortEerder,
      {...voor.difference(nu), ...eerdereFotos(vak)}.where((u) => !nu.contains(u)).take(kEerderHoogstens));
}

/// [vak] met de foto [adres] op [plek], en de uitsneden [koppen] (`kop_pc` → waarde) die erbij horen.
///
/// Een uitsnede hoort bij de foto waarvoor ze gemaakt is: staat er op een plek een andere foto dan daarnet, dan gaat haar
/// oude uitsnede weg en kiest de app zelf op de gezichten, tenzij [koppen] er een nieuwe voor heeft.
Map<String, String> metFoto(Map<String, String> vak, String adres,
    {Fotoplek plek = Fotoplek.alle, Map<String, String> koppen = const {}}) {
  final n = {...vak};
  final voor = gekozenFotos(vak);
  final was = {for (final p in _perKop.entries) p.key: p.value(vak)};
  n.remove(kSoortGeenFoto);
  switch (plek) {
    case Fotoplek.alle:
      n[kSoortLiggend] = adres;
      n.remove(kSoortStaand);
      n.remove('portrait');
    case Fotoplek.breed:
      // De gsm en het rondje vallen terug op de brede foto. Wie alleen de brede verandert, wil die twee houden zoals ze zijn.
      if (vak[kSoortLiggend] case final oud? when oud.isNotEmpty && oud != adres) {
        n.putIfAbsent(kSoortStaand, () => oud);
        n.putIfAbsent('portrait', () => oud);
      }
      n[kSoortLiggend] = adres;
    case Fotoplek.staand:
      n[kSoortStaand] = adres;
    case Fotoplek.rond:
      n['portrait'] = adres;
  }
  for (final p in _perKop.entries) {
    if (p.value(n) != was[p.key]) n.remove(p.key);
  }
  for (final k in koppen.entries) {
    if (k.value.isEmpty) {
      n.remove(k.key);
    } else {
      n[k.key] = k.value;
    }
  }
  _zetLijst(n, kSoortNooitMeer, nooitMeer(vak).where((u) => u != adres));
  _onthoud(n, voor);
  return n;
}

/// [vak] met één losse [soort] foto, zoals een app van voor 3.9.827 ze stuurt. Die weet niets van "Geen foto" en uitsneden per
/// foto: een oude "Geen foto" hield de nieuwe foto weg, en een oude uitsnede sneed ze verkeerd. Een leeg [adres] laat de app
/// daar weer kiezen.
Map<String, String> metLosseFoto(Map<String, String> vak, String soort, String adres) {
  final n = {...vak};
  final voor = gekozenFotos(vak);
  n.remove(kSoortGeenFoto);
  if (adres.isEmpty) {
    n.remove(soort);
  } else {
    n[soort] = adres;
  }
  for (final p in _perKop.entries) {
    if (p.value(n) != p.value(vak)) n.remove(p.key);
  }
  _zetLijst(n, kSoortNooitMeer, nooitMeer(vak).where((u) => u != adres));
  _onthoud(n, voor);
  return n;
}

/// Per uitsnede: welke foto ze uitsnijdt.
final Map<String, String? Function(Map<String, String>)> _perKop = {
  'kop_pc': (v) => v[kSoortLiggend],
  'kop_tv': (v) => v[kSoortLiggend],
  'kop_gsm': (v) => v[kSoortStaand] ?? v[kSoortLiggend],
  'kop_staand': (v) => v[kSoortStaand] ?? v[kSoortLiggend],
  kSoortKopRond: (v) => v['portrait'] ?? v[kSoortLiggend] ?? v[kSoortStaand],
};

void _wisFotos(Map<String, String> n) {
  for (final s in [kSoortLiggend, kSoortStaand, 'portrait', kSoortGeenFoto, ..._perKop.keys]) {
    n.remove(s);
  }
}

/// [vak] nadat de foto's in [weg] verwijderd zijn: ze komen nooit meer vanzelf terug. [volgende] is de foto die de app in de
/// plaats zet; zonder is er geen foto meer en toont de app de naam op een effen achtergrond.
Map<String, String> zonderFoto(Map<String, String> vak, {required Set<String> weg, String? volgende}) {
  final n = {...vak};
  final voor = gekozenFotos(vak);
  _wisFotos(n);
  if (volgende == null) {
    n[kSoortGeenFoto] = '1';
  } else {
    n[kSoortLiggend] = volgende;
  }
  _zetLijst(n, kSoortNooitMeer, {...weg, ...nooitMeer(vak)}.where((u) => u != volgende).take(kNooitMeerHoogstens));
  _onthoud(n, {...weg, ...voor});
  return n;
}

/// [vak] zonder eigen keuze: de app kiest weer. Wat je verwijderde, blijft verwijderd.
Map<String, String> appKiest(Map<String, String> vak) {
  final n = {...vak};
  final voor = gekozenFotos(vak);
  _wisFotos(n);
  _onthoud(n, voor);
  return n;
}

/// Wat de pc bewaart van een vak dat een toestel stuurt: alleen bekende soorten, adressen waarvan [mag] ja zegt (of een
/// eigen foto), en uitsneden die [KopInstelling.lees] begrijpt.
Map<String, String> schoonVak(Map<Object?, Object?> ruw, {required bool Function(String adres) mag}) {
  bool goed(String u) => isEigenFoto(u) || (u.length <= 2048 && !u.contains('\n') && mag(u));
  final n = <String, String>{};
  for (final soort in kArtSoorten) {
    final w = ruw[soort];
    if (w is! String || w.isEmpty) continue;
    if (soort == kSoortGeenFoto) {
      if (w == '1') n[soort] = w;
    } else if (soort == kSoortEerder || soort == kSoortNooitMeer) {
      _zetLijst(n, soort,
          _regels(w).where(goed).take(soort == kSoortEerder ? kEerderHoogstens : kNooitMeerHoogstens).toList());
    } else if (soort.startsWith('kop_')) {
      final k = KopInstelling.lees(w);
      if (k != null) n[soort] = k.schrijf();
    } else if (goed(w)) {
      n[soort] = w;
    }
  }
  if (heeftGeenFoto(n)) {
    for (final s in [kSoortLiggend, kSoortStaand, 'portrait', ..._perKop.keys]) {
      n.remove(s);
    }
  }
  return n;
}
