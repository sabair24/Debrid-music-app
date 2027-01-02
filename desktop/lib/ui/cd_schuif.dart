/// De cd die uit een tegel schuift: met een muis bij het aanwijzen, op een aanraakscherm met één tik.
///
/// Saber, 02-01-2027, over de albumlijst van een artiest: *"als ik de cd 1 maal tab de cd er uit komt en dubble tab de album
/// opent"*, en een uur later ook voor de tegels in Albums en in de discografie.
library;

import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';

import '../tv.dart' show isTv;
import 'tegel.dart' show HoesBouwer, kTegelSchijfUit;

const _vingers = {PointerDeviceKind.touch, PointerDeviceKind.stylus, PointerDeviceKind.invertedStylus};

mixin CdSchuif<T extends StatefulWidget> on State<T> {
  /// Hoe lang de cd hooguit op zijn scan wacht.
  ///
  /// **Eerst de scan, dan de cd.** Zonder dit schoof er een getekende zilveren schijf uit, en vaagde de echte cd er pas daarna
  /// overheen (Saber, 18-10-2026: "niet direct laden").
  static const kCdWacht = Duration(milliseconds: 250);

  /// De tegel waar een vinger de cd uit haalde: één tegelijk.
  static final _getikt = ValueNotifier<State?>(null);

  /// De cd bestaat pas na de eerste keer aanwijzen. Een rij van twaalf nieuwe tegels bouwde ze anders allemaal mee in het beeld
  /// waarin de rij in zicht scrolde (warmte.log, 17-10-2026: pieken van 24 ms bouwen).
  bool cdGebouwd = false;

  /// De cd is eruit. Volgt een beeld later op het eerste aanwijzen: anders heeft het uitschuiven geen beginstand.
  bool cdUit = false;

  /// De cd schuift nog terug: tot dan blijft hij zichtbaar. Daarna tekent hij niets meer.
  bool cdTerug = false;

  /// Haalde een vinger hem eruit, en niet de muis?
  bool get doorVinger => _doorVinger;

  bool _doorVinger = false, _muisErop = false, _vinger = false;
  bool get _erop => _muisErop || _doorVinger;
  Timer? _terugKlok, _naOpenen;

  /// Is er een cd die een tik eruit kan halen?
  bool get heeftCd;

  /// Wat er gelezen moet zijn voor de cd uitschuift. Null: hij kan meteen.
  Future<void>? cdKlaarleggen();

  /// Is deze druk van een vinger op een tegel met een cd? Dan is het [tik], en geen gewone druk.
  bool get isTik => _vinger && heeftCd && !isTv;

  @override
  void initState() {
    super.initState();
    _getikt.addListener(_volgTik);
  }

  @override
  void dispose() {
    _getikt.removeListener(_volgTik);
    if (_getikt.value == this) _getikt.value = null;
    _terugKlok?.cancel();
    _naOpenen?.cancel();
    super.dispose();
  }

  void _volgTik() {
    final nu = _getikt.value == this;
    if (nu == _doorVinger) return;
    _doorVinger = nu;
    if (nu) {
      _eruit();
    } else if (!_muisErop) {
      _erin();
    }
  }

  void muisErop() {
    _muisErop = true;
    _eruit();
  }

  void muisEraf() {
    _muisErop = false;
    if (!_doorVinger) _erin();
  }

  void _eruit() {
    _terugKlok?.cancel();
    if (cdGebouwd) {
      setState(() => cdUit = true);
      return;
    }
    final klaar = cdKlaarleggen();
    if (klaar == null) {
      _bouw();
    } else {
      unawaited(klaar.timeout(kCdWacht).then((_) {}, onError: (_) {/* te traag of mislukt: dan zonder */}).then((_) => _bouw()));
    }
  }

  void _bouw() {
    if (!mounted || cdGebouwd) return;
    setState(() => cdGebouwd = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _erop) setState(() => cdUit = true);
    });
  }

  void _erin() {
    _terugKlok?.cancel();
    _terugKlok = Timer(const Duration(milliseconds: 460), () {
      if (mounted) setState(() => cdTerug = false);
    });
    setState(() {
      cdUit = false;
      cdTerug = true;
    });
  }

  /// Om de tegel: of het een vinger is, weet alleen het neerkomen. Een toets en een schermlezer komen hier niet langs, en openen
  /// dus meteen.
  Widget voelt(Widget kind) => Listener(
        onPointerDown: (e) => _vinger = _vingers.contains(e.kind),
        onPointerCancel: (_) => _vinger = false,
        child: kind,
      );

  /// Zit de cd er nog in, dan komt hij eruit; anders gaat het album open. Twee snelle tikken doen zo allebei, zonder dat de eerste
  /// op een tweede wacht.
  void tik(VoidCallback openen) {
    _vinger = false;
    // Een derde tik terwijl de plaat al opengaat: die pagina ligt er al bovenop.
    if (ModalRoute.of(context)?.isCurrent == false) return;
    if (!_doorVinger) {
      _naOpenen?.cancel();
      _getikt.value = this;
      return;
    }
    openen();
    // Onder de albumpagina weer in de hoes: anders opende de eerste tik hem na het teruggaan meteen opnieuw.
    _naOpenen?.cancel();
    _naOpenen = Timer(const Duration(milliseconds: 500), () {
      if (_getikt.value == this) _getikt.value = null;
    });
  }
}

/// De cd achter een hoes van [maat], en die hoes ([child]).
///
/// De hoes gaat zelf de helft van de weg naar links. In een raster tekent de tegel rechts ervan later, en die dekte een cd die
/// alleen naar rechts schoof voor het grootste deel af; zo blijft hij binnen de eigen cel plus de tussenruimte.
class CdAchterHoes extends StatelessWidget {
  const CdAchterHoes({super.key, required this.maat, required this.uit, required this.terug, required this.schijf, required this.child});

  final double maat;
  final bool uit, terug;

  /// Null: geen cd, of nog niet nodig. Dan blijft de hoes liggen.
  final HoesBouwer? schijf;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(clipBehavior: Clip.none, children: [
        if (schijf != null)
          AnimatedPositioned(
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutBack,
            left: uit ? maat * kTegelSchijfUit / 2 : maat * .02,
            top: maat * .02,
            width: maat * .96,
            height: maat * .96,
            // Opgebouwd maar onzichtbaar in rust: zo schuift hij vloeiend uit (de animatie heeft een beginstand) en kost hij niets
            // zolang hij achter de hoes ligt.
            child: Visibility(
              visible: uit || terug,
              maintainState: true,
              maintainAnimation: true,
              maintainSize: true,
              child: IgnorePointer(
                child: AnimatedRotation(
                  turns: uit ? .12 : 0,
                  duration: const Duration(milliseconds: 420),
                  curve: Curves.easeOutCubic,
                  child: schijf!(maat * .96),
                ),
              ),
            ),
          ),
        AnimatedSlide(
          offset: Offset(uit && schijf != null ? -kTegelSchijfUit / 2 : 0, 0),
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutBack,
          child: child,
        ),
      ]);
}
