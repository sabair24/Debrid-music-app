/// De hoezen die in het geheugen liggen, per pad van het eerste nummer van hun album.
///
/// **Waarom een grens (Saber, 18-12-2026, de Shield: 836 MB, en het systeem sloot de app telkens af).** Gemeten op de
/// Shield met de Dart VM-service: 375 van de 440 MB Dart-geheugen was hoezen. Elk toestel hield van elk album de jpg vast
/// (1448 stuks van gemiddeld 143 KB), ook als dienst zonder scherm, en na een warme start zelfs twee keer. Een Mac of een
/// gsm kan dat missen; een tv met 3 GB, waar ook video op speelt, niet. Daar houdt deze kast hoogstens [plafond] bytes:
/// wat het langst niet gevraagd werd, gaat eruit en komt van de schijf van het toestel terug zodra het weer in beeld is
/// (`LibraryStore.hoesVan`).
library;

import 'dart:collection';
import 'dart:typed_data';

class HoezenKast {
  HoezenKast({this.bijWeg});

  /// Hoogstens zoveel bytes. Null: geen grens, alles blijft (elk toestel behalve een tv).
  int? get plafond => _plafond;
  int? _plafond;
  set plafond(int? v) {
    _plafond = v;
    if (v != null) krimp(v);
  }

  /// Deze hoes ging eruit: ook het album moet hem loslaten, anders blijft hij gewoon in het geheugen.
  void Function(String pad, Uint8List bytes)? bijWeg;

  /// Het langst niet gevraagd staat vooraan.
  final LinkedHashMap<String, Uint8List> _in = LinkedHashMap();

  int _bytes = 0;

  /// Hoeveel er nu in ligt.
  int get bytes => _bytes;
  int get aantal => _in.length;
  Iterable<String> get paden => _in.keys;

  Uint8List? operator [](String pad) => _in[pad];

  void operator []=(String pad, Uint8List bytes) {
    final oud = _in.remove(pad);
    if (oud != null) _bytes -= oud.length;
    _in[pad] = bytes;
    _bytes += bytes.length;
    final p = _plafond;
    if (p != null) krimp(p, behalve: {pad});
  }

  /// Deze hoes is nu in beeld: hij gaat als laatste weg.
  void raak(String pad) {
    final b = _in.remove(pad);
    if (b != null) _in[pad] = b;
  }

  void vergeet(String pad) {
    final b = _in.remove(pad);
    if (b == null) return;
    _bytes -= b.length;
    bijWeg?.call(pad, b);
  }

  /// Zet alles onder het pad dat [naar] zegt, in dezelfde volgorde; null: eruit.
  void herschik(String? Function(String pad, Uint8List bytes) naar) {
    final alles = [..._in.entries];
    _in.clear();
    _bytes = 0;
    for (final e in alles) {
      final pad = naar(e.key, e.value);
      if (pad == null) {
        bijWeg?.call(e.key, e.value);
        continue;
      }
      final al = _in.remove(pad);
      if (al != null) _bytes -= al.length;
      _in[pad] = e.value;
      _bytes += e.value.length;
    }
  }

  /// Laat los tot er hoogstens [over] bytes zijn, het langst niet gevraagde eerst. Wat in [behalve] staat, blijft.
  void krimp(int over, {Set<String> behalve = const {}}) {
    if (_bytes <= over) return;
    for (final pad in [..._in.keys]) {
      if (_bytes <= over) return;
      if (!behalve.contains(pad)) vergeet(pad);
    }
  }
}
