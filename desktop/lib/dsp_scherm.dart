/// Speaker & Room DSP op het scherm (Saber, 07-12-2026): het volledige blad vanuit Instellingen, en de snelknop
/// (Bypass + profiel) bij de speakerkiezer en op Nu speelt — op elk scherm: gsm staand en liggend, iPad, pc 24".
///
/// Het rekenwerk staat in dsp.dart (curve, auto-headroom, keten), wat dit toestel onthoudt in dsp_winkel.dart. De EQ zelf
/// doet de ffmpeg van de pc: de mpv van de app mist de filters (gemeten 07-12-2026).
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'dsp.dart';
import 'dsp_winkel.dart';
import 'navigatie.dart' show volleRoute;
import 'player.dart';
import 'tv.dart' show isTv, schuifOpTv, tvOverscan;
import 'ui/kleuren.dart';

/// "−2,5 dB" / "+1,0 dB" / "±0 dB": met een echte min en een komma, zoals Gelijk volume.
String dspDb(double db) {
  if (db.abs() < 0.05) return '±0 dB';
  return '${db < 0 ? '−' : '+'}${db.abs().toStringAsFixed(1).replaceAll('.', ',')} dB';
}

/// "155 Hz" / "1,8 kHz" / "12 kHz".
String dspHz(double hz) => hz >= 1000
    ? '${(hz / 1000).toStringAsFixed(hz >= 10000 ? 0 : 1).replaceAll('.', ',')} kHz'
    : '${hz.round()} Hz';

String dspSoortNaam(FilterSoort s) => switch (s) {
      FilterSoort.lowShelf => 'Low Shelf',
      FilterSoort.peaking => 'Peaking',
      FilterSoort.highShelf => 'High Shelf',
    };

/// Een apparaat waarvoor je instelt: een uitgang van dit toestel, of een speaker die de pc aanstuurt.
class DspApparaat {
  const DspApparaat({required this.sleutel, required this.naam, this.soort = 'uitgang', this.id});

  final String sleutel;
  final String naam;

  /// `uitgang`, of de soort van de speaker zoals de pc hem meldt: `sonos`, `kef`, `cast`, `upnp`, `shield`.
  final String soort;

  /// Het id van de speaker; null voor een uitgang.
  final String? id;

  bool get isUitgang => soort == 'uitgang';
  bool get isSonos => soort == 'sonos';
  bool get isKef => soort == 'kef';
}

/// De standen die bij [a] horen. Bit-perfect op een uitgang alleen op pc en Mac (exclusief op de uitgang); een speaker
/// heeft geen vast volume van de app, alleen "met profiel" of "origineel".
List<VolumeStand> dspStandenVoor(DspApparaat a, {required bool bureaublad}) => a.isUitgang
    ? [VolumeStand.normaal, VolumeStand.vast, if (bureaublad) VolumeStand.bitPerfect]
    : const [VolumeStand.normaal, VolumeStand.bitPerfect];

String dspStandNaam(VolumeStand s, DspApparaat a) => switch (s) {
      VolumeStand.normaal => a.isUitgang ? 'Normaal' : 'Met profiel',
      VolumeStand.vast => 'Vast 100 %',
      VolumeStand.bitPerfect => a.isUitgang ? 'Bit-perfect' : 'Origineel',
    };

String dspStandUitleg(VolumeStand s, DspApparaat a) => switch (s) {
      VolumeStand.normaal => a.isUitgang
          ? 'De volumeknop van de app werkt. EQ en gelijk volume zitten in één keten en blijven samen onder 0 dBFS.'
          : 'De speaker krijgt een bewerkte FLAC: 24 bit, zelfde frequentie, gerekend met 64-bit drijvende komma.',
      VolumeStand.vast => 'De app staat vast op 100 % — je regelt het volume op je versterker of speaker. '
          'EQ en gelijk volume blijven werken.',
      VolumeStand.bitPerfect => a.isUitgang
          ? 'Onaangeroerd: geen EQ, geen gelijk volume, volume 100 %, en de uitgang exclusief voor de app '
              '(Windows: WASAPI exclusief). Andere geluiden van de computer zwijgen zolang er muziek speelt.'
          : 'De speaker krijgt het bestand zoals het op de schijf staat, zonder EQ.',
    };

