/// "Uitgave kiezen…" staat in het menu van elk nummer en elke albumtegel, niet alleen op de
/// albumpagina.
///
/// **Waarom dit bestaat.** Saber op 06-10-2026, met een schermafdruk van het driepuntjesmenu op "Nu
/// speelt": *"vanuit de 3 dots menu wil ik de uitgave kunnen kiezen, nu moet ik eerst naar de album
/// gaan en dan daar uitgave kiezen. wil dit sneller kunnen doen. dus ook bij de andere menu
/// bottomsheets"*. Het menu had alleen "Juiste uitgave zoeken…", en dat verplaatst één NUMMER naar
/// een andere plaat — iets anders dan de persing van het hele album kiezen.
///
/// Brontekst, want `_nummerMenu` en `_albumMenu` zijn privé en hangen aan een handvol diensten.
/// Wat hier vastligt: de regel staat er, opent dezelfde galerij als de knop op de albumpagina, met
/// dezelfde voorwaarden — en de albumpagina eronder merkt een keuze die buiten haar om gemaakt is.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _bron() => File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');

/// Het lijf van een functie op het hoogste niveau, van zijn kop tot de volgende `\n}\n`.
String _lijf(String bron, String kop) {
  final begin = bron.indexOf(kop);
  expect(begin, isNonNegative, reason: '$kop niet gevonden');
  return bron.substring(begin, bron.indexOf('\n}\n', begin));
}

void main() {
  test('DE KERN: het menu van een nummer opent de galerij meteen', () {
    final menu = _lijf(_bron(), 'ItemMenu _nummerMenu(');
    final regel = menu.indexOf("'Uitgave kiezen…'");
    expect(regel, isNonNegative, reason: 'eerst naar het album en dan pas kiezen, dat was de klacht');
    expect(menu.substring(regel, regel + 160), contains('ReleaseGallery(album)'),
        reason: 'dezelfde galerij als de knop op de albumpagina, met hoes, achterkant en cd');
    // Vlak onder "Ga naar album", in hetzelfde blok: daar zoek je hem, en op een telefoon staat het
    // laatste blok onder de vouw.
    expect(regel, greaterThan(menu.indexOf("'Ga naar album'")));
    expect(regel, lessThan(menu.indexOf("'Ga naar artiest'")));
  });

  test('DE KERN: het menu van een albumtegel ook', () {
    final menu = _lijf(_bron(), 'ItemMenu _albumMenu(');
    final regel = menu.indexOf("'Uitgave kiezen…'");
    expect(regel, isNonNegative, reason: '"dus ook bij de andere menu bottomsheets"');
    expect(menu.substring(regel, regel + 160), contains('ReleaseGallery(a)'));
  });

  test('DE GRENS: dezelfde voorwaarden als op de albumpagina — geen single, geen tv', () {
    final bron = _bron();
    final nummer = _lijf(bron, 'ItemMenu _nummerMenu(');
    final album = _lijf(bron, 'ItemMenu _albumMenu(');
    expect(nummer, contains("if (album != null && !album.isSingle)\n          if (!isTv) MenuRegel(Icons.photo_library_outlined, 'Uitgave kiezen…',"),
        reason: 'een single heeft geen persing om uit te kiezen; de knop op de albumpagina ontbreekt daar ook');
    expect(album, contains("if (!a.isSingle && !isTv)\n          MenuRegel(Icons.photo_library_outlined, 'Uitgave kiezen…',"));
  });

  test('een nummer zonder album (van de radio of ▶) kiest eerst zijn plaat, per nummer', () {
    // Saber, 22-10-2026: "waarom kan ik bij sommige liedje de uitgave niet kiezen" — Tomcraft — Loneliness van de radio
    // had geen ALBUM-tag en heette daardoor een single, en voor een single stond "Uitgave kiezen…" nergens.
    final bron = _bron();
    final album = _lijf(bron, 'ItemMenu _albumMenu(');
    expect(album, contains('else if (a.isSingle && !isTv && a.tracks.isNotEmpty)'));
    expect(album, contains('MetadataEditor(a, nummer: a.tracks.first)'));
    final kop = _lijf(bron, '  ItemMenu _albumKopMenu() {');
    expect(kop, contains('else if (!isTv && album.tracks.isNotEmpty)'));
    expect(kop, contains('MetadataEditor(album, nummer: album.tracks.first)'),
        reason: 'per nummer: dan mag de correctie de album-tag zetten (veldenBijCorrectie)');
  });

  test('DE VAL: de albumpagina eronder ziet een persing die via het menu gekozen is', () {
    final bron = _bron();
    final begin = bron.indexOf('class _AlbumDetailPageState');
    final staat = bron.substring(begin, bron.indexOf('\n}\n', begin));
    final bouw = staat.substring(staat.indexOf('  Widget build(BuildContext context) {'));
    final kijk = bouw.indexOf('final vraag = _vraagMet(lib);');
    expect(kijk, isNonNegative,
        reason: 'zonder dit bleef de tracklijst die van de vorige persing; alleen de hoes werd nieuw');
    expect(bouw.substring(kijk, kijk + 400), contains('if (mounted) _loadOfficial();'));
    expect(bouw.substring(kijk, kijk + 400),
        contains('vraag != _officialFor && vraag != _herlaadVoor'),
        reason: 'één keer per nieuwe vraag, anders laadt elke herbouw opnieuw');
    expect(bouw.substring(0, kijk), isNot(contains('_officialVraag')),
        reason: '`context.read` in build gooit een fout in een debugbouw; vandaar _vraagMet(lib)');
  });

  // Controle 06-12-2026: na het wachten keek _loadOfficial alleen of de pagina er nog was. Een traag antwoord voor de
  // vorige persing werd dan bewaard én overgenomen — en _adoptFacts stempelde het als antwoord op de nieuwe vraag, dus
  // "Tags gelijktrekken" schreef de persing die je net vervangen had.
  test('een antwoord op een oude vraag wordt niet bewaard en niet overgenomen', () {
    final b = _bron();
    final begin = b.indexOf('Future<void> _loadOfficial(');
    expect(begin, isNonNegative);
    final lijf = b.substring(begin, b.indexOf('\n  }\n', begin));
    final wacht = lijf.indexOf('await resolveAlbumFacts(');
    final toets = lijf.indexOf('if (!mounted || _officialVraag != want) return;', wacht);
    expect(toets, greaterThan(wacht), reason: 'na het wachten opnieuw kijken of dit nog de vraag is');
    expect(toets, lessThan(lijf.indexOf('lib.facts.put(fresh')), reason: 'vóór het bewaren');
    expect(toets, lessThan(lijf.indexOf('_adoptFacts(fresh)')), reason: 'en vóór het overnemen');
    expect(lijf, contains('if (mounted && _officialVraag == want) setState(() => _officialBusy = false);'),
        reason: 'een oud "niets" zet de draaier van de nieuwe vraag niet uit');
  });
}
