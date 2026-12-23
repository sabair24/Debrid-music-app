/// "Jouw smaak" zoals het scherm hem toont en zoals het taalmodel hem hoort (Saber, 23-12-2026: "Zien en bijsturen"). De pc maakt
/// het; een toestel vraagt het via `/api/smaak`. Hoe zwaar iets weegt, staat in `smaak.dart`.
library;

import 'dart:math' as math;

import 'nieuwe_releases.dart' show EigenArtiest, relevantie;
import 'ontdek.dart' show OntdekEigen;
import 'organize.dart' show artistKey;
import 'smaak.dart';

typedef SmaakArtiest = ({String naam, double gewicht, String reden, Sturing? sturing});

/// [deel]: hoeveel procent van je bibliotheek.
typedef SmaakHoek = ({String hoek, String naam, bool taal, int deel, Sturing? sturing});

class SmaakOverzicht {
  const SmaakOverzicht({this.artiesten = const [], this.hoeken = const [], this.jaren = const {}, this.melding = ''});

  /// Zwaarst eerst, zonder wat je uitzette; dat staat achteraan, zodat je het terug kan zetten.
  final List<SmaakArtiest> artiesten;

  /// Grootste eerst: genres en talen door elkaar ([SmaakHoek.taal]).
  final List<SmaakHoek> hoeken;

  /// Decennium → procent van je bibliotheek, op volgorde.
  final Map<int, int> jaren;

  /// Iets wat je moet weten over een bron, bijvoorbeeld dat Last.fm weigert. Leeg: alles in orde.
  final String melding;

  bool get leeg => artiesten.isEmpty;

  Map<String, dynamic> toJson() => {
        'artiesten': [
          for (final a in artiesten)
            [a.naam, (a.gewicht * 10).round() / 10, a.reden, if (a.sturing != null) a.sturing!.name],
        ],
        'hoeken': [for (final h in hoeken) [h.hoek, h.deel, if (h.sturing != null) h.sturing!.name]],
        'jaren': {for (final e in jaren.entries) '${e.key}': e.value},
        if (melding.isNotEmpty) 'melding': melding,
      };

  static SmaakOverzicht? fromJson(Object? j) {
    if (j is! Map || j['artiesten'] is! List) return null;
    return SmaakOverzicht(
      artiesten: [
        for (final a in j['artiesten'] as List)
          if (a is List && a.length >= 3 && a[1] is num)
            (
              naam: '${a[0]}',
              gewicht: (a[1] as num).toDouble(),
              reden: '${a[2]}',
              sturing: a.length > 3 ? Sturing.uit(a[3]) : null,
            ),
      ],
      hoeken: [
        for (final h in (j['hoeken'] as List? ?? const []))
          if (h is List && h.length >= 2 && h[1] is num)
            (
              hoek: '${h[0]}',
              naam: hoekNaam('${h[0]}'),
              taal: hoekIsTaal('${h[0]}'),
              deel: (h[1] as num).toInt(),
              sturing: h.length > 2 ? Sturing.uit(h[2]) : null,
            ),
      ],
      jaren: {
        for (final e in (j['jaren'] as Map? ?? const {}).entries)
          if (int.tryParse('${e.key}') case final d? when e.value is num) d: (e.value as num).toInt(),
      },
      melding: '${j['melding'] ?? ''}',
    );
  }

  /// Hetzelfde overzicht nadat je [naam] op [v] zette (null: weer gewoon): voor het scherm, voordat de pc antwoordt. De volgorde
  /// blijft staan, anders verspringt de rij onder je vinger.
  SmaakOverzicht metArtiest(String naam, Sturing? v) => SmaakOverzicht(
        artiesten: [
          for (final a in artiesten)
            if (artistKey(a.naam) == artistKey(naam)) (naam: a.naam, gewicht: a.gewicht, reden: a.reden, sturing: v) else a,
        ],
        hoeken: hoeken,
        jaren: jaren,
        melding: melding,
      );

  SmaakOverzicht metHoek(String hoek, Sturing? v) => SmaakOverzicht(
        artiesten: artiesten,
        hoeken: [
          for (final h in hoeken)
            if (h.hoek == hoek) (hoek: h.hoek, naam: h.naam, taal: h.taal, deel: h.deel, sturing: v) else h,
        ],
        jaren: jaren,
        melding: melding,
      );
}