/// De waarschuwing als de KEF zelf ook corrigeert terwijl er een profiel van de app op staat, of null.
String? kefWaarschuwing(({bool desk, double deskDb, bool wall, double wallDb})? k, {required bool profielAan}) {
  if (k == null || !profielAan || (!k.desk && !k.wall)) return null;
  final delen = [if (k.desk) 'desk mode (${dspDb(k.deskDb)})', if (k.wall) 'wall mode (${dspDb(k.wallDb)})'];
  return 'Je KEF corrigeert zelf ook al: ${delen.join(' en ')} staat aan in KEF Connect. Samen met dit profiel gaat de '
      'bas twee keer omlaag. Zet ze uit in KEF Connect, of kies hier Pure.';
}

/// De uitgangen van dit toestel als apparaten. Op een gsm alleen de systeemuitgang: per bluetoothtoestel kiezen kan
/// mpv daar niet.
List<DspApparaat> dspUitgangen(PlayerStore speler) {
  final lijst = <DspApparaat>[const DspApparaat(sleutel: 'uit:auto', naam: 'Systeemuitgang')];
  if (Platform.isAndroid || Platform.isIOS) return lijst;
  for (final d in speler.uitgangen) {
    if (d.name == 'auto' || d.name.isEmpty) continue;
    lijst.add(DspApparaat(sleutel: uitgangSleutel(d.name), naam: d.description.isEmpty ? d.name : d.description));
  }
  return lijst;
}

/// Het volledige blad. [begin]: het apparaat dat open staat (standaard de uitgang die nu speelt).
Future<void> toonDspScherm(BuildContext context, {required DspWinkel dsp, required PlayerStore speler, String? begin}) =>
    Navigator.of(context).push(volleRoute<void>((_) => DspScherm(dsp: dsp, speler: speler, begin: begin)));

class DspScherm extends StatefulWidget {
  const DspScherm({super.key, required this.dsp, required this.speler, this.begin});

  final DspWinkel dsp;
  final PlayerStore speler;
  final String? begin;

  @override
  State<DspScherm> createState() => _DspSchermState();
}

class _DspSchermState extends State<DspScherm> {
  late String _sleutel = widget.begin ?? widget.dsp.uitgangNu;
  List<DspApparaat> _speakers = const [];
  bool _speakersLaden = false;
  ({bool desk, double deskDb, bool wall, double wallDb})? _kef;
  SonosKlank? _sonos;
  String? _sonosVoor;
  String? _sonosFout;
  bool _sonosBezig = false;

  bool get _opPc => DspWinkel.speakers != null;
  bool get _bureaublad => Platform.isWindows || Platform.isMacOS;

  @override
  void initState() {
    super.initState();
    unawaited(_laadSpeakers());
  }

  Future<void> _laadSpeakers() async {
    final f = DspWinkel.speakers;
    if (f == null) return;
    setState(() => _speakersLaden = true);
    try {
      final lijst = await f();
      if (!mounted) return;
      setState(() => _speakers = [
            for (final s in lijst) DspApparaat(sleutel: speakerSleutel(s.id), naam: s.naam, soort: s.soort, id: s.id),
          ]);
      // De KEF lezen (alleen lezen) voor de waarschuwing over dubbel corrigeren.
      final kef = _speakers.where((s) => s.isKef).firstOrNull;
      final lees = DspWinkel.kefLees;
      if (kef != null && lees != null) {
        final k = await lees(kef.id!).catchError((Object _) => null);
        if (mounted) setState(() => _kef = k);
      }
      final gekozen = _apparaat(_alle());
      if (gekozen.isSonos) unawaited(_leesSonos(gekozen));
    } catch (e) {
      // Geen speakers is geen fout: dan staan alleen de uitgangen er.
      debugPrint('DSP: speakers niet gelezen: $e');
    } finally {
      if (mounted) setState(() => _speakersLaden = false);
    }
  }

  List<DspApparaat> _alle() => [...dspUitgangen(widget.speler), ..._speakers];

  DspApparaat _apparaat(List<DspApparaat> alle) =>
      alle.where((a) => a.sleutel == _sleutel).firstOrNull ??
      (_sleutel.startsWith('uit:') ? DspApparaat(sleutel: _sleutel, naam: 'Deze uitgang') : alle.first);

  Future<void> _leesSonos(DspApparaat a) async {
    final lees = DspWinkel.sonosLees;
    if (lees == null || a.id == null) return;
    setState(() {
      _sonosBezig = true;
      _sonosFout = null;
      _sonosVoor = a.sleutel;
    });
    final k = await lees(a.id!).catchError((Object _) => null);
    if (!mounted || _sonosVoor != a.sleutel) return;
    if (k != null) widget.dsp.onthoudSonosOrigineel(a.sleutel, k);
    setState(() {
      _sonos = k;
      _sonosBezig = false;
      _sonosFout = k == null ? 'Deze Sonos antwoordt niet.' : null;
    });
  }

