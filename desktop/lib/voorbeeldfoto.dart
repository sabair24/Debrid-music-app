/// De foto's in de tegels van "Foto kiezen" ophalen, een paar tegelijk.
///
/// **Waarom.** Saber, 19-12-2026, op de gsm bij 3 Doors Down: de eerste tegel bleef leeg. Elke tegel vroeg zijn foto zelf, dus
/// alles op het scherm ging tegelijk naar Wikimedia. Die antwoordt dan "429 Too Many Requests", en de tegel vroeg het nooit
/// opnieuw. Nu gaan er hoogstens vier tegelijk, en [haalFotoVanWeb] wacht en vraagt het nog eens als het daar te druk is.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'artiestfoto_kast.dart';

class VoorbeeldRij {
  VoorbeeldRij({this.tegelijk = 4});

  final int tegelijk;

  /// Eén verbinding voor de hele rij: een nieuwe per foto kost telkens een paar keer heen en weer.
  final _client = http.Client();
  final _foto = <String, Future<Uint8List?>>{};
  final _wachtenden = Queue<Completer<void>>();
  int _bezig = 0;
  bool _dicht = false;

  /// De foto op [adres], of null als hij niet te krijgen is; dan vraagt een volgende keer het opnieuw.
  Future<Uint8List?> haal(String adres) => _foto[adres] ??= _haal(adres).then((b) {
        if (b == null) unawaited(_foto.remove(adres));
        return b;
      });

  Future<Uint8List?> _haal(String adres) async {
    if (_bezig >= tegelijk) {
      final beurt = Completer<void>();
      _wachtenden.add(beurt);
      await beurt.future;
    } else {
      _bezig++;
    }
    try {
      if (_dicht) return null;
      // Een toets zet [FotoKast.vanWeb] om; die gaat niet naar het echte internet.
      return await (identical(FotoKast.vanWeb, haalFotoVanWeb)
          ? haalFotoVanWeb(adres, client: _client, zoekOp: InternetAddress.lookup)
          : FotoKast.vanWeb(adres));
    } finally {
      // De beurt gaat rechtstreeks door naar wie wacht.
      _wachtenden.isEmpty ? _bezig-- : _wachtenden.removeFirst().complete();
    }
  }

  /// Het venster is dicht: wie nog wacht, hoeft niet meer.
  void sluit() {
    _dicht = true;
    _client.close();
  }
}
