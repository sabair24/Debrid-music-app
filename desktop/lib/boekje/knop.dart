/// De weg naar het boekje: een knop die er alleen is als er een boekje is.
library;

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../library.dart';
import '../models.dart';
import '../paths.dart';
import '../settings.dart';
import '../tv.dart';
import 'aansluiten.dart';
import 'dienst.dart';
import 'ritsel.dart';
import 'scherm.dart';

class BoekjeKnop extends StatefulWidget {
  const BoekjeKnop({super.key, required this.album, required this.bouw});

  /// Null: wat er speelt staat niet in je bibliotheek.
  final Album? album;

  /// Tekent de knop. Zonder boekje wordt dit niet gevraagd en neemt de knop geen plaats in.
  final Widget Function(BuildContext context, VoidCallback open) bouw;

  @override
  State<BoekjeKnop> createState() => _BoekjeKnopState();
}

class _BoekjeKnopState extends State<BoekjeKnop> {
  static Ritsel? _ritsel;
  Timer? _straks;
  String? _sleutel;

  @override
  void dispose() {
    _straks?.cancel();
    super.dispose();
  }

  void _open(LibraryStore library, BoekjeDienst dienst, Album a) {
    final settings = context.read<AppSettings>();
    _ritsel ??= Ritsel(
      map: () => Directory('$appDir${Platform.pathSeparator}boekjes'),
      aan: () => settings.boekjeGeluid,
      tv: isTv,
    );
    Navigator.of(context, rootNavigator: true).push(
      BoekjeScherm.route(
        BoekjeScherm(
          vraag: boekjeVraag(library, a),
          albumId: library.uidOf(a),
          dienst: dienst,
          hoes: a.correctedCover ?? a.cover,
          ritsel: _ritsel,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.album, dienst = BoekjeDienst.vast, library = context.read<LibraryStore>();
    if (a == null || dienst == null || !magBoekje(a)) return const SizedBox.shrink();
    final v = boekjeVraag(library, a);
    if (_sleutel != v.sleutel) {
      _sleutel = v.sleutel;
      // Even wachten: wie doorbladert langs albums of nummers, vraagt niets.
      _straks?.cancel();
      _straks = Timer(const Duration(milliseconds: 400), () async {
        await dienst.kijk(v);
        if (mounted && _sleutel == v.sleutel) await dienst.zorg(v, library.uidOf(a));
      });
    }
    return ValueListenableBuilder(
      valueListenable: dienst.stand(v),
      builder: (context, s, _) => s.bestaat ? widget.bouw(context, () => _open(library, dienst, a)) : const SizedBox.shrink(),
    );
  }
}

/// Het papiergeluid en de trilling, aan of uit. In Instellingen, op elk toestel behalve de tv: daar klinkt het nooit.
class BoekjeRegel extends StatelessWidget {
  const BoekjeRegel({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettings>(), tril = Platform.isAndroid || Platform.isIOS;
    const letter = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SwitchListTile(
        key: const ValueKey('instelling-boekje-geluid'),
        contentPadding: rijRand,
        dense: true,
        value: settings.boekjeGeluid,
        onChanged: (aan) async {
          settings.boekjeGeluid = aan;
          await settings.save();
        },
        title: Text(tril ? 'Papiergeluid en trilling in boekjes' : 'Papiergeluid in boekjes', style: letter),
      ),
      // Alleen waar het gebeurt: op de pc.
      if (BoekjeDienst.vast?.verscherp != null)
        SwitchListTile(
          key: const ValueKey('instelling-boekje-scherp'),
          contentPadding: rijRand,
          dense: true,
          value: settings.boekjeScherp,
          onChanged: (aan) async {
            settings.boekjeScherp = aan;
            await settings.save();
          },
          title: const Text('Kleine boekjes scherper maken', style: letter),
          subtitle: const Text(
            'Geldt op al je toestellen. De originele scans blijven bewaard.',
            style: TextStyle(fontSize: 11.5),
          ),
        ),
    ]);
  }
}
