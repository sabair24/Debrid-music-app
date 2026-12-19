/// "Wazige foto's": alle zelf gekozen artiestfoto's die te klein zijn, de kleinste eerst, om één voor één te vervangen.
///
/// Gemeten op 19-12-2026: van de 102 gekozen foto's waren er 50 te klein (de kleinste, 2 Be 3, is 283 × 186). Saber: "lijst om
/// te vervangen".
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../artiestfoto.dart';
import '../fotomaat.dart';
import '../library.dart';
import '../tv.dart';
import 'artiest_portret.dart';
import 'foto_kiezen.dart';
import 'kleuren.dart';
import 'kopbewerker.dart' show oordeelKleur;

/// Een artiest met een foto die beter kan. [maat] is null als de pc het origineel niet (meer) heeft.
typedef WazigeFoto = ({String naam, String adres, (int, int)? maat});

/// Wat er op de lijst hoort, de kleinste eerst; wat de pc niet heeft achteraan. Van elke artiest één regel, met zijn slechtste foto.
List<WazigeFoto> wazigeFotos(
    Iterable<({String naam, Map<String, String> vak})> artiesten, Map<String, (int, int)> maten) {
  final uit = <(double, WazigeFoto)>[];
  for (final a in artiesten) {
    (double, WazigeFoto)? slechtste;
    for (final u in gekozenFotos(a.vak)) {
      final m = maten[fotoHash(u)];
      if (m != null && fotoOordeel(m.$1, m.$2) != FotoOordeel.teKlein) continue;
      final rek = m == null ? 0.0 : slechtsteOprek(m.$1, m.$2)!;
      if (slechtste == null || rek > slechtste.$1) slechtste = (rek, (naam: a.naam, adres: u, maat: m));
    }
    if (slechtste != null) uit.add(slechtste);
  }
  uit.sort((a, b) {
    final c = b.$1.compareTo(a.$1);
    return c != 0 ? c : a.$2.naam.toLowerCase().compareTo(b.$2.naam.toLowerCase());
  });
  return [for (final u in uit) u.$2];
}

/// De regel in Instellingen.
class WazigeFotosRegel extends StatelessWidget {
  const WazigeFotosRegel({super.key});

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('wazige-fotos-knop'),
          icon: const Icon(Icons.image_search_rounded, size: 18),
          label: const Text('Wazige artiestfoto\'s vervangen'),
          onPressed: () => showDialog<void>(context: context, builder: (_) => const WazigeFotos()),
        ),
      );
}

/// Opent "Foto kiezen": true veranderd, false overgeslagen, null gesloten.
typedef FotoKiezer = Future<bool?> Function(BuildContext context, String artiest, {String? teller});

class WazigeFotos extends StatefulWidget {
  const WazigeFotos({super.key, this.kies});

  /// Alleen voor een toets anders dan de echte.
  final FotoKiezer? kies;

  @override
  State<WazigeFotos> createState() => _WazigeFotosState();
}

class _WazigeFotosState extends State<WazigeFotos> {
  Map<String, (int, int)>? _maten;

  @override
  void initState() {
    super.initState();
    unawaited(_meet());
  }

  Future<void> _meet() async {
    final m = await context.read<LibraryStore>().fotoMaten();
    if (mounted) setState(() => _maten = m);
  }

  /// Vanaf [vanaf] de hele lijst af: na Bewaar of Overslaan komt vanzelf de volgende (Saber, 19-12-2026). Sluiten stopt.
  Future<void> _werkAf(List<WazigeFoto> lijst, int vanaf) async {
    final kies = widget.kies ?? (c, a, {teller}) => kiesArtiestFoto(c, a, teller: teller);
    for (var i = vanaf; i < lijst.length; i++) {
      final r = await kies(context, lijst[i].naam, teller: '${i + 1} van ${lijst.length}');
      if (!mounted || r == null) break;
    }
    await _meet();
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryStore>();
    final maten = _maten;
    final lijst = maten == null ? const <WazigeFoto>[] : wazigeFotos(lib.artiestenMetFoto(), maten);
    final smal = isCompact(context);
    return Dialog(
      backgroundColor: kPaneel,
      insetPadding: EdgeInsets.all(smal ? 8 : 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: dialogWidth(context, 620),
        height: dialogHeight(context, 820),
        child: Padding(
          padding: EdgeInsets.fromLTRB(smal ? 14 : 22, 12, smal ? 14 : 22, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(lijst.isEmpty ? 'Wazige foto\'s' : 'Wazige foto\'s (${lijst.length})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ),
              IconButton(
                  tooltip: 'Sluiten', icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.of(context).pop()),
            ]),
            if (maten == null)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            // Leeg antwoord: een pc zonder deze functie, of een pc die de foto's nog moet ophalen (enkele minuten na de start).
            else if (maten.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text('De pc heeft je foto\'s nog niet gemeten. Probeer het over een paar minuten opnieuw.',
                    style: TextStyle(color: kGedempt)),
              )
            else if (lijst.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text('Al je gekozen foto\'s zijn scherp genoeg.', style: TextStyle(color: kGedempt)),
              )
            else ...[
              Text('Foto\'s die jij koos en die te klein zijn voor je schermen. Na elke nieuwe foto komt de volgende.',
                  style: TextStyle(color: kGedempt, fontSize: 13)),
              const SizedBox(height: 10),
              FilledButton.icon(
                key: const ValueKey('wazig-begin'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Begin bij de kleinste'),
                onPressed: () => _werkAf(lijst, 0),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.only(bottom: 16),
                  itemCount: lijst.length,
                  itemBuilder: (_, i) => _rij(lijst, i),
                ),
              ),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _rij(List<WazigeFoto> lijst, int i) {
    final f = lijst[i];
    return Pressable(
      key: ValueKey('wazig-${f.naam}'),
      onPressed: () => _werkAf(lijst, i),
      borderRadius: BorderRadius.circular(10),
      scaleOnFocus: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          GekozenPortret(
              adres: f.adres,
              maat: 52,
              hoek: 8,
              terugval: (_) => ZonderFoto(naam: f.naam, maat: 52, hoek: 8)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(f.naam,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              Text(
                  f.maat == null
                      ? 'Nog niet gemeten, of niet meer te vinden'
                      : '${f.maat!.$1} × ${f.maat!.$2} · ${FotoOordeel.teKlein.woord}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12, color: f.maat == null ? kGedempt : oordeelKleur(FotoOordeel.teKlein))),
            ]),
          ),
          Icon(Icons.chevron_right_rounded, color: kGedempt),
        ]),
      ),
    );
  }
}
