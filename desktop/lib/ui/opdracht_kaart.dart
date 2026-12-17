/// Wat er met je opdracht gebeurt, in "Zeg wat je wil horen": per nummer of plaat één kaart met de stand, de vraag als
/// er iets te kiezen valt, en de andere versies.
///
/// Saber, 16-12-2026: meteen beginnen als het zeker is, met Stop; bij twijfel vragen; de andere versies eronder, met
/// één tik erbij; en alleen tekst, geen stem die antwoordt.
library;

import 'package:material_ui/material_ui.dart';

import '../bediening.dart' show Antwoord, Keuze;
import '../catalog.dart' show CatalogAlbumHit, CatalogTrackHit;
import '../nummer_versies.dart';
import '../opdracht.dart' show OpdrachtWat;
import '../opdracht_werk.dart';
import '../versie_zoeker.dart';
import 'kleuren.dart';
import 'maten.dart';

/// De stand van een download, zoals in Mijn downloads (`DownloadJob`).
typedef JobStand = ({String status, double voortgang, String? detail});

/// Zoveel andere versies meteen tonen als je moet kiezen; de rest achter "Meer versies".
const int kVersiesMeteen = 6;

/// Wat er met je opdracht gebeurde, in één zin, met knoppen als er iets te kiezen valt (bediening.dart).
class AntwoordKaart extends StatelessWidget {
  const AntwoordKaart(
      {super.key, required this.antwoord, required this.kies, required this.radio, this.bezig = false, this.focus});

  final Antwoord antwoord;
  final void Function(Keuze k) kies;

  /// Een radio rond deze artiest ([Antwoord.radioVan]).
  final void Function(String artiest) radio;
  final bool bezig;

  /// Van de eerste knop: op een tv staat de selectie daar als er iets te kiezen valt.
  final FocusNode? focus;

  @override
  Widget build(BuildContext context) {
    final a = antwoord;
    final vraagt = a.keuzes.isNotEmpty || a.radioVan != null;
    final knoppen = [
      for (final (i, k) in a.keuzes.indexed)
        FilledButton.tonal(
            focusNode: i == 0 ? focus : null,
            onPressed: bezig ? null : () => kies(k),
            child: Text(k.naam, textAlign: TextAlign.center)),
      if (a.radioVan case final wie?)
        FilledButton.tonal(
            focusNode: a.keuzes.isEmpty ? focus : null,
            onPressed: bezig ? null : () => radio(wie),
            child: Text('Radio rond $wie')),
    ];
    if (a.tekst.isEmpty && knoppen.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(kRuimte12),
      decoration: BoxDecoration(
        color: kVerzonken,
        borderRadius: BorderRadius.circular(kHoek12),
        border: Border.all(color: kLijnZacht),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (a.tekst.isNotEmpty)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(
                vraagt
                    ? Icons.help_outline_rounded
                    : (a.gelukt ? Icons.check_circle_rounded : Icons.error_outline_rounded),
                size: 20,
                color: a.gelukt && !vraagt ? kAccent2 : leesbaar(const Color(0xFFE0B341))),
            const SizedBox(width: kRuimte12),
            Expanded(child: Text(a.tekst, style: TextStyle(fontSize: 14, color: kTekst, height: 1.4))),
          ]),
        if (knoppen.isNotEmpty) ...[
          if (a.tekst.isNotEmpty) const SizedBox(height: kRuimte12),
          Wrap(spacing: kRuimte8, runSpacing: kRuimte8, children: knoppen),
        ],
      ]),
    );
  }
}

class OpdrachtKaart extends StatelessWidget {
  const OpdrachtKaart({
    super.key,
    required this.werk,
    required this.jobs,
    required this.jobVan,
    required this.proef,
    required this.speel,
    required this.openArtiest,
    required this.openAlbum,
  });

  final OpdrachtWerk werk;

  /// Verandert als een download verandert.
  final Listenable jobs;
  final JobStand? Function(String sleutel) jobVan;

