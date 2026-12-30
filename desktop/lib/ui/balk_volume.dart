/// Het volume in de brede spelerbalk (Saber, 30-12-2026: "ik wil in de speelbalk ook de volumen kunnen aanpassen, want
/// anders moet ik altij naar de nu spelend screen. zorg dat het mooi past en mooi oogt").
///
/// Waar naast de knoppen plaats is, staat een schuif boven het rechtereind van de tijdbalk ([BalkVolume]). Waar die er
/// niet is (iPad, een smal venster, een gsm die ligt), één icoon in het rechtervak dat dezelfde schuif boven de balk
/// opent ([BalkVolumeKnop]). ▶ blijft in beide gevallen in het midden, en de tijdbalk even lang.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'kleuren.dart';

/// De smalste schuif (met icoon en getal) waar je nog op mikt, en de breedste: langer oogt als een tweede tijdbalk.
const double kBalkVolumeMin = 140, kBalkVolumeMax = 180;

/// Hoogstens zo vaak een nieuwe stand naar een speaker waar dit toestel zelf naar speelt: elke pixel van een beweging
/// is te veel voor zo'n apparaat.
const Duration kSpeakerVolumeTussen = Duration(milliseconds: 100);

/// Eén tik van het muiswiel.
const int kBalkVolumeWiel = 2;

/// Wiens volume het is ([bron], [naam]), hoe hard, en hoe je het zet. [tussen]: hoogstens zo vaak sturen; een zone en
/// dit toestel remmen zelf al.
typedef VolumeVan = ({String bron, String? naam, int waarde, ValueChanged<int> zet, Duration tussen});

/// De schuif: icoon (dempen), schuif, getal.
class BalkVolume extends StatefulWidget {
  const BalkVolume({super.key, required this.van});

  final VolumeVan van;

  @override
  State<BalkVolume> createState() => _BalkVolumeState();
}

class _BalkVolumeState extends State<BalkVolume> {
  /// Wat je net schoof, tot de bron het zelf meldt: een antwoord van vóór je beweging zou de schuif terugtrekken.
  int? _eigen;
  Timer? _vergeet, _straks;
  int _verstuurdOp = 0;

  /// De stand van vóór het dempen.
  int? _voorStil;

  int get _nu => _eigen ?? widget.van.waarde.clamp(0, 100);

  void _naar(int v, {bool meteen = false}) {
    final w = v.clamp(0, 100);
    if (w == _nu && !meteen) return;
    setState(() => _eigen = w);
    _vergeet?.cancel();
    _vergeet = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _eigen = null);
    });
    _straks?.cancel();
    final wacht = meteen
        ? 0
        : widget.van.tussen.inMilliseconds - (DateTime.now().millisecondsSinceEpoch - _verstuurdOp);
    if (wacht > 0) {
      _straks = Timer(Duration(milliseconds: wacht), () => _stuur(w));
    } else {
      _stuur(w);
    }
  }

  void _stuur(int v) {
    _verstuurdOp = DateTime.now().millisecondsSinceEpoch;
    widget.van.zet(v);
  }

  void _demp() {
    if (_nu > 0) {
      _voorStil = _nu;
      _naar(0, meteen: true);
    } else {
      // Stond hij al op nul voor jij hier drukte, dan is er geen vorige stand: zacht beginnen.
      _naar(_voorStil ?? 20, meteen: true);
    }
  }

  void _wiel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || e.scrollDelta.dy == 0) return;
    GestureBinding.instance.pointerSignalResolver
        .register(e, (_) => _naar(_nu + (e.scrollDelta.dy < 0 ? kBalkVolumeWiel : -kBalkVolumeWiel)));
  }

  @override
  void dispose() {
    _vergeet?.cancel();
    // De laatste stand komt altijd aan, ook als de balk intussen verdwijnt.
    if (_straks?.isActive ?? false) {
      _straks!.cancel();
      if (_eigen case final v?) widget.van.zet(v);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = _nu;
    return Listener(
      onPointerSignal: _wiel,
      child: Row(children: [
        IconButton(
          tooltip: v == 0 ? 'Geluid weer aan' : 'Dempen',
          onPressed: _demp,
          color: kGedempt,
          iconSize: 20,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 32, height: 36),
          style: const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
          icon: Icon(volumeIcoon(v)),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
              activeTrackColor: kAccent,
              inactiveTrackColor: kLijn,
              thumbColor: kFel,
            ),
            child: Slider(
              value: v.toDouble(),
              max: 100,
              semanticFormatterCallback: (x) => 'Volume ${x.round()}',
              onChanged: (x) => _naar(x.round()),
              onChangeEnd: (x) => _naar(x.round(), meteen: true),
            ),
          ),
        ),
        SizedBox(
          width: 24,
          child: Text('$v',
              textAlign: TextAlign.right,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                  color: kGedempt, fontSize: 11.5, fontFeatures: const [FontFeature.tabularFigures()])),
        ),
      ]),
    );
  }
}

IconData volumeIcoon(int v) => v == 0
    ? Icons.volume_off_rounded
    : v < 50
        ? Icons.volume_down_rounded
        : Icons.volume_up_rounded;

/// Hetzelfde achter één icoon, voor een balk zonder plaats voor de schuif.
class BalkVolumeKnop extends StatefulWidget {
  const BalkVolumeKnop({super.key, required this.van});

  final VolumeVan van;

  @override
  State<BalkVolumeKnop> createState() => _BalkVolumeKnopState();
}

class _BalkVolumeKnopState extends State<BalkVolumeKnop> {
  /// Het blad met zijn rand van 10, 14, 6 en 6 mee.
  static const double _bladBreed = 254, _bladHoog = 56;

  final _menu = MenuController();

  @override
  Widget build(BuildContext context) {
    final van = widget.van;
    return MenuAnchor(
      controller: _menu,
      // Net boven de balk, met de rechterkant boven het icoon: de knop staat 18 punten onder de bovenrand van de balk.
      alignmentOffset: const Offset(-_bladBreed, -_bladHoog - 18 - 8),
      style: MenuStyle(
        alignment: AlignmentDirectional.topEnd,
        backgroundColor: WidgetStatePropertyAll(kPaneel),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16), side: BorderSide(color: kLijn))),
        padding: const WidgetStatePropertyAll(EdgeInsets.fromLTRB(10, 6, 14, 6)),
      ),
      menuChildren: [
        SizedBox(
          key: const ValueKey('balk-volume-blad'),
          width: _bladBreed - 24,
          height: _bladHoog - 12,
          child: BalkVolume(key: ValueKey('blad-${van.bron}'), van: van),
        ),
      ],
      child: IconButton(
        key: const ValueKey('balk-volume-knop'),
        tooltip: van.naam == null ? 'Volume' : 'Volume van ${van.naam}',
        color: kGedempt,
        iconSize: 20,
        icon: Icon(volumeIcoon(van.waarde)),
        onPressed: () => _menu.isOpen ? _menu.close() : _menu.open(),
      ),
    );
  }
}

/// Hoe breed de schuif mag zijn als er naast de knoppen [vrij] punten over zijn, of null: dan het icoon.
double? volumeBreedteBij(double vrij) => vrij < kBalkVolumeMin ? null : math.min(vrij, kBalkVolumeMax);
