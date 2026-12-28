/// Wat de muziekwidget op het startscherm van de gsm toont (Saber, 28-12-2026). Zuiver: geen speler, geen kanaal, geen
/// schijf. Wie het doorgeeft en de knoppen uitvoert, staat in widget_brug.dart; tekenen doet Kotlin (map `widget/`).
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'models.dart';
import 'player.dart' show RepeatMode, kAlleenHierZin;

/// Een nummer dat straks komt. [plek] is de plek in de wachtrij, om erheen te springen.
class StraksRegel {
  const StraksRegel({required this.plek, required this.titel, required this.artiest, this.hoes});
  final int plek;
  final String titel, artiest;
  final String? hoes;

  Map<String, Object?> toMap() => {'plek': plek, 'titel': titel, 'artiest': artiest, 'hoes': hoes};

  @override
  bool operator ==(Object other) =>
      other is StraksRegel &&
      other.plek == plek &&
      other.titel == titel &&
      other.artiest == artiest &&
      other.hoes == hoes;
  @override
  int get hashCode => Object.hash(plek, titel, artiest, hoes);
}

/// Een van de laatste platen, voor als er niets speelt.
class WidgetPlaat {
  const WidgetPlaat({required this.sleutel, required this.titel, this.hoes});
  final String sleutel, titel;
  final String? hoes;

  Map<String, Object?> toMap() => {'sleutel': sleutel, 'titel': titel, 'hoes': hoes};

  @override
  bool operator ==(Object other) =>
      other is WidgetPlaat && other.sleutel == sleutel && other.titel == titel && other.hoes == hoes;
  @override
  int get hashCode => Object.hash(sleutel, titel, hoes);
}

class WidgetStand {
  const WidgetStand({
    required this.sleutel,
    required this.titel,
    required this.artiest,
    required this.album,
    required this.speelt,
    required this.positieMs,
    required this.duurMs,
    required this.op,
    this.shuffle = false,
    this.herhaal = RepeatMode.off,
    this.volume,
    this.hart,
    this.waar,
    this.fout,
    this.radio = false,
    this.vinyl = false,
    this.hoes,
    this.schijf,
    this.achter,
    this.straks = const [],
    this.platen = const [],
  });

  /// Welk nummer dit is ([nummerSleutel]); leeg als er geen nummer klaarstaat.
  final String sleutel;
  final String titel, artiest, album;
  final bool speelt;

  /// De plek in het nummer op tijdstip [op] (ms sinds 1970).
  final int positieMs, duurMs, op;
  final bool shuffle;
  final RepeatMode herhaal;

  /// Het volume van de zone die speelt (0–100), of null: dan gaat het over de gsm zelf.
  final int? volume;

  /// Null: dit nummer kan geen hartje krijgen (het staat niet in de bibliotheek).
  final bool? hart;

  /// De naam van de speaker of het toestel waar het klinkt, of null als dat de gsm is.
  final String? waar;

  /// Waarom het niet speelt of niet luistert ("Woonkamer is niet bereikbaar"), op de plek van de artiest.
  final String? fout;
  final bool radio, vinyl;

  /// Bestandsnamen in de map van de widget.
  final String? hoes, schijf, achter;
  final List<StraksRegel> straks;
  final List<WidgetPlaat> platen;

  /// Dezelfde stand, met wat een knop net veranderde. De bestandsnamen en de lijsten blijven.
  WidgetStand met({bool? speelt, bool? shuffle, RepeatMode? herhaal, int? volume, bool? hart, String? fout}) =>
      WidgetStand(
        sleutel: sleutel,
        titel: titel,
        artiest: artiest,
        album: album,
        speelt: speelt ?? this.speelt,
        positieMs: positieMs,
        duurMs: duurMs,
        op: op,
        shuffle: shuffle ?? this.shuffle,
        herhaal: herhaal ?? this.herhaal,
        volume: volume ?? this.volume,
        hart: hart ?? this.hart,
        waar: waar,
        fout: fout ?? this.fout,
        radio: radio,
        vinyl: vinyl,
        hoes: hoes,
        schijf: schijf,
        achter: achter,
        straks: straks,
        platen: platen,
      );