  Future<void> _zetSonos(DspApparaat a, {int? bas, int? treble, bool? loudness}) async {
    final zet = DspWinkel.sonosZet;
    if (zet == null || a.id == null) return;
    setState(() => _sonosBezig = true);
    final k = await zet(a.id!, bas: bas, treble: treble, loudness: loudness).catchError((Object _) => null);
    if (!mounted) return;
    setState(() {
      // Wat de Sonos daarna zelf meldt; antwoordt hij niet, dan blijft de vorige stand staan.
      _sonos = k ?? _sonos;
      _sonosBezig = false;
      _sonosFout = k == null ? 'De Sonos nam het niet aan.' : null;
    });
  }

  void _kies(DspApparaat a) {
    setState(() {
      _sleutel = a.sleutel;
      _sonos = null;
      _sonosFout = null;
    });
    if (a.isSonos) unawaited(_leesSonos(a));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.dsp,
      builder: (context, _) {
        final dsp = widget.dsp;
        final alle = _alle();
        final a = _apparaat(alle);
        final stand = dsp.standVoor(a.sleutel);
        final p = dsp.profielVoor(a.sleutel);
        return Scaffold(
          appBar: AppBar(title: const Text('Speaker & Room DSP')),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
                    SwitchListTile(
                      key: const ValueKey('dsp-bypass'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Bypass', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text('Alles onbewerkt, op elk apparaat — om te vergelijken.',
                          style: TextStyle(color: kGedempt, fontSize: 12)),
                      value: dsp.bypass,
                      onChanged: dsp.zetBypass,
                    ),
                    if (dspUitgangen(widget.speler).length > 1) ...[
                      _kop('Geluidsuitgang van dit toestel'),
                      _UitgangKiezer(dsp: dsp, speler: widget.speler),
                    ],
                    _kop('Instellen voor'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final x in alle)
                          ChoiceChip(
                            key: ValueKey('dsp-apparaat-${x.sleutel}'),
                            label: Text(x.sleutel == dsp.uitgangNu ? '${x.naam} · speelt nu' : x.naam,
                                overflow: TextOverflow.ellipsis),
                            selected: x.sleutel == a.sleutel,
                            onSelected: (_) => _kies(x),
                          ),
                        if (_speakersLaden)
                          const Padding(
                            padding: EdgeInsets.all(8),
                            child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                          ),
                      ],
                    ),
                    if (!_opPc)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text('Profielen voor speakers stel je in op de pc: die stuurt ze aan.',
                            style: TextStyle(color: kGedempt, fontSize: 11.5)),
                      ),
                    if (a.isSonos)
                      _SonosKaart(
                        klank: _sonos,
                        origineel: dsp.sonosOrigineel(a.sleutel),
                        bezig: _sonosBezig,
                        fout: _sonosFout,
                        opZet: ({int? bas, int? treble, bool? loudness}) =>
                            _zetSonos(a, bas: bas, treble: treble, loudness: loudness),
                      )
                    else ...[
                      _kop('Volume'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final s in dspStandenVoor(a, bureaublad: _bureaublad))
                            ChoiceChip(
                              key: ValueKey('dsp-stand-${s.name}'),
                              label: Text(dspStandNaam(s, a)),
                              selected: stand == s,
                              onSelected: (_) => dsp.zetStand(a.sleutel, s),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(dspStandUitleg(stand, a), style: TextStyle(color: kGedempt, fontSize: 11.5, height: 1.35)),
                      if (stand != VolumeStand.bitPerfect) ...[
                        _kop('Profiel'),
                        _ProfielKiezer(dsp: dsp, sleutel: a.sleutel, profiel: p),
                        if (kefWaarschuwing(_kef, profielAan: !isPuur(p) && (a.isKef || p.id == 'kef_bureau'))
                            case final w?)
                          _Melding(tekst: w),
                        const SizedBox(height: 12),
                        DspCurve(profiel: p),
                        const SizedBox(height: 8),
                        _ProfielBewerker(profiel: p, opWijzig: dsp.bewaarProfiel),
                      ],
                    ],
                    _kop('Hoe het werkt'),
                    Text(
                      'De pc rekent de EQ in ffmpeg met 64-bit drijvende komma en stuurt een FLAC van 24 bit (16 bit '
                      'met dither als het nummer 16 bit is), op dezelfde frequentie. Komt de curve ergens boven nul, '
                      'dan zakt de preamp vanzelf tot 1 dB onder de top: er clipt niets. Een nummer met profiel start '
                      '1 à 3 s later; een wissel van profiel begint het nummer opnieuw op dezelfde plek. Niet voor '
                      'nummers die offline op je gsm staan, en niet als de pc uit staat. Een Sonos krijgt het origineel '
                      'en gebruikt zijn eigen bas en treble.',
                      style: TextStyle(color: kGedempt, fontSize: 11.5, height: 1.4),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

Widget _kop(String t) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Text(t, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
    );

class _Melding extends StatelessWidget {
  const _Melding({required this.tekst});
  final String tekst;

  @override
  Widget build(BuildContext context) {
    final kleur = leesbaar(const Color(0xFFE0A030));
    return Container(
      key: const ValueKey('dsp-kef-waarschuwing'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: kleur.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kleur.withValues(alpha: .4)),
      ),
      child: Text(tekst, style: TextStyle(color: kleur, fontSize: 12, height: 1.4)),
    );
  }
}

class _UitgangKiezer extends StatelessWidget {
  const _UitgangKiezer({required this.dsp, required this.speler});
  final DspWinkel dsp;
  final PlayerStore speler;

  @override
  Widget build(BuildContext context) {
    final uitgangen = dspUitgangen(speler);
    final huidig = uitgangen.any((u) => u.sleutel == dsp.uitgangNu) ? dsp.uitgangNu : 'uit:auto';
    return DropdownButton<String>(
      key: const ValueKey('dsp-uitgang'),
      isExpanded: true,
      value: huidig,
      items: [
        for (final u in uitgangen)
          DropdownMenuItem(value: u.sleutel, child: Text(u.naam, overflow: TextOverflow.ellipsis)),
      ],
      onChanged: (s) {
        if (s != null) dsp.zetUitgang(s.substring('uit:'.length));
      },
    );
  }
}

class _ProfielKiezer extends StatelessWidget {
  const _ProfielKiezer({required this.dsp, required this.sleutel, required this.profiel});
  final DspWinkel dsp;
  final String sleutel;
  final DspProfiel profiel;

  Future<String?> _naam(BuildContext context, {required String titel, String begin = ''}) {
    final c = TextEditingController(text: begin);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titel),
        content: TextField(controller: c, autofocus: true, onSubmitted: (v) => Navigator.pop(ctx, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuleren')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Bewaren')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final standaard = standaardVoor(profiel.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButton<String>(
          key: const ValueKey('dsp-profiel'),
          isExpanded: true,
          value: profiel.id,
          items: [
            for (final p in dsp.profielen)
              DropdownMenuItem(value: p.id, child: Text(p.naam, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (id) {
            if (id != null) dsp.koppel(sleutel, id);
          },
        ),
        Wrap(
          spacing: 4,
          children: [
            TextButton.icon(
              key: const ValueKey('dsp-nieuw'),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Nieuw'),
              onPressed: () async {
                final n = await _naam(context, titel: 'Nieuw profiel', begin: '${profiel.naam} (kopie)');
                if (n == null) return;
                dsp.koppel(sleutel, dsp.nieuwProfiel(n, van: profiel));
              },
            ),
            TextButton.icon(
              icon: const Icon(Icons.edit_rounded, size: 18),
              label: const Text('Hernoem'),
              onPressed: () async {
                final n = await _naam(context, titel: 'Hernoemen', begin: profiel.naam);
                if (n != null) dsp.hernoem(profiel.id, n);
              },
            ),
            if (!profiel.standaard)
              TextButton.icon(
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Wis'),
                onPressed: () async {
                  final ja = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text('"${profiel.naam}" wissen?'),
                      content: const Text('Apparaten die dit profiel gebruikten, spelen daarna Pure.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuleren')),
                        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Wissen')),
                      ],
                    ),
                  );
                  if (ja == true) dsp.wis(profiel.id);
                },
              ),
            if (standaard != null && standaard != profiel)
              TextButton.icon(
                key: const ValueKey('dsp-standaard'),
                icon: const Icon(Icons.restart_alt_rounded, size: 18),
                label: const Text('Terug naar standaard'),
                onPressed: () => dsp.terugNaarStandaard(profiel.id),
              ),
          ],
        ),
      ],
    );
  }
}

