// "Ontbrekende downloaden" zoekt één voor één (tien zoekopdrachten tegelijk naar Soulseek is een zoekstorm). Controle
// 06-12-2026: liep één van die nummers al, dan riep DownloadManager.zoekEnHaal zijn zoekopdracht nooit aan, kwam zijn
// beurt nooit vrij, en bleef elk volgend nummer eeuwig op "bron zoeken…" staan.
import 'dart:async';
import 'dart:io';

import 'package:debridmusic/een_voor_een.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('DE KERN: een beurt die nooit begint, houdt de rest niet tegen', () async {
    final rij = EenVoorEen();
    final gedaan = <String>[];
    final a = rij.zet<String, void>((inBeurt) async {
      await inBeurt(() async => gedaan.add('a'));
      return 'a';
    });
    // Dit nummer liep al: de zoekopdracht wordt nooit aangeroepen.
    final b = rij.zet<String, void>((_) async => 'b liep al');
    final c = rij.zet<String, void>((inBeurt) async {
      await inBeurt(() async => gedaan.add('c'));
      return 'c';
    });
    expect(await Future.wait([a, b, c]).timeout(const Duration(seconds: 2)), ['a', 'b liep al', 'c']);
    expect(gedaan, ['a', 'c']);
  });

  test('DE GRENS: strikt na elkaar, ook rond een beurt die nooit begint', () async {
    final rij = EenVoorEen();
    final eerste = Completer<void>();
    final log = <String>[];
    final a = rij.zet<void, void>((inBeurt) => inBeurt(() async {
          log.add('a begint');
          await eerste.future;
          log.add('a klaar');
        }));
    final b = rij.zet<void, void>((_) async {});
    final c = rij.zet<void, void>((inBeurt) => inBeurt(() async => log.add('c begint')));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(log, ['a begint'], reason: 'c wacht op a, ook al was b meteen klaar');
    eerste.complete();
    await Future.wait([a, b, c]);
    expect(log, ['a begint', 'a klaar', 'c begint']);
  });

  test('"Ontbrekende downloaden" zoekt via deze rij', () {
    final m = File('lib/main.dart').readAsStringSync();
    expect(m, contains('zoek: () => inBeurt(() => _candidatesFor(s, soulseek))))'));
  });

  test('een fout in een beurt geeft de plek ook vrij', () async {
    final rij = EenVoorEen();
    final a = rij.zet<void, void>((inBeurt) => inBeurt(() async => throw StateError('stuk')));
    final b = rij.zet<String, String>((inBeurt) => inBeurt(() async => 'b'));
    await expectLater(a, throwsStateError);
    expect(await b.timeout(const Duration(seconds: 2)), 'b');
  });
}
