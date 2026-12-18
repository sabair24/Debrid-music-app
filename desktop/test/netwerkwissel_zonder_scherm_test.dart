/// De netwerkmeldingen op een toestel waar de app eerst zonder scherm draait.
///
/// **Waarom.** Op de Shield start OntvangerDienst de app zonder scherm, op een gsm doet Android Auto of een mediaknop dat.
/// Het kanaal `debridmusic/netwerk` hing alleen aan MainActivity. De app vroeg één keer om meldingen, niemand antwoordde,
/// en ze vroeg het nooit meer: wifi naar mobiel merkte ze dan pas bij de poll van vijftien seconden. Dezelfde fout als
/// bij de microfoon (inspraak_zonder_scherm_test.dart).
library;

import 'dart:async';

import 'package:debridmusic/netwerkwissel.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _naam = 'debridmusic/netwerk';
const _codec = StandardMethodCodec();

Map<String, Object> _net(String transport, [String netwerk = '100']) =>
    {'soort': 'standaard-beschikbaar', 'netwerk': netwerk, 'transport': transport, 'gevalideerd': true};

/// De kant van het toestel (Netwerkwacht.kt), op het echte kanaal en met dezelfde afspraken: zolang niets het kanaal
/// aansloot is het antwoord leeg, wie begint te luisteren krijgt eerst wat er nu is, en daarna alleen echte wissels.
class _Toestel {
  _Toestel(this.t, this.nu) {
    t.binding.defaultBinaryMessenger.setMockMessageHandler(_naam, _antwoord);
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMessageHandler(_naam, null));
  }
  final WidgetTester t;
  Map<String, Object> nu;
  bool aangesloten = false;
  bool _oor = false;
  int keerGeluisterd = 0;

  /// Houdt het eerstvolgende antwoord vast.
  Completer<void>? traag;

  Future<ByteData?> _antwoord(ByteData? vraag) async {
    final niemand = !aangesloten;
    final wacht = traag;
    traag = null;
    if (wacht != null) await wacht.future;
    if (niemand) return null;
    final m = _codec.decodeMethodCall(vraag);
    if (m.method == 'cancel') _oor = false;
    if (m.method == 'listen') {
      keerGeluisterd++;
      _oor = true;
      _stuur();
    }
    return _codec.encodeSuccessEnvelope(null);
  }

  void _stuur() => unawaited(t.binding.defaultBinaryMessenger
      .handlePlatformMessage(_naam, _codec.encodeSuccessEnvelope(nu), (_) {}));

  void wissel(Map<String, Object> naar) {
    nu = naar;
    if (_oor) _stuur();
  }
}

void main() {
  late List<String> wissels, log;
  setUp(() {
    wissels = [];
    log = [];
  });

  Netwerkwacht begin() {
    final w = Netwerkwacht(
      bron: netwerkGebeurtenissen(true),
      log: log.add,
      bijWissel: (waarom) async => wissels.add(waarom),
    )..start();
    addTearDown(w.stop);
    return w;
  }

  Future<void> rust(WidgetTester t) => t.pump(const Duration(seconds: 1));

  Future<void> uitBeeld(WidgetTester t) async {
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pump();
  }

  Future<void> inBeeld(WidgetTester t) async {
    for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pump();
  }

  testWidgets('DE KERN: zonder scherm begonnen, en na het openen telt een wissel meteen', (t) async {
    final toestel = _Toestel(t, _net('wifi'));
    await uitBeeld(t);
    final wacht = begin();
    await rust(t);

    toestel.aangesloten = true; // MainActivity is er
    await inBeeld(t);
    await rust(t);
    wissels.clear();

    toestel.wissel(_net('mobiel', '101'));
    await rust(t);
    expect(wissels, hasLength(1), reason: 'anders wacht de app op de poll van vijftien seconden');
    expect(wissels.single, contains('mobiel'));
    expect(wacht.geenNetwerk, isFalse);
  });

  testWidgets('gewisseld vóór het openen: de eerste stand telt dan als wissel, niet als beginstand', (t) async {
    final toestel = _Toestel(t, _net('wifi'));
    await uitBeeld(t);
    begin();
    await rust(t);

    toestel.wissel(_net('mobiel', '101')); // de deur uit; niemand hoort het
    toestel.aangesloten = true;
    await inBeeld(t);
    await rust(t);
    expect(wissels, hasLength(1), reason: 'de app koos haar adres op de wifi van daarvoor');
    expect(wissels.single, contains('mobiel'));
  });

  testWidgets('nog niemand bij de eerste keer in beeld: dan opnieuw bij de volgende', (t) async {
    final toestel = _Toestel(t, _net('wifi'));
    await uitBeeld(t);
    begin();
    await inBeeld(t);
    await uitBeeld(t);
    toestel.aangesloten = true;
    await inBeeld(t);
    expect(toestel.keerGeluisterd, 1);
  });

  testWidgets('komt het scherm er terwijl het eerste antwoord nog onderweg is, dan telt dat mee', (t) async {
    final toestel = _Toestel(t, _net('wifi'));
    final traag = toestel.traag = Completer<void>();
    await uitBeeld(t);
    begin();
    toestel.aangesloten = true;
    await inBeeld(t);
    expect(toestel.keerGeluisterd, 1);
    traag.complete(); // het late "niemand" van vóór het scherm
    await rust(t);
    wissels.clear();
    toestel.wissel(_net('mobiel', '101'));
    await rust(t);
    expect(wissels, hasLength(1), reason: 'dat late antwoord zet de meldingen niet weer uit');
  });

  testWidgets('niemand die antwoordt, is geen fout in het foutenlogboek', (t) async {
    _Toestel(t, _net('wifi'));
    final fouten = <FlutterErrorDetails>[];
    final oud = FlutterError.onError;
    FlutterError.onError = fouten.add;
    begin();
    await rust(t);
    FlutterError.onError = oud;
    expect(fouten, isEmpty);
  });

  testWidgets('DE GRENS: met scherm begonnen telt de beginstand niet, en vraagt hij het niet nog eens', (t) async {
    final toestel = _Toestel(t, _net('wifi'))..aangesloten = true;
    begin();
    await rust(t);
    expect(wissels, isEmpty, reason: 'het netwerk dat er al was, is geen wissel');
    expect(log.last, startsWith('netwerk: beginstand'));

    await uitBeeld(t);
    await inBeeld(t);
    await rust(t);
    expect(toestel.keerGeluisterd, 1);
    expect(wissels, isEmpty, reason: 'in beeld komen is geen wissel');

    toestel.wissel(_net('mobiel', '101'));
    await rust(t);
    expect(wissels, hasLength(1));
  });
}