/// Preamp, de vijf banden en de hoogdoorlaat van één profiel. Elke wijziging is meteen een nieuw profiel
/// ([DspWinkel.bewaarProfiel]); de speler past het pas toe als het schuiven even stilstaat (main.dart).
class _ProfielBewerker extends StatelessWidget {
  const _ProfielBewerker({required this.profiel, required this.opWijzig});
  final DspProfiel profiel;
  final void Function(DspProfiel) opWijzig;

  @override
  Widget build(BuildContext context) {
    final p = profiel;
    final werkelijk = werkelijkePreamp(p);
    final top = curveTop(p);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Schuif(
          sleutel: 'dsp-preamp',
          label: 'Preamp',
          waarde: dspDb(p.preamp),
          value: p.preamp.clamp(kPreampMin, kPreampMax).toDouble(),
          min: kPreampMin,
          max: kPreampMax,
          divisions: 150,
          onChanged: (v) => opWijzig(p.kopie(preamp: (v * 10).roundToDouble() / 10)),
        ),
        Text(
          preampAutomatisch(p)
              ? 'Werkelijk ${dspDb(werkelijk)}: de top van de curve is ${dspDb(top)}, plus 1 dB marge — de laagste wint.'
              : 'Werkelijk ${dspDb(werkelijk)}${top > 0 ? ' (top van de curve ${dspDb(top)})' : ''}.',
          key: const ValueKey('dsp-werkelijk'),
          style: TextStyle(color: kGedempt, fontSize: 11.5, height: 1.35),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < p.banden.length; i++)
          _BandKaart(index: i, band: p.banden[i], opWijzig: (b) => opWijzig(p.metBand(i, b))),
        SwitchListTile(
          key: const ValueKey('dsp-hoogdoorlaat'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Hoogdoorlaat (24 dB/oct Linkwitz-Riley)', style: TextStyle(fontSize: 13)),
          subtitle: Text('Haalt het diepste laag weg, zodat een kleine speaker niet overstuurt.',
              style: TextStyle(color: kGedempt, fontSize: 11.5)),
          value: p.hoogdoorlaatAan,
          onChanged: (v) => opWijzig(p.kopie(hoogdoorlaatAan: v)),
        ),
        if (p.hoogdoorlaatAan)
          _Schuif(
            label: 'Vanaf',
            waarde: dspHz(p.hoogdoorlaatHz),
            value: p.hoogdoorlaatHz.clamp(kHoogdoorlaatMin, kHoogdoorlaatMax).toDouble(),
            min: kHoogdoorlaatMin,
            max: kHoogdoorlaatMax,
            divisions: 80,
            onChanged: (v) => opWijzig(p.kopie(hoogdoorlaatHz: v.roundToDouble())),
          ),
      ],
    );
  }
}