  /// Het oortje: 30 seconden horen of dit hem is.
  final Widget Function(String sleutel, String artiest, String titel, int? seconden, String? album, String? fragment) proef;

  /// Speel wat je al hebt (of net binnenkwam). Null als het niet in je bibliotheek staat.
  final VoidCallback? Function(String artiest, String titel) speel;
  final void Function(String artiest) openArtiest;
  final void Function(CatalogAlbumHit plaat) openAlbum;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([werk, jobs]),
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final r in werk.regels)
              Padding(
                key: ObjectKey(r),
                padding: const EdgeInsets.only(bottom: kRuimte8),
                child: _Regel(this, r),
              ),
          ],
        ),
      );
}

class _Regel extends StatefulWidget {
  const _Regel(this.kaart, this.r);
  final OpdrachtKaart kaart;
  final OpdrachtRegel r;

  @override
  State<_Regel> createState() => _RegelState();
}

class _RegelState extends State<_Regel> {
  /// Staan de andere versies open?
  bool _open = false;

  /// Ook wat er na de eerste [kVersiesMeteen] komt?
  bool _meer = false;

  OpdrachtKaart get k => widget.kaart;
  OpdrachtRegel get r => widget.r;
  OpdrachtWerk get werk => k.werk;

  @override
  Widget build(BuildContext context) {
    final v = r.keuze;
    final plaat = r.album;
    final titel = plaat?.album.title ?? v?.titel ?? (r.item.titel.isEmpty ? r.item.artiest : r.item.titel);
    final onder = switch (r.item.wat) {
      OpdrachtWat.album when plaat != null => [
          plaat.artist,
          if (r.nummers.isNotEmpty) '${r.nummers.length} nummers',
          if (r.hadAl > 0 && r.hadAl < r.nummers.length) '${r.hadAl} had je al',
        ],
      _ when v != null => [v.artiest, if (v.merk.isEmpty) v.etiket, if (v.seconden > 0) _duur(v.seconden)],
      _ => [if (r.item.titel.isNotEmpty) r.item.artiest, r.item.versie],
    };
    final stand = _stand();
    final andere = r.keuze == null || r.stand == RegelStand.kiezen ? const <NummerVersie>[] : r.andere;
    final knoppen = [
      ...stand.knoppen,
      if (andere.isNotEmpty)
        TextButton.icon(
          onPressed: () => setState(() => _open = !_open),
          icon: Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18),
          label: Text(andere.length == 1 ? '1 andere versie' : '${andere.length} andere versies'),
        ),
    ];
    return Container(
      padding: const EdgeInsets.all(kRuimte12),
      decoration: BoxDecoration(
        color: kVerzonken,
        borderRadius: BorderRadius.circular(kHoek12),
        border: Border.all(color: kLijnZacht),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            SizedBox(width: 22, height: 22, child: Center(child: stand.icoon)),
            const SizedBox(width: kRuimte12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(titel,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: kTekst)),
                if (onder.any((s) => s.isNotEmpty))
                  Text(onder.where((s) => s.isNotEmpty).join(' · '),
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: kGedempt)),
              ]),
            ),
          ]),
          if (stand.tekst.isNotEmpty) ...[
            const SizedBox(height: kRuimte8),
            Text(stand.tekst, style: TextStyle(fontSize: 12.5, color: stand.kleur ?? kGedempt, height: 1.4)),
          ],
          if (stand.voortgang != null) ...[
            const SizedBox(height: kRuimte8),
            ClipRRect(
              borderRadius: BorderRadius.circular(kHoek4),
              child: LinearProgressIndicator(
                  value: stand.voortgang! > 0 ? stand.voortgang : null, minHeight: 4, color: kAccent, backgroundColor: kLijn),
            ),
          ],
          if (knoppen.isNotEmpty) ...[
            const SizedBox(height: kRuimte8),
            Wrap(spacing: kRuimte8, runSpacing: kRuimte4, children: knoppen),
          ],
          ..._keuzes(),
          if (_open)
            for (final v in andere) _versieRij(v),
        ],
      ),
    );
  }

  Widget _knop(String tekst, VoidCallback op, {bool hoofd = false}) => hoofd
      ? FilledButton.tonal(onPressed: op, child: Text(tekst))
      : TextButton(onPressed: op, child: Text(tekst));

  static Widget _draait() => SizedBox(
      width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: kAccent));
  static Widget _icoon(IconData i, Color c) => Icon(i, size: 20, color: c);

  ({Widget icoon, String tekst, Color? kleur, double? voortgang, List<Widget> knoppen}) _stand() {
    final amber = leesbaar(const Color(0xFFE0B341));
    ({Widget icoon, String tekst, Color? kleur, double? voortgang, List<Widget> knoppen}) s(Widget icoon, String tekst,
            {Color? kleur, double? voortgang, List<Widget> knoppen = const []}) =>
        (icoon: icoon, tekst: tekst, kleur: kleur, voortgang: voortgang, knoppen: knoppen);
    final vraag = _icoon(Icons.help_outline_rounded, amber);
    final weg = _icoon(Icons.error_outline_rounded, amber);
    final laatMaar = _knop('Laat maar', () => werk.laat(r));
    final v = r.keuze;
    switch (r.stand) {
      case RegelStand.zoekt:
        return s(_draait(), 'Opzoeken…');
      case RegelStand.kiezen:
        return s(
            vraag,
            switch (r.vondst?.soort) {
              VondstSoort.mixOnbekend => 'Een versie “${r.item.versie}” vind ik niet bij Deezer of iTunes. Deze zijn er wel — '
                  'tik aan welke je wil:',
              VondstSoort.vanWie => 'Van wie?',
              VondstSoort.bedoelJe => 'Bedoel je…?',
              _ => 'Welke versie bedoel je?',
            },
            kleur: kTekst);
      case RegelStand.albumKiezen:
        return s(vraag, 'Welke plaat bedoel je?', kleur: kTekst);
      case RegelStand.veel:
        final n = r.nummers.length - r.hadAl;
        final gb = (n * kMbPerNummer / 1024).toStringAsFixed(1).replaceAll('.', ',');
        return s(vraag, '$n nummers, ongeveer $gb GB op je pc. Toch halen?',
            kleur: kTekst, knoppen: [_knop('Halen', () => werk.haalPlaat(r), hoofd: true), laatMaar]);
      case RegelStand.alInHuis:
        final op = v == null ? null : k.speel(v.artiest, titelVanVersie(v));
        return s(_icoon(Icons.check_circle_rounded, kAccent2), 'Heb je al.', knoppen: [
          if (op != null) _knop('Speel', op, hoofd: true),
          if (r.album case final h?) _knop('Open de plaat', () => k.openAlbum(h), hoofd: true),
        ]);
      case RegelStand.komtEraan:
        return s(_draait(), 'Bron zoeken… het speelt zodra het begint binnen te komen.');
      case RegelStand.speelt:
        return s(_icoon(Icons.graphic_eq_rounded, kAccent2), 'Speelt.');
      case RegelStand.enkelMp3:
        return s(vraag, 'Alleen als mp3 gevonden, niet in cd-kwaliteit.',
            kleur: kTekst, knoppen: [_knop('Toch nemen', () => werk.neemMp3(r), hoofd: true), laatMaar]);
      case RegelStand.geenBron:
        return s(weg, r.reden ?? 'Nu bij niemand op Soulseek gevonden.',
            knoppen: [if (v != null) _knop('Opnieuw zoeken', () => werk.haalVersie(r, v))]);
      case RegelStand.gestopt:
        return s(_icoon(Icons.block_rounded, kUitgezet), 'Gestopt.', knoppen: [
          if (v != null) _knop('Toch halen', () => werk.haalVersie(r, v)),
          if (v == null && r.album != null && r.nummers.isNotEmpty) _knop('Toch halen', () => werk.haalPlaat(r)),
        ]);
      case RegelStand.niets:
        return s(weg, 'Niet gevonden bij Deezer of iTunes. Kijk of de naam klopt.');
      case RegelStand.geenNet:
        return s(weg, 'Deezer en iTunes antwoorden niet.', knoppen: [_knop('Opnieuw', () => werk.zoek(r))]);
      case RegelStand.allesVan:
        return s(vraag, 'Alles van ${r.item.artiest} haal je op de artiestpagina: daar kies je zelf welke platen.',
            kleur: kTekst,
            knoppen: [_knop('Open ${r.item.artiest}', () => k.openArtiest(r.item.artiest), hoofd: true)]);
      case RegelStand.loopt:
        return r.item.wat == OpdrachtWat.album && v == null ? _plaatLoopt(s) : _nummerLoopt(s);
    }
  }

  ({Widget icoon, String tekst, Color? kleur, double? voortgang, List<Widget> knoppen}) _nummerLoopt(
      ({Widget icoon, String tekst, Color? kleur, double? voortgang, List<Widget> knoppen}) Function(Widget, String,
              {Color? kleur, double? voortgang, List<Widget> knoppen})
          s) {
    final amber = leesbaar(const Color(0xFFE0B341));
    final v = r.keuze;
    final stop = _knop('Stop', () => werk.stop(r));
    final job = r.sleutels.isEmpty ? null : k.jobVan(r.sleutels.last);
    final speel = v == null ? null : k.speel(v.artiest, titelVanVersie(v));
    final mp3 = [if (r.mp3.isNotEmpty) _knop('Toch als mp3', () => werk.neemMp3(r), hoofd: true)];
    return switch (job?.status) {
      'done' => s(_icoon(Icons.check_circle_rounded, kAccent2), 'Klaar — in je bibliotheek.',
          knoppen: [if (speel != null) _knop('Speel', speel, hoofd: true)]),
      'upgrading' => s(_icoon(Icons.upgrade_rounded, kAccent2), 'Speelbaar. Een betere kopie is nog onderweg.',
          knoppen: [if (speel != null) _knop('Speel', speel, hoofd: true)]),
      'downloading' => s(_draait(), 'Downloaden… ${((job!.voortgang) * 100).round()}%',
          voortgang: job.voortgang, knoppen: [stop]),
      'waiting' => s(_draait(), job!.detail ?? 'Wachten op een uploader…', knoppen: [stop]),
      'queued' => s(_draait(), 'In de wachtrij…', knoppen: [stop]),
      'later' => s(_icoon(Icons.update_rounded, amber),
          'Nog niet gelukt — de app probeert het vanzelf opnieuw.${job?.detail == null ? '' : ' (${job!.detail})'}',
          knoppen: mp3),
      'failed' => s(_icoon(Icons.error_outline_rounded, amber), job!.detail ?? 'Niet gelukt.', knoppen: [
          ...mp3,
          if (v != null) _knop('Opnieuw', () => werk.haalVersie(r, v)),
        ]),
      // Geen taak (meer): hij staat er al, of hij komt langs een andere weg binnen.
      null when speel != null => s(_icoon(Icons.check_circle_rounded, kAccent2), 'Klaar — in je bibliotheek.',
          knoppen: [_knop('Speel', speel, hoofd: true)]),
      null when r.reden != null => s(_draait(), r.reden!),
      _ => s(_draait(), 'Bron zoeken op Soulseek…', knoppen: [stop]),
    };
  }

  ({Widget icoon, String tekst, Color? kleur, double? voortgang, List<Widget> knoppen}) _plaatLoopt(
      ({Widget icoon, String tekst, Color? kleur, double? voortgang, List<Widget> knoppen}) Function(Widget, String,
              {Color? kleur, double? voortgang, List<Widget> knoppen})
          s) {
    final standen = [for (final x in r.sleutels) k.jobVan(x)?.status];
    final klaar = standen.where((x) => x == 'done' || x == 'upgrading').length;
    final mis = standen.where((x) => x == 'failed' || x == 'later').length;
    final open = standen.length - klaar - mis;
    final tekst = [
      '$klaar van ${standen.length} binnen',
      if (mis > 0) '$mis nog niet gevonden',
    ].join(' · ');
    final naar = [if (r.album case final h?) _knop('Open de plaat', () => k.openAlbum(h), hoofd: open == 0)];
    return open == 0
        ? s(_icoon(mis == 0 ? Icons.check_circle_rounded : Icons.update_rounded, mis == 0 ? kAccent2 : kGedempt), tekst,
            knoppen: naar)
        : s(_draait(), tekst,
            voortgang: standen.isEmpty ? 0 : klaar / standen.length, knoppen: [_knop('Stop', () => werk.stop(r)), ...naar]);
  }

  /// De keuzes bij een open vraag.
  List<Widget> _keuzes() {
    if (r.stand == RegelStand.albumKiezen) {
      return [
        const SizedBox(height: kRuimte4),
        for (final h in r.albums)
          _rij(h.album.title, [h.artist, h.album.year ?? '', if (h.album.trackCount > 0) '${h.album.trackCount} nummers'],
              op: () => werk.kiesPlaat(r, h)),
      ];
    }
    final vondst = r.vondst;
    if (r.stand != RegelStand.kiezen || vondst == null) return const [];
    if (vondst.soort == VondstSoort.vanWie || vondst.soort == VondstSoort.bedoelJe) {
      return [
        const SizedBox(height: kRuimte4),
        for (final t in vondst.lijkt) _nummerRij(t),
      ];
    }
    final alle = vondst.mogelijk;
    return [
      const SizedBox(height: kRuimte4),
      for (final v in _meer ? alle : alle.take(kVersiesMeteen)) _versieRij(v),
      if (!_meer && alle.length > kVersiesMeteen)
        _knop('Nog ${alle.length - kVersiesMeteen} versies', () => setState(() => _meer = true)),
    ];
  }

  Widget _versieRij(NummerVersie v) => _rij(v.etiket, [if (v.seconden > 0) _duur(v.seconden), v.album ?? ''],
      op: () => werk.kies(r, v),
      icoon: Icons.download_rounded,
      proef: k.proef('proef:${versieSleutel(v)}', v.artiest, v.titel, v.seconden > 0 ? v.seconden : null, v.album, v.fragment));

  Widget _nummerRij(CatalogTrackHit t) => _rij(
      '${t.artist} — ${t.title}', [if ((t.seconden ?? 0) > 0) _duur(t.seconden!), t.album ?? ''],
      op: () => werk.kiesNummer(r, t),
      proef: k.proef('proef:wie:${t.artist}|${t.title}|${t.seconden}', t.artist, t.title, t.seconden, t.album, t.preview));

  Widget _rij(String titel, List<String> onder, {required VoidCallback op, Widget? proef, IconData? icoon}) {
    final tekst = onder.where((s) => s.isNotEmpty).join(' · ');
    return Row(children: [
      Expanded(
        // Een eigen Material: zo ligt de selectie van de afstandsbediening óp dit vlak en niet onder de kaart.
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(kHoek8),
            focusColor: kAccent.withValues(alpha: .28),
            onTap: op,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: kRuimte8, vertical: 9),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(titel,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: kTekst)),
                    if (tekst.isNotEmpty)
                      Text(tekst,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: kGedempt)),
                  ]),
                ),
                const SizedBox(width: kRuimte8),
                Icon(icoon ?? Icons.chevron_right_rounded, size: 19, color: icoon == null ? kGedempt : kAccent),
              ]),
            ),
          ),
        ),
      ),
      if (proef != null) proef,
    ]);
  }

  static String _duur(int s) => '${s ~/ 60}:${'${s % 60}'.padLeft(2, '0')}';
}