  Map<String, Object?> toMap() => {
        'sleutel': sleutel,
        'titel': titel,
        'artiest': artiest,
        'album': album,
        'speelt': speelt,
        'positieMs': positieMs,
        'duurMs': duurMs,
        'op': op,
        'shuffle': shuffle,
        'herhaal': herhaal.name,
        'volume': volume,
        'hart': hart,
        'waar': waar,
        'fout': fout,
        'radio': radio,
        'vinyl': vinyl,
        'hoes': hoes,
        'schijf': schijf,
        'achter': achter,
        'straks': [for (final r in straks) r.toMap()],
        'platen': [for (final p in platen) p.toMap()],
      };

  /// Alles wat je ziet, behalve de tijd.
  List<Object?> get _beeld => [
        sleutel, titel, artiest, album, speelt, duurMs, shuffle, herhaal, volume, hart, waar, fout, radio, vinyl, //
        hoes, schijf, achter,
        straks.length, ...straks, platen.length, ...platen,
      ];
}

/// Een fout van de speler ([PlayerStore.speelFout]) zoals ze op een widget past: zonder de technische reden erachter.
String? korteFout(String? fout) {
  if (fout == null) return null;
  if (fout == kAlleenHierZin) return kWidgetNietHier;
  final kern = fout.split(' — ').first;
  return switch (kern) {
    'Kan dit nummer niet openen' => 'Nummer opent niet',
    'Je pc is niet te bereiken' || 'Geen verbinding met je pc' => kWidgetPcWeg,
    _ => kern,
  };
}

const kWidgetPcWeg = 'Pc niet bereikbaar';
const kWidgetNietHier = 'Niet op dit toestel';

/// Zoveel mag de tijd afwijken van wat de widget zelf al telt.
const kWidgetSprongMs = 1500;

/// Moet de widget opnieuw? De lopende tijd telt niet: die telt de widget zelf, zonder de app.
bool standVeranderd(WidgetStand? oud, WidgetStand nieuw) {
  if (oud == null) return true;
  final a = oud._beeld, b = nieuw._beeld;
  if (a.length != b.length) return true;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return true;
  }
  final verwacht = oud.positieMs + (oud.speelt ? nieuw.op - oud.op : 0);
  return (nieuw.positieMs - verwacht).abs() > kWidgetSprongMs;
}

/// De eerste [hoeveel] nummers na plek [nu].
List<StraksRegel> straksUit(List<Track> rij, int nu, {int hoeveel = 3}) {
  if (nu < 0) return const [];
  return [
    for (var i = nu + 1; i < rij.length && i <= nu + hoeveel; i++)
      StraksRegel(plek: i, titel: rij[i].title, artiest: rij[i].artist),
  ];
}

/// De laatste [hoeveel] platen: laatst gehoord eerst ([geopendOp], ms), dan laatst toegevoegd.
List<Album> laatstePlaten(Iterable<Album> albums, int? Function(Track t) geopendOp, {int hoeveel = 4}) {
  final rij = <({Album al, int gehoord})>[];
  for (final al in albums) {
    if (al.isSingle || al.tracks.isEmpty) continue;
    var laatst = 0;
    for (final t in al.tracks) {
      final op = geopendOp(t) ?? 0;
      if (op > laatst) laatst = op;
    }
    rij.add((al: al, gehoord: laatst));
  }
  rij.sort((a, b) {
    final d = b.gehoord.compareTo(a.gehoord);
    return d != 0 ? d : b.al.addedMs.compareTo(a.al.addedMs);
  });
  final gezien = <String>{};
  return [for (final r in rij) if (gezien.add(plaatSleutel(r.al))) r.al].take(hoeveel).toList();
}

String _kort(String s) => md5.convert(utf8.encode(s)).toString().substring(0, 16);

/// Een plaat of een nummer zonder pad: dat is op een toestel een stroomadres, en hoort niet in een widget.
String plaatSleutel(Album al) => _kort('${al.artist}\u0000${al.title}\u0000${al.edition ?? ''}');
String nummerSleutel(Track t) => _kort([t.path, t.title, t.artist, t.album].join('\u0000'));

/// Zoveel harder mag het volume met één tik: een misser op het laatste vakje zet de speaker niet voluit.
const kVolumeTik = 20;

/// Het volume na een tik op vakje [vakje] (1–10). Nog eens op het eerste vakje: stil.
int volumeNaTik(int nu, int vakje) {
  if (vakje == 1 && nu > 0 && nu <= 10) return 0;
  final doel = (vakje * 10).clamp(0, 100);
  return doel > nu + kVolumeTik ? nu + kVolumeTik : doel;
}