/// Een schuif met zijn naam en waarde erboven: zo past hij ook op een gsm staand.
class _Schuif extends StatelessWidget {
  const _Schuif({
    this.sleutel,
    required this.label,
    required this.waarde,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
  });

  final String? sleutel;
  final String label;
  final String waarde;
  final double value, min, max;
  final int? divisions;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    final schuif = Slider(
      key: sleutel == null ? null : ValueKey<String>(sleutel!),
      value: value,
      min: min,
      max: max,
      divisions: divisions,
      onChanged: onChanged,
    );
    return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 12.5), overflow: TextOverflow.ellipsis)),
            Text(waarde, style: const TextStyle(fontSize: 12.5, fontFeatures: [FontFeature.tabularFigures()])),
          ]),
          // Zonder [schuifOpTv] kwam je er met omlaag niet meer uit: elke druk zette de preamp 0,2 dB lager. Een schuif
          // die uit staat (een band die niet meedoet) zonder: anders is hij op een tv toch een stop.
          onChanged == null ? schuif : schuifOpTv(context, schuif),
        ],
      );
  }
}

/// Log-schaal voor Hz en Q: 0..1 op de schuif.
double _naarLog(double v, double min, double max) => math.log(v / min) / math.log(max / min);
double _vanLog(double t, double min, double max) => min * math.pow(max / min, t).toDouble();

class _BandKaart extends StatelessWidget {
  const _BandKaart({required this.index, required this.band, required this.opWijzig});
  final int index;
  final EqBand band;
  final void Function(EqBand) opWijzig;

