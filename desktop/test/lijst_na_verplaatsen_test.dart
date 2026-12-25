/// Een AI-lijst na een verplaatsing: wat al klonk komt achteraan, en gaat niet verloren.
///
/// **Gemeten op kerstavond (24-12-2026).** De lijst van 116 nummers was die ochtend begonnen en een paar keer verplaatst.
/// Wat vóór een verplaatsing klonk, viel uit het plan van de zone die overnam: 19 nummers, waaronder Last Christmas en
/// All I Want for Christmas, kwamen de hele avond niet aan bod. Was de rest op, dan herhaalde de radio met twee tegelijk
/// uit wat er die avond al geklonken had — nooit een van die 19.
library;

import 'dart:async';
import 'dart:io';

import 'package:debridmusic/ai_lijst.dart';
import 'package:debridmusic/ai_lijst_spelen.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/player.dart';
import 'package:debridmusic/radio.dart';
import 'package:debridmusic/radiovoorraad.dart';
import 'package:flutter_test/flutter_test.dart';

const _w = Haalstand.wacht;
const _o = Haalstand.onderweg;
const _k = Haalstand.klaar;
const _g = Haalstand.geland;
const _r = Haalstand.inRij;
const _m = Haalstand.mislukt;

Track _t(int i) => Track(
    path: 'nr$i.flac', title: 'Nummer $i', artist: 'Artiest $i', album: '', duration: const Duration(seconds: 200));

/// Een lijst van [n] nummers; [ontbreekt] zijn er (nog) niet.
AiLijstVoorstel _lijst(int n, {Set<int> ontbreekt = const {}}) => AiLijstVoorstel(
      naam: 'Kerstavond & Feest',
      zin: 'kerst',
      hoeken: const [(naam: 'Kerst', aandeel: 100)],
      nummers: [
        for (var i = 1; i <= n; i++)
          LijstNummer(
              artiest: 'Artiest $i',
              titel: 'Nummer $i',
              bron: ontbreekt.contains(i) ? LijstBron.deezer : LijstBron.eigen,
              eigenId: ontbreekt.contains(i) ? null : 'nr$i',
              seconden: 200)
      ],
      reserve: [],
    );

List<Radioplek> _plan(AiLijstVoorstel v, {int? huidig, List<int> gehoord = const []}) => aiLijstPlan(v,
    vanId: (id) => _t(int.parse(id.substring(2))),
    eigen: (a, t) => null,
    idVan: (t) => t.path.replaceAll('.flac', ''),
    huidig: huidig == null ? null : _t(huidig),
    gehoord: [for (final i in gehoord) _t(i)]);

List<int> _nrs(Iterable<Radioplek> p) => [for (final x in p) int.parse(x.titel.split(' ').last)];

class _Bron implements Radiobron {
  _Bron([this.antwoord]);
  final Future<Track?> Function(Radioplek p)? antwoord;
  @override
  Future<String?> begin() async => null;
  @override
  void einde() {}
  @override
  void staak() {}
  @override
  Future<Track?> haal(Radioplek p) => antwoord?.call(p) ?? Completer<Track?>().future;
  @override
  Future<bool> vergeet({required String pad, required String artiest, required String titel}) async => true;
}

class _Speler implements PlayerStore {
  final rij = <RadioItem>[];
  int index = 0;
  @override
  Future<List<RadioItem>> Function()? radioExtend;
  @override
  void Function(List<RadioItem> gespeeld)? bijRadioEinde;
  @override
  void Function(RadioItem item, {required bool bestand})? bijRadioOverslaan;
  @override
  bool get playing => true;
  @override
  bool get radioDroog => false;
  @override
  bool get wilVerder => false;
  @override
  List<RadioItem> get radioQueue => rij;
  @override
  int get radioIndex => index;
  @override
  Duration duration = const Duration(seconds: 200);
  @override
  Duration positieErgens = Duration.zero;
  @override
  Future<void> playRadio(List<RadioItem> items, {int start = 0}) async => rij
    ..clear()
    ..addAll(items);
  @override
  void voegToeAanRadio(List<RadioItem> meer) => rij.addAll(meer);
  @override
  void addListener(void Function() listener) {}
  @override
  void removeListener(void Function() listener) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  List<int> get nrs => [for (final it in rij) int.parse(it.title.split(' ').last)];
}

