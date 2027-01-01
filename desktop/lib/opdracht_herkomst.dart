/// Waar een opdracht voor een zone vandaan komt: een knop in de app, de widget, of een mediaknop (vergrendelscherm, melding,
/// oortjes, auto). En hoelang geleden het scherm aangeraakt werd.
///
/// Oudejaarsnacht 2026: "All Night Long" stopte door een pauze van de gsm, en daarna sprong de iPad naar het volgende
/// nummer. Saber: "Er heeft nochtans niemand op iets geklikt". zones.log zei alleen van welk toestel het kwam, dus bleef het
/// gissen. Nu staat het erbij.
library;

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

enum Opdrachtkant {
  scherm('scherm'),
  widget('widget'),
  mediaknop('mediaknop (vergrendelscherm, melding of oortjes)');

  const Opdrachtkant(this.tekst);
  final String tekst;
}

/// Alles wat [werk] verstuurt, ook later, komt van [kant].
R vanKant<R>(Opdrachtkant kant, R Function() werk) => runZoned(werk, zoneValues: {_sleutel: kant});

/// Waar de opdracht die nu verstuurd wordt vandaan komt.
Opdrachtkant get kantNu => Zone.current[_sleutel] as Opdrachtkant? ?? Opdrachtkant.scherm;

const _sleutel = #opdrachtKant;

/// Houdt bij wanneer je dit toestel voor het laatst aanraakte of een toets indrukte.
class Opdrachtherkomst {
  Opdrachtherkomst({DateTime Function()? klok}) : _klok = klok ?? DateTime.now;
  final DateTime Function() _klok;

  DateTime? _aangeraakt, _getoetst;
  PointerDeviceKind _waarmee = PointerDeviceKind.touch;
  String _toets = '';

  void start() {
    GestureBinding.instance.pointerRouter.addGlobalRoute(aanraking);
    HardwareKeyboard.instance.addHandler(toets);
  }

  void aanraking(PointerEvent e) {
    if (e is! PointerDownEvent && e is! PointerUpEvent) return;
    _aangeraakt = _klok();
    _waarmee = e.kind;
  }

  /// Kijkt alleen mee. Letters en cijfers krijgen geen naam: wat je typt hoort niet in een logboek.
  bool toets(KeyEvent e) {
    if (e is KeyDownEvent) {
      _getoetst = _klok();
      final naam = e.logicalKey == LogicalKeyboardKey.space ? 'spatie' : e.logicalKey.keyLabel;
      _toets = naam.length > 1 ? '$naam ' : '';
    }
    return false;
  }

  String _geleden(DateTime t) {
    final ms = _klok().difference(t).inMilliseconds;
    return ms < 10000 ? '$ms ms geleden' : '${ms ~/ 1000} s geleden';
  }

  /// Gaat mee met de opdracht, en komt op de pc in zones.log.
  String regel({AppLifecycleState? staat}) {
    final app = switch (staat) {
      null => 'onbekend',
      AppLifecycleState.resumed => 'open',
      AppLifecycleState.inactive => 'half open',
      _ => 'dicht',
    };
    final met = _waarmee == PointerDeviceKind.touch ? '' : ' (${_waarmee.name})';
    return [
      kantNu.tekst,
      'app $app',
      if (_aangeraakt case final t?) 'aangeraakt$met ${_geleden(t)}' else 'niet aangeraakt',
      if (_getoetst case final t?) 'toets $_toets${_geleden(t)}',
    ].join(', ');
  }
}

final herkomst = Opdrachtherkomst();

/// [hoe] zoals een toestel het stuurde, klaar voor een regel in het logboek. Leeg van een toestel met een oudere versie.
String hoeVoorLog(Object? hoe) {
  if (hoe is! String) return '';
  final s = hoe.replaceAll(RegExp(r'[\x00-\x1f\x7f]+'), ' ').trim();
  return s.isEmpty ? '' : ' · ${s.length > 160 ? s.substring(0, 160) : s}';
}