  @override
  Widget build(BuildContext context) {
    final b = band;
    final schuiven = [
      _Schuif(
        sleutel: 'dsp-band$index-hz',
        label: 'Frequentie',
        waarde: dspHz(b.hz),
        value: _naarLog(b.hz.clamp(kHzMin, kHzMax).toDouble(), kHzMin, kHzMax),
        min: 0,
        max: 1,
        onChanged: b.aan ? (t) => opWijzig(b.kopie(hz: _vanLog(t, kHzMin, kHzMax).roundToDouble())) : null,
      ),
      _Schuif(
        sleutel: 'dsp-band$index-db',
        label: 'Versterking',
        waarde: dspDb(b.db),
        value: b.db.clamp(kGainMin, kGainMax).toDouble(),
        min: kGainMin,
        max: kGainMax,
        divisions: 240,
        onChanged: b.aan ? (v) => opWijzig(b.kopie(db: (v * 10).roundToDouble() / 10)) : null,
      ),
      _Schuif(
        sleutel: 'dsp-band$index-q',
        label: 'Q',
        waarde: b.q.toStringAsFixed(2).replaceAll('.', ','),
        value: _naarLog(b.q.clamp(kQMin, kQMax).toDouble(), kQMin, kQMax),
        min: 0,
        max: 1,
        onChanged: b.aan ? (t) => opWijzig(b.kopie(q: (_vanLog(t, kQMin, kQMax) * 100).roundToDouble() / 100)) : null,
      ),
    ];
    return Container(
      key: ValueKey('dsp-band$index'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
      decoration: BoxDecoration(
        color: kPaneel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kLijn),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Switch(value: b.aan, onChanged: (v) => opWijzig(b.kopie(aan: v))),
            const SizedBox(width: 6),
            Expanded(
              child: Text('Band ${index + 1}',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
            ),
            DropdownButton<FilterSoort>(
              value: b.soort,
              underline: const SizedBox.shrink(),
              items: [
                for (final s in FilterSoort.values) DropdownMenuItem(value: s, child: Text(dspSoortNaam(s))),
              ],
              onChanged: (s) {
                if (s != null) opWijzig(b.kopie(soort: s));
              },
            ),
          ]),
          LayoutBuilder(
            builder: (context, c) => c.maxWidth >= 600
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (i, s) in schuiven.indexed) ...[
                        // Anders stond er "1,0 kHzVersterking".
                        if (i > 0) const SizedBox(width: 20),
                        Expanded(child: s),
                      ],
                    ],
                  )
                : Column(children: schuiven),
          ),
        ],
      ),
    );
  }
}

/// De curve zoals hij klinkt (met de werkelijke preamp), van 20 Hz tot 20 kHz, ±15 dB. Dun eronder: de vorm zonder
/// preamp — wat je met de banden hebt ingesteld.
class DspCurve extends StatelessWidget {
  const DspCurve({super.key, required this.profiel, this.hoogte = 150});
  final DspProfiel profiel;
  final double hoogte;

  @override
  Widget build(BuildContext context) => SizedBox(
        key: const ValueKey('dsp-curve'),
        height: hoogte,
        width: double.infinity,
        child: CustomPaint(
          painter: _CurveSchilder(profiel, lijn: kLijn, tekst: kGedempt, accent: kAccent),
        ),
      );
}

class _CurveSchilder extends CustomPainter {
  _CurveSchilder(this.p, {required this.lijn, required this.tekst, required this.accent});
  final DspProfiel p;
  final Color lijn, tekst, accent;

  static const _bereik = 15.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    double x(double f) => size.width * _naarLog(f, kHzMin, kHzMax);
    double y(double db) => size.height / 2 - db.clamp(-_bereik, _bereik) / _bereik * (size.height / 2 - 4);
    final raster = Paint()
      ..color = lijn
      ..strokeWidth = 1;
    for (final db in const [-12.0, -6.0, 0.0, 6.0, 12.0]) {
      canvas.drawLine(Offset(0, y(db)), Offset(size.width, y(db)), raster..strokeWidth = db == 0 ? 1.4 : 0.6);
    }
    void label(String t, Offset o) {
      final tp = TextPainter(
        text: TextSpan(text: t, style: TextStyle(color: tekst, fontSize: 9.5)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, o);
    }

    for (final f in const [50.0, 100.0, 200.0, 500.0, 1000.0, 2000.0, 5000.0, 10000.0]) {
      canvas.drawLine(Offset(x(f), 0), Offset(x(f), size.height), raster..strokeWidth = 0.6);
      label(f >= 1000 ? '${(f / 1000).round()}k' : '${f.round()}', Offset(x(f) + 2, size.height - 12));
    }
    label('+12', Offset(2, y(12) - 1));
    label('−12', Offset(2, y(-12) - 12));
    final g = werkelijkePreamp(p);
    Path pad(double extra) {
      final pad = Path();
      for (var i = 0; i <= 200; i++) {
        final f = kHzMin * math.pow(kHzMax / kHzMin, i / 200).toDouble();
        final o = Offset(x(f), y(curveDb(p, f) + extra));
        i == 0 ? pad.moveTo(o.dx, o.dy) : pad.lineTo(o.dx, o.dy);
      }
      return pad;
    }

    canvas.drawPath(
        pad(0),
        Paint()
          ..color = tekst.withValues(alpha: .55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1);
    canvas.drawPath(
        pad(g),
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2);
  }

  @override
  bool shouldRepaint(_CurveSchilder old) =>
      old.p != p || old.lijn != lijn || old.tekst != tekst || old.accent != accent;
}

/// De Sonos: zijn eigen bas, treble en loudness (Saber, 07-12-2026). Geen bewerkte stroom: hij krijgt het origineel.
class _SonosKaart extends StatelessWidget {
  const _SonosKaart({
    required this.klank,
    required this.origineel,
    required this.bezig,
    required this.fout,
    required this.opZet,
  });