void main() {
  group('het plan', () {
    test('DE KERN: wat al klonk staat achteraan, het langst geleden eerst — en is niet weg', () {
      final p = _plan(_lijst(8), huidig: 5, gehoord: [3, 1, 2]);
      expect(_nrs(p), [5, 4, 6, 7, 8, 3, 1, 2]);
      expect(_nrs(p.where((x) => x.eerder)), [3, 1, 2]);
    });

    test('klonk iets twee keer, dan telt de laatste keer', () {
      final p = _plan(_lijst(5), huidig: 5, gehoord: [1, 2, 3, 1]);
      expect(_nrs(p), [5, 4, 2, 3, 1]);
    });

    test('het spelende nummer komt er niet nog eens bij, en wat niet (meer) in de lijst staat ook niet', () {
      final p = _plan(_lijst(4), huidig: 2, gehoord: [1, 2, 99]);
      expect(_nrs(p), [2, 3, 4, 1]);
    });
  });

  group('wanneer het weer aan bod komt', () {
    List<Haalstand> uit(List<Haalstand> s, {int eerderVanaf = 2, int vooruit = 0, int? rest}) => eerderAchteraan(s,
        eerder: [for (var i = 0; i < s.length; i++) i >= eerderVanaf], vooruit: vooruit, restSeconden: rest);

    test('zolang er nog iets klaarstaat dat niet klonk: niet', () {
      expect(uit([_r, _k, _k, _k], rest: 10), [_r, _k, _m, _m]);
      expect(uit([_r, _g, _k, _k], rest: 10), [_r, _g, _m, _m]);
    });

    test('komt er nog iets binnen, dan pas als het bijna stil valt, en met hoogstens twee', () {
      expect(uit([_r, _o, _k, _k, _k], rest: 180), [_r, _o, _m, _m, _m], reason: 'nog drie minuten: eerst het nieuwe');
      expect(uit([_r, _o, _k, _k, _k], rest: 40), [_r, _o, _k, _k, _m]);
      expect(uit([_r, _w, _k, _k, _k], vooruit: 1, rest: 40), [_r, _w, _k, _m, _m]);
      expect(uit([_r, _w, _k, _k, _k], vooruit: 2, rest: 40), [_r, _w, _m, _m, _m]);
      expect(uit([_r, _o, _k, _k, _k]), [_r, _o, _k, _k, _m], reason: 'lengte onbekend: liever muziek dan stilte');
    });

    test('is al het andere geweest, dan gewoon de rest van de lijst', () {
      expect(uit([_r, _r, _k, _k, _w], rest: 600), [_r, _r, _k, _k, _w]);
      expect(uit([_r, _m, _k, _k], rest: 600), [_r, _m, _k, _k], reason: 'niet te vinden telt niet meer mee');
    });

    test('wat er eerder klonk en hier nog gehaald moet worden, gaat niet vóór', () {
      expect(uit([_r, _o, _w, _k], rest: 180), [_r, _o, _m, _m]);
    });

    test('niets dat eerder klonk: niets verandert', () {
      final s = [_r, _w, _o, _k, _g, _m];
      expect(eerderAchteraan(s, eerder: const [], vooruit: 0, restSeconden: 5), s);
    });
  });

  group('de radio', () {
    late Directory wortel;
    setUp(() {
      wortel = Directory.systemTemp.createTempSync('dm_lijst_eerder_');
      setAppDirForTest(wortel.path);
    });
    tearDown(() {
      try {
        wortel.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('DE KERN: na een verplaatsing klinkt de hele lijst, met wat al klonk als laatste', () async {
      final s = _Speler();
      final r = RadioBesturing(speler: s, bron: _Bron());
      addTearDown(r.stop);
      final plan = _plan(_lijst(12), huidig: 5, gehoord: [1, 2, 3, 4]);
      await r.start(plan, naam: 'Kerst', lijst: 'pl1', aantal: plan.length);
      for (var i = 0; i < 30; i++) {
        r.tikVoorToets();
        if (s.index < s.rij.length - 1) s.index++;
      }
      expect(s.nrs, [5, 6, 7, 8, 9, 10, 11, 12, 1, 2, 3, 4]);
    });

    test('een nummer dat nog binnenkomt gaat vóór wat al klonk', () async {
      final klaar = Completer<Track?>();
      final s = _Speler();
      final r = RadioBesturing(speler: s, bron: _Bron((p) => klaar.future));
      addTearDown(r.stop);
      final plan = _plan(_lijst(4, ontbreekt: {4}), huidig: 3, gehoord: [1, 2]);
      await r.start(plan, naam: 'Kerst', lijst: 'pl1', aantal: plan.length);
      r.tikVoorToets();
      expect(s.nrs, [3], reason: 'nummer 3 duurt nog ruim drie minuten');
      klaar.complete(_t(4));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      r.tikVoorToets();
      expect(s.nrs, [3, 4, 1, 2]);
    });

    test('lukt dat nummer niet op tijd, dan geen stilte', () async {
      final s = _Speler();
      final r = RadioBesturing(speler: s, bron: _Bron());
      addTearDown(r.stop);
      final plan = _plan(_lijst(4, ontbreekt: {4}), huidig: 3, gehoord: [1, 2]);
      await r.start(plan, naam: 'Kerst', lijst: 'pl1', aantal: plan.length);
      s.positieErgens = const Duration(seconds: 150);
      r.tikVoorToets();
      expect(s.nrs, [3, 1, 2]);
    });
  });
}