/// Zoveel artiesten gaan mee naar het scherm; wie je zelf bijstuurde, staat er altijd bij.
const int kSmaakArtiesten = 200;

/// [gewicht] op het overzicht is zonder je eigen bijsturing: de knop ernaast zegt die.
SmaakOverzicht maakSmaakOverzicht(List<OntdekEigen> nummers, List<EigenArtiest> artiesten, SmaakGegevens smaak,
    {String melding = '', int hoogstens = kSmaakArtiesten}) {
  Sturing? van(EigenArtiest a) => smaak.artiesten[artistKey(a.naam)];
  double kaal(EigenArtiest a) =>
      smaakGewicht(nummers: a.nummers, zelf: a.zelf, geliefd: a.geliefd, beurten: a.beurten, vroeger: a.vroeger);
  final op = [...artiesten]..sort((a, b) {
      final uitA = van(a) == Sturing.niet, uitB = van(b) == Sturing.niet;
      if (uitA != uitB) return uitA ? 1 : -1;
      final v = relevantie(b).compareTo(relevantie(a));
      return v != 0 ? v : a.naam.compareTo(b.naam);
    });
  final perHoek = <String, int>{};
  for (final a in artiesten) {
    perHoek[a.hoek] = (perHoek[a.hoek] ?? 0) + math.max(1, a.nummers);
  }
  final alle = perHoek.values.fold(0, (s, n) => s + n);
  final perTien = <int, int>{};
  for (final n in nummers) {
    final j = n.jaar ?? 0;
    if (j > 1900) perTien[j ~/ 10 * 10] = (perTien[j ~/ 10 * 10] ?? 0) + 1;
  }
  final metJaar = perTien.values.fold(0, (s, n) => s + n);
  return SmaakOverzicht(
    artiesten: [
      for (final (i, a) in op.indexed)
        if (i < hoogstens || van(a) != null)
          (
            naam: a.naam,
            gewicht: kaal(a),
            reden: smaakReden(nummers: a.nummers, zelf: a.zelf, geliefd: a.geliefd, vroeger: a.vroeger),
            sturing: van(a),
          ),
    ],
    hoeken: [
      for (final e in (perHoek.entries.toList()..sort((a, b) => b.value != a.value ? b.value - a.value : a.key.compareTo(b.key))))
        (
          hoek: e.key,
          naam: hoekNaam(e.key),
          taal: hoekIsTaal(e.key),
          deel: alle == 0 ? 0 : (e.value * 100 / alle).round(),
          sturing: smaak.hoeken[e.key],
        ),
    ],
    jaren: {
      for (final d in perTien.keys.toList()..sort())
        if ((perTien[d]! * 100 / metJaar).round() case final p when p > 0) d: p,
    },
    melding: melding,
  );
}

/// Je smaak in enkele regels voor "Zeg wat je wil horen", alleen voor wat je zin openlaat. Leeg zonder smaak.
String smaakZin(SmaakOverzicht? o) {
  if (o == null || o.leeg) return '';
  final wie = [for (final a in o.artiesten) if (a.sturing != Sturing.niet) a.naam].take(20).join(', ');
  final waar = [
    for (final h in o.hoeken)
      if (h.deel >= 3 && h.hoek != 'overig' && h.sturing != Sturing.niet) '${h.naam} ${h.deel}%',
  ].take(8).join(', ');
  final wanneer = [for (final e in o.jaren.entries) if (e.value >= 5) '${e.key}s ${e.value}%'].join(', ');
  final nooit = [for (final a in o.artiesten) if (a.sturing == Sturing.niet) a.naam].take(20).join(', ');
  return '''

De smaak van deze persoon, ALLEEN voor wat de zin openlaat (een vage vraag als "iets rustigs"). Wat in de zin staat gaat
altijd voor: noemt die een artiest, genre, land, taal of jaar, dan volg je dat, ook als het niets met deze smaak te maken heeft.
- Liefste artiesten: $wie
- Genres en talen: $waar
- Jaren: $wanneer${nooit.isEmpty ? '' : '\n- Niet voorstellen, tenzij de zin hen noemt: $nooit'}
''';
}