  final SonosKlank? klank;
  final SonosKlank? origineel;
  final bool bezig;
  final String? fout;
  final Future<void> Function({int? bas, int? treble, bool? loudness}) opZet;

  @override
  Widget build(BuildContext context) {
    final k = klank;
    final o = origineel;
    return Column(
      key: const ValueKey('dsp-sonos'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _kop('Klank van de Sonos'),
        Text('Een Sonos krijgt het origineel; zijn eigen bas en treble doen het werk (−10 tot +10).',
            style: TextStyle(color: kGedempt, fontSize: 11.5, height: 1.35)),
        if (fout != null) _Melding(tekst: fout!),
        if (k == null && bezig)
          const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator())
        else if (k != null) ...[
          _Schuif(
            sleutel: 'dsp-sonos-bas',
            label: 'Bas',
            waarde: '${k.bas > 0 ? '+' : (k.bas < 0 ? '−' : '')}${k.bas.abs()}',
            value: k.bas.toDouble(),
            min: -10,
            max: 10,
            divisions: 20,
            onChanged: bezig ? null : (v) => unawaited(opZet(bas: v.round())),
          ),
          _Schuif(
            sleutel: 'dsp-sonos-treble',
            label: 'Treble',
            waarde: '${k.treble > 0 ? '+' : (k.treble < 0 ? '−' : '')}${k.treble.abs()}',
            value: k.treble.toDouble(),
            min: -10,
            max: 10,
            divisions: 20,
            onChanged: bezig ? null : (v) => unawaited(opZet(treble: v.round())),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Loudness', style: TextStyle(fontSize: 13)),
            value: k.loudness,
            onChanged: bezig ? null : (v) => unawaited(opZet(loudness: v)),
          ),
          if (o != null && o != k)
            TextButton.icon(
              key: const ValueKey('dsp-sonos-terug'),
              icon: const Icon(Icons.restart_alt_rounded, size: 18),
              label: Text('Terug naar hoe het was (bas ${o.bas}, treble ${o.treble}, '
                  'loudness ${o.loudness ? 'aan' : 'uit'})'),
              onPressed: bezig ? null : () => unawaited(opZet(bas: o.bas, treble: o.treble, loudness: o.loudness)),
            ),
        ],
      ],
    );
  }
}

/// De snelknop bij de speakerkiezer en op Nu speelt: Bypass en het profiel van wat nu speelt, in één tik. Gekleurd
/// zolang er iets bewerkt wordt. [speakerId]/[speakerSoort]: de speaker waarnaar de pc nu speelt (alleen op de pc;
/// een toestel stelt alleen zijn eigen uitgang in).
class DspSnelknop extends StatelessWidget {
  const DspSnelknop({super.key, this.speler, this.speakerId, this.speakerSoort, this.grootte = 20});

  /// Null: de speler van de app ([PlayerStore.laatst]); de speakerkiezer kent hem niet.
  final PlayerStore? speler;
  final String? speakerId;
  final String? speakerSoort;
  final double grootte;

  @override
  Widget build(BuildContext context) {
    final dsp = DspWinkel.huidige;
    final speler = this.speler ?? PlayerStore.laatst;
    if (dsp == null || speler == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: dsp,
      builder: (context, _) {
        final sleutel = speakerId != null && DspWinkel.speakers != null ? speakerSleutel(speakerId!) : dsp.uitgangNu;
        final sonos = speakerSoort == 'sonos';
        final actief = !dsp.bypass && (dsp.codeVoor(sleutel) != null);
        final p = dsp.profielVoor(sleutel);
        return IconButton(
          key: const ValueKey('dsp-snelknop'),
          tooltip: dsp.bypass ? 'Speaker & Room DSP: Bypass' : 'Speaker & Room DSP: ${sonos ? 'Sonos' : p.naam}',
          iconSize: grootte,
          // Grijs zoals zijn buren, en niet wit: op Nu speelt stak hij af tussen de andere iconen.
          color: actief ? kAccent : kGedempt,
          icon: Icon(dsp.bypass ? Icons.graphic_eq_outlined : Icons.graphic_eq_rounded),
          onPressed: () => toonDspSnelblad(context, dsp: dsp, speler: speler, sleutel: sleutel, sonos: sonos),
        );
      },
    );
  }
}

Future<void> toonDspSnelblad(BuildContext context,
    {required DspWinkel dsp, required PlayerStore speler, required String sleutel, bool sonos = false}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => ListenableBuilder(
      listenable: dsp,
      builder: (ctx, _) {
        final p = dsp.profielVoor(sleutel);
        final stand = dsp.standVoor(sleutel);
        final alles = TextButton.icon(
          key: const ValueKey('dsp-alles'),
          icon: const Icon(Icons.tune_rounded, size: 18),
          label: const Text('Alles instellen…'),
          onPressed: () {
            Navigator.pop(ctx);
            unawaited(toonDspScherm(context, dsp: dsp, speler: speler, begin: sleutel));
          },
        );
        return SafeArea(
          // Op een tv vulde het blad het hele scherm, met zijn titel en zijn laatste knop in de rand die een toestel mag
          // wegsnijden (17-12-2026): die knop staat daar naast de titel, en de rest is wat lager.
          minimum: EdgeInsets.only(bottom: tvOverscan.bottom),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(children: [
                  const Expanded(
                      child: Text('Speaker & Room DSP', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                  if (isTv) alles,
                ]),
                SwitchListTile(
                  key: const ValueKey('dsp-snel-bypass'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Bypass'),
                  subtitle: Text('Alles onbewerkt, om te vergelijken.', style: TextStyle(color: kGedempt, fontSize: 12)),
                  value: dsp.bypass,
                  onChanged: dsp.zetBypass,
                ),
                if (sonos)
                  Text('Deze Sonos gebruikt zijn eigen bas en treble.',
                      style: TextStyle(color: kGedempt, fontSize: 12.5))
                else if (stand == VolumeStand.bitPerfect)
                  Text('Staat op bit-perfect: hier wordt niets bewerkt.',
                      style: TextStyle(color: kGedempt, fontSize: 12.5))
                else ...[
                  const Text('Profiel', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final x in dsp.profielen)
                        ChoiceChip(
                          key: ValueKey('dsp-snel-${x.id}'),
                          label: Text(x.naam, overflow: TextOverflow.ellipsis),
                          selected: x.id == p.id,
                          materialTapTargetSize: isTv ? MaterialTapTargetSize.shrinkWrap : null,
                          onSelected: (_) => dsp.koppel(sleutel, x.id),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DspCurve(profiel: p, hoogte: isTv ? 70 : 110),
                ],
                if (!isTv) ...[
                  const SizedBox(height: 8),
                  Align(alignment: Alignment.centerRight, child: alles),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// De regel in Instellingen: wat er nu speelt, en een knop naar het volledige blad.
class DspInstellingRegel extends StatelessWidget {
  const DspInstellingRegel({super.key, required this.speler});
  final PlayerStore speler;

  @override
  Widget build(BuildContext context) {
    final dsp = DspWinkel.huidige;
    if (dsp == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: dsp,
      builder: (context, _) {
        final sleutel = dsp.uitgangNu;
        final stand = dsp.standVoor(sleutel);
        final zin = dsp.bypass
            ? 'Bypass: alles onbewerkt.'
            : stand == VolumeStand.bitPerfect
                ? 'Deze uitgang: bit-perfect.'
                : 'Deze uitgang: ${dsp.profielVoor(sleutel).naam}'
                    '${stand == VolumeStand.vast ? ' · vast 100 %' : ''}.';
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Speaker & Room DSP', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text('$zin EQ per uitgang en per speaker, zonder clipping.',
                  style: TextStyle(color: kGedempt, fontSize: 11.5, height: 1.35)),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('dsp-instellen'),
                  icon: const Icon(Icons.graphic_eq_rounded, size: 18),
                  label: const Text('Instellen'),
                  onPressed: () => unawaited(toonDspScherm(context, dsp: dsp, speler: speler)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
