/// Driving the app with a remote control.
///
/// A television has no pointer. Everything you can do there you do by moving a highlight with four
/// arrows and pressing OK — so every control must be able to hold that highlight, must show that it
/// holds it, and must act on OK. Flutter gives focus to its own Material widgets and nothing else,
/// which is why the app's own tiles, pills and covers were unreachable on the Shield while the
/// text fields were fine.
///
/// One widget here does all three things, so it is done the same way in all forty places rather
/// than forty slightly different ways.
library;

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'navigatie.dart' show BalkRuimte;
import 'ui/glas.dart';
import 'ui/kleuren.dart';

/// Is this a television? Read once at startup by [initTvMode].
///
/// A getter over a mutable field rather than a constant: the answer comes from the platform and is
/// therefore not known when the file is loaded, but it never changes afterwards.
bool get isTv => _isTv;
bool _isTv = false;

const _channel = MethodChannel('debridmusic/device');

/// Ask Android whether this is a TV. Call before `runApp`.
///
/// Retries, and that is not defensiveness — it is a race with a known cause. `audio_service` warms
/// a Flutter engine up front, so Dart's `main()` can start running before the activity has attached
/// and registered this channel. Ask once and a Shield answers "not a television", which is how the
/// focus rings came out invisible the first time.
///
/// Nothing has been drawn yet at this point, so waiting a few tens of milliseconds costs nothing,
/// and the loop is bounded: a device that never answers is not a television, which is the right
/// answer everywhere except Android TV.
Future<void> initTvMode() async {
  if (!Platform.isAndroid) return;
  for (var attempt = 0; attempt < 20; attempt++) {
    try {
      _isTv = await _channel.invokeMethod<bool>('isTv') ?? false;
      debugPrint('Device is a television: $_isTv');
      if (_isTv) {
        // Flutter decides whether to DRAW a focus highlight from how the app is being used, and on
        // Android it starts at "touch" — no highlight — until a key arrives. A television is never
        // touched, so that default means the very first press moves an invisible highlight and the
        // screen appears not to react. Say it outright instead.
        FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      }
      return;
    } on MissingPluginException {
      // The activity has not attached yet. Give the platform thread a moment and ask again.
      await Future<void>.delayed(const Duration(milliseconds: 25));
    } catch (e) {
      debugPrint('TV detection unavailable: $e');
      return;
    }
  }
  debugPrint('TV detection did not answer; assuming not a television.');
}

/// Overrides the detected answer, for tests and for `flutter run` on a desktop while working on
/// the ten-foot layout.
@visibleForTesting
void setTvModeForTest(bool value) => _isTv = value;

/// Wanneer iemand de afstandsbediening van deze tv het laatst gebruikte (een toets omlaag, main.dart). Zie [tvOnbediend].
DateTime tvLaatstBediend = DateTime.now();

/// Zo lang zonder één toets heet de tv onbediend ([tvOnbediend]).
const Duration kTvOnbediendNa = Duration(minutes: 2);

/// Speelt de tv voor zich uit, zonder dat iemand hem bedient?
///
/// **Waarom (21-11-2026).** Een radio op de Shield, live gemeten: de tekendraad stond om de ~15 s 250–300 ms stil, 3 tot
/// 6 keer per minuut, en vóór de radio nul keer. Tijdens een radio verandert de catalogus van de pc bij bijna elke ronde
/// van vijftien seconden (een nummer landt, zijn plaat wordt rechtgezet, de luidheid gemeten, een hoes gevonden), en dan
/// haalde de Shield telkens de hele catalogus (3 MB, 2150 nummers) en bouwde hij alles opnieuw op — op de tekendraad.
/// Saber: *"los dit op nu"*. Wie naar de draaiende cd kijkt, heeft die verse catalogus niet nodig: de radio krijgt een
/// geland nummer rechtstreeks van de pc. Dus vraagt een onbediende tv alleen of er iets veranderde
/// ([LibraryStore.onbediend]), en haalt hij de catalogus pas bij de eerste toets — of na tien minuten.
bool tvOnbediend({DateTime? nu}) => isTv && (nu ?? DateTime.now()).difference(tvLaatstBediend) >= kTvOnbediendNa;

/// Is the window narrow enough that things have to stack rather than sit side by side?
///
/// A phone in portrait is about 412 points wide. Until now the app had exactly one breakpoint, and
/// it only moved the wordmark in the top bar — everything else was either desktop-sized or
/// "touch"-sized, and `_isTouch` cannot tell a 412-point phone from an 834-point iPad. That is why
/// the album page gave its title column eight points and printed one letter per line.
///
/// 600 is where a layout designed side-by-side stops fitting side by side, not a device class: a
/// desktop window dragged narrow gets the same treatment, which is the honest test of whether the
/// narrow layout actually works.
bool isCompact(BuildContext context) => MediaQuery.sizeOf(context).width < 600;

/// Is dit een scherm dat wél naast elkaar past, maar géén bureaublad is?
///
/// **Het gat dat dit dicht.** Er was precies één drempel, en alles erboven kreeg dezelfde indeling:
/// een iPad in portret is 834 punten breed en kwam daarmee in dezelfde bak als een monitor van
/// 2560. Twee plekken hebben dat opgemerkt en er lokaal omheen gerekend — de spelerbalk
/// (`main.dart`, "twee blokken van 280 plus de knoppen passen niet op een iPad in portret") en de
/// bovenbalk — maar de rest van de app weet het niet.
///
/// **De grenzen, en waarom juist deze.** Een iPad is 834 (portret) of 1194 (liggend); een Shield
/// legt op 960 uit maar wordt door [isTv] al apart afgehandeld. Onder de 600 stapelt alles al
/// ([isCompact]); vanaf 1280 is er ruimte voor een bureaubladindeling met een kolom ernaast. Wat
/// daartussen zit is breed genoeg voor twee kolommen en te smal voor drie.
///
/// Gebruik dit voor RUIMTE — kleinere goten, minder diepe inspringing, minder kolommen — niet om
/// dingen te verbergen. Een iPad kan alles wat een pc kan; hij heeft alleen minder plek.
bool isTablet(BuildContext context) {
  final w = MediaQuery.sizeOf(context).width;
  return w >= 600 && w < 1280;
}

/// Een bureaublad: Windows, macOS of Linux.
bool get isBureaublad =>
    bureaubladVoorToets ?? (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

/// Zet [isBureaublad] vast, voor een toets die een iPad naspeelt. Null = het echte platform.
@visibleForTesting
bool? bureaubladVoorToets;

/// Glas zonder echte vervaging — alleen de vulling, de rand en de schaduw. Overal behalve op een
/// bureaublad.
///
/// **Gemeten, niet geraden.** Saber op 10-10-2026: *"de ipad wordt nog altijd extreem warm heet
/// zelf, bij album detailscreen ook en now playing, eigenlijk overal"*. De warmtemeter van 3.9.458
/// gaf in `warmte.log` van de iPad (120 Hz, 1668×2388 px), over 72 vensters van tien seconden:
/// steeds ~60 beelden per seconde zolang de cd draait, en per beeld 1,4 ms rasteren op een scherm
/// met 0–2 glasvlakken tegen gemiddeld 6,5 ms (tot 24 ms) met 8 of meer — de albumpagina en Nu
/// speelt, precies waar de cd draait. Een `BackdropFilter` is de enige laag die niet bewaard kan
/// worden: bij elk beeld leest hij het scherm terug en vervaagt het opnieuw, en dat tien tot veertien
/// keer. De GPU stond op die schermen tot 100 % bezet en de batterij zakte 10 % in elf minuten.
///
/// De telefoon kreeg zijn glas om dezelfde reden al zonder vervaging (`isCompact`), en de
/// televisie (`isTv`) ook. Breedte was de verkeerde maat: een iPad is breed, maar heeft net zo goed
/// een batterij en een GPU die warm wordt. Op een pc kost het niets wat telt.
///
/// **Sinds 16-10-2026 wél vervaging op een toestel, en die meting is precies waarom het nu kan.** Het
/// waren tien tot veertien vervagingen die elk apart het scherm teruglazen. Nu hebben alle matte
/// vlakken hetzelfde filter onder één `BackdropGroup`: één terugleesbeurt voor allemaal (zie
/// `ui/glas.dart`). En een bewaker meet de tekentijd: wordt het te zwaar, dan gaat het glas terug naar
/// mat en daarna naar plat — en dan geldt dit weer. Saber koos dat zo: vloeibaar glas, overal.
bool get glasZonderVervaging => isTv || GlasKwaliteit.stand.value == GlasStand.plat;

/// How far the disc slides out from behind the sleeve, as a fraction of the sleeve's width.
///
/// This is reserved WIDTH: [AlbumArt] lays out `size * (1 + factor)`, so on a phone in portrait
/// every percent of it comes off the sleeve and off whatever shares the row. Sideways, and on a
/// television, there is width to spare and the disc gets its full stride.
double discTravelFactor(BuildContext context) => isCompact(context) ? .30 : .62;

/// The width a dialog may actually take.
///
/// Every dialog in this app asked for a fixed width between 460 and 860 points, chosen when the
/// only thing running it was a desktop window. On a phone each one of those overflows its own
/// screen. Ask for what you want; take what there is.
double dialogWidth(BuildContext context, double preferred) {
  final available = MediaQuery.sizeOf(context).width - 32;
  return preferred < available ? preferred : available;
}

/// The same for height, for the dialogs that fix both.
///
/// De marge is niet vast, en dat is op een LIGGENDE telefoon het verschil tussen bruikbaar en niet.
/// Honderdtwintig punten is op een staand scherm van 890 een randje; op datzelfde toestel gedraaid
/// is het scherm 411 hoog en is dezelfde marge bijna een derde ervan. De uitgavekiezer hield daar
/// negentig punten lijst over onder zijn eigen kop — twee halve rijen, en scrollen door acht
/// uitgaves in een spleet.
double dialogHeight(BuildContext context, double preferred) {
  final h = MediaQuery.sizeOf(context).height;
  final available = h - (h < 520 ? 24 : 120);
  return preferred < available ? preferred : available;
}

/// How far the safe area sits in from the panel edge.
///
/// Televisions overscan: a part of the picture falls off the edge of the screen, and how much
/// differs per set. Every TV interface leaves a margin for it, and one that does not gets its
/// top row of covers cut in half on somebody's screen.
///
/// 48 by 27 is Google's 5% on the canvas this app actually gets: the Shield reports 1920x1080 at
/// density 320, so Flutter lays out on 960x540 points. The 32 by 20 it used to be is 3.3%, which
/// is inside the 5% an older set can swallow — and the back arrow of every pushed page sits in
/// exactly that strip.
///
/// [SafeArea] is not an alternative here. A television reports no display cutout and no system
/// insets, so its padding is zero and it does nothing at all on this device.
EdgeInsets get tvOverscan => isTv ? kTvOverscan : EdgeInsets.zero;

/// De maat ervan, ook op een toestel dat geen tv is: "Kop aanpassen" op de pc tekent de kop van de tv.
const kTvOverscan = EdgeInsets.symmetric(horizontal: 48, vertical: 27);

/// Links en rechts in een rij van een lijst (schakelaar, vinkje). Op een tv licht de hele rij op, en zonder deze ruimte
/// stond de tekst tegen de rand van dat vak (18-12-2026). Elders begint de tekst waar de rest van de pagina begint.
EdgeInsets get rijRand => isTv ? const EdgeInsets.symmetric(horizontal: 14) : EdgeInsets.zero;

/// Was de laatste bediening met toetsen (pijlen, Tab) en niet met de muis of een vinger? Gezet door de app ([merkInvoer]).
bool _metToetsen = false;

/// Mag focus een rij laten oplichten? Op een tv altijd: daar IS de focus de selectie. Elders alleen als je met toetsen
/// bedient. Met de muis kreeg een rij soms de focus terug (na een menu of een melding) terwijl de muis al op een andere
/// stond, en dan lichtten er twee rijen op (Saber, 25-10-2026: "het hoveren met een muis over de lijst is niet goed,
/// soms 2 rijen in eens").
bool get focusLichtOp => isTv || _metToetsen;

/// De app meldt hier wat je laatst gebruikte: een toets ([toetsen] waar) of de muis/een vinger.
void merkInvoer({required bool toetsen}) => _metToetsen = toetsen;

/// Een rij die oplicht als de muis erop staat, of als de focus erop staat en [focusLichtOp]. Muis en focus apart: één vlag
/// voor beide liet een rij aan staan die de muis al verlaten had.
mixin LichtBijMuisOfFocus<T extends StatefulWidget> on State<T> {
  bool _muisErop = false, _focusErop = false;

  bool get oplichten => _muisErop || (_focusErop && focusLichtOp);

  void muisErop(bool v) {
    if (v != _muisErop) setState(() => _muisErop = v);
  }

  void focusErop(bool v) {
    if (v != _focusErop) setState(() => _focusErop = v);
  }
}

/// A control that can be reached with a remote, clicked with a mouse and tapped with a finger.
///
/// Wraps whatever it is given rather than replacing it, so applying this to an existing tile does
/// not change how that tile looks — until it holds the highlight, and then it says so.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onPressed,
    this.onLongPress,
    this.onSecondaryTap,
    this.borderRadius = const BorderRadius.all(Radius.circular(10)),
    this.autofocus = false,
    this.focusNode,
    this.scaleOnFocus = true,
    this.ringOnFocus = true,
    this.cursor = SystemMouseCursors.click,
    this.onFocusChange,
    this.focusScale,
    this.vastePlek = true,
    this.schuifInBeeld = true,
    this.schaduwOpFocus = true,
  });

  final Widget child;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;

  /// Right-click, met de plek waar de muis stond.
  ///
  /// Kept because a mouse has one and dropping it here would quietly take a feature away from
  /// Windows, Mac and iPad to give one to the remote — where the same action is reached by holding
  /// OK, which is [onLongPress].
  ///
  /// **Waarom er een positie in zit.** Een menu hoort te verschijnen waar je klikte. Dit was een
  /// kale `VoidCallback`, en dus hing elk contextmenu aan de rand van de RIJ — op de derde rij
  /// klikken en het menu ergens anders zien opengaan leest als een fout.
  final void Function(Offset globaal)? onSecondaryTap;

  /// Matched to the shape of what is being wrapped, so the ring hugs a cover's corners instead of
  /// drawing a rectangle around a rounded card.
  final BorderRadius borderRadius;

  final bool autofocus;
  final FocusNode? focusNode;

  /// The gentle lift a focused tile gets. Off for things that sit in a tight row, where a growing
  /// neighbour would push the row around.
  final bool scaleOnFocus;

  /// Whether to draw the ring at all.
  ///
  /// Off for anything that answers "where am I" by growing instead — a cover tile. A ring around an
  /// album is a frame around the artwork, and it competes with the very thing you are looking at.
  /// On for everything that cannot grow: buttons, list rows, chips in a tight row.
  final bool ringOnFocus;

  final MouseCursor cursor;
  final ValueChanged<bool>? onFocusChange;

  /// Hoeveel hij groeit met de selectie op een tv. Null = [tileFocusScale], de maat van een hoes;
  /// een kaart over de volle breedte groeit minder, anders loopt hij het scherm uit.
  final double? focusScale;

  /// Op een tv: de selectie op een vaste plek houden ([tvVastePlek]) in plaats van in het midden.
  /// Uit voor wat zelf al beslist waar het hoort, zoals de bovenbalk.
  final bool vastePlek;

  /// Op een tv: de lijst eromheen laten schuiven als dit de selectie krijgt. Uit waar de omgeving
  /// dat zelf regelt — de kop van de artiestpagina gaat in zijn geheel naar boven zodra de selectie
  /// erin komt, en een link die zichzelf daarna nog naar zijn vaste plek trekt, schuift hem weer weg.
  final bool schuifInBeeld;

  /// Op een tv een schaduw onder het hele vlak zodra de selectie erop staat. Goed voor een dichte kaart; een tegel met een
  /// titel onder de hoes zet hem uit en geeft de schaduw aan de hoes (`TegelLicht`), anders ligt hij als een zwarte vlek
  /// achter de titel (Shield, 18-12-2026, de discografie op de artiestpagina).
  final bool schaduwOpFocus;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _focused = false;
  bool _hovered = false;

  /// Ligt er nu een vinger op? Voedt de indrukbeweging; zie [build].
  bool _ingedrukt = false;

  void _zetIngedrukt(bool v) {
    if (_ingedrukt == v || !mounted) return;
    setState(() => _ingedrukt = v);
  }

  void _activate() {
    final action = widget.onPressed;
    if (action != null) action();
  }

  /// Put the thing that just took the highlight in the middle of the list, not against its edge.
  ///
  /// Flutter's own focus scrolling brings an item just far enough to be technically visible, which
  /// leaves it flush against the top or bottom of the viewport. In this app the top of a scroll
  /// area sits under the search bar and the bottom under the player bar, so "just visible" means
  /// half-hidden — with the ring and its glow clipped, which is exactly the part that answers
  /// "where am I".
  ///
  /// Here rather than at forty call sites, and only on a television: with a mouse the pointer is
  /// already the answer, and a list that scrolls itself under the cursor would be maddening.
  void _bringIntoView() {
    if (!isTv || !widget.schuifInBeeld) return;
    final scrollable = Scrollable.maybeOf(context);
    if (scrollable == null) return;
    // After the frame: the highlight often arrives during a build, and asking a scrollable to move
    // mid-layout throws.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Nog steeds de selectie? Een rij die je naar de onthouden hoes stuurt ([TvRij]), geeft de
      // selectie in dezelfde beurt door: de eerste landing mag de lijst dan niet meer verschuiven.
      if (!mounted || !_focused) return;
      if (widget.vastePlek) {
        tvVastePlek(context);
        return;
      }
      Scrollable.ensureVisible(
        context,
        alignment: 0.5,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null || widget.onLongPress != null;

    Widget content = widget.child;

    // Only on a TV. Under a mouse the hover state already says where you are, and a ring around
    // everything the pointer touches is noise.
    // `scaleOnFocus` in the condition, not only inside it: without that every Pressable that has
    // explicitly opted OUT of growing still built an AnimatedScale, which carries its own
    // AnimationController and Ticker. They never animate, so they cost no frame time — but they are
    // created and disposed for every tile you scroll past, and that is most of the app.
    if (isTv && widget.scaleOnFocus) {
      // 200 ms en zacht uitlopend, niet 130 ms (Saber, 18-10-2026: "te bruut"). Even lang als de lijst
      // erachter onderweg is naar de vaste plek ([tvVastePlek]), zodat groeien en schuiven samen landen.
      content = AnimatedScale(
        scale: _focused ? (widget.focusScale ?? tileFocusScale) : 1.0,
        duration: kTvFocusGroei,
        curve: Curves.easeOutCubic,
        child: content,
      );
    } else if (!isTv && widget.onPressed != null) {
      // **Aanraakfeedback, en dit was het grootste gat op een telefoon.**
      //
      // Alles wat je kunt aantikken loopt door deze widget: elke albumtegel, elke nummerrij, elke
      // starttegel. De enige zichtbare reactie zat op `hover` (een `MouseRegion`) en op `focus` —
      // en die vuren op een telefoon nooit. Je tikte een album aan, er gebeurde twee tot vier
      // tienden van een seconde niets, en dan verscheen de pagina. Dat is de reden dat de app traag
      // aanvoelde terwijl hij dat niet was.
      //
      // Bewust een indrukbeweging en geen inktvlek: deze app tekent tegels met eigen hoeken en
      // schaduwen, en een ripple die daar overheen loopt ziet er verkeerd uit. Klein en kort — je
      // moet het voelen, niet zien.
      content = AnimatedScale(
        scale: _ingedrukt ? .97 : 1.0,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOut,
        child: content,
      );
    }

    // Holding OK is a real gesture on a remote, and Flutter does not give it to you.
    //
    // ActivateIntent fires on key DOWN, so a hold had already run onPressed before anything could
    // notice it was a hold — which meant "hold OK to set the backdrop" silently overwrote the
    // portrait instead. When there is a long press to reach, the keys are handled here on the way
    // UP: short is a press, long is a long press. Nothing changes for a mouse, or when a widget has
    // no long press to offer.
    final holdable = isTv && widget.onLongPress != null && widget.onPressed != null;

    Widget detector = FocusableActionDetector(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      enabled: enabled,
      mouseCursor: enabled ? widget.cursor : MouseCursor.defer,
      onShowFocusHighlight: (v) {
        if (v == _focused) return;
        setState(() => _focused = v);
        widget.onFocusChange?.call(v);
        if (v) _bringIntoView();
      },
      onShowHoverHighlight: (v) => v == _hovered ? null : setState(() => _hovered = v),
      shortcuts: holdable ? const <ShortcutActivator, Intent>{} : _activateShortcuts,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
          _activate();
          return null;
        }),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPressed,
        onLongPress: widget.onLongPress,
        // `onSecondaryTapDown` en niet `onSecondaryTap`: alleen de eerste draagt een coördinaat.
        onSecondaryTapDown: widget.onSecondaryTap == null
            ? null
            : (d) => widget.onSecondaryTap!(d.globalPosition),
        // De drie haken die de indrukbeweging hierboven voeden. `onTapCancel` hoort erbij: wie
        // begint te scrollen met zijn vinger op een tegel moet die tegel weer zien opveren, anders
        // blijft hij ingedrukt staan terwijl de lijst wegschuift.
        onTapDown: isTv || widget.onPressed == null ? null : (_) => _zetIngedrukt(true),
        onTapUp: isTv || widget.onPressed == null ? null : (_) => _zetIngedrukt(false),
        onTapCancel: isTv || widget.onPressed == null ? null : () => _zetIngedrukt(false),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: widget.borderRadius,
            // Op een tv GEEN rand en geen gloed, maar een zachte glazen pil (Saber, 16-10-2026: "te
            // veel witte schijn rond de knop, is lelijk" — en eerder "paars gekleurde tekst, geen
            // rand, glass look"). De letters worden paars waar ze zelf geen kleur zetten (zie
            // [_paarsBijSelectie]).
            color: isTv && _focused && widget.ringOnFocus ? kTvSelectieGlas : null,
            border: Border.all(
              // Transparent rather than absent, so the ring appearing does not change the widget's
              // size and shift everything around it by two pixels.
              color: _focused && widget.ringOnFocus && !isTv ? _ring : Colors.transparent,
              width: _ringWidth,
            ),
            boxShadow: !_focused
                ? null
                : widget.ringOnFocus
                    ? (isTv ? null : [BoxShadow(color: _ring.withValues(alpha: .45), blurRadius: 18, spreadRadius: 1)])
                    // Een hoes krijgt geen kader (zie [ringOnFocus]); op een tv tilt hij wél op: een
                    // schaduw eronder, zodat de groei leest als "naar je toe" en niet als een sprong.
                    : isTv && widget.scaleOnFocus && widget.schaduwOpFocus
                        ? const [BoxShadow(color: Color(0x99000000), blurRadius: 26, offset: Offset(0, 10))]
                        : null,
          ),
          child: _paarsBijSelectie(content),
        ),
      ),
    );

    if (!holdable) return detector;

    // Wrapped, not focusable: key events bubble from the focused node up through its ancestors, so
    // this sees OK without adding a second stop in front of every control that has a long press.
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onHoldKey,
      child: detector,
    );
  }

  /// Op een tv met de selectie: letters en pictogrammen paars, behalve waar ze zelf een kleur zetten.
  /// Alleen voor wat een rand zou krijgen ([Pressable.ringOnFocus]); een hoes houdt zijn kleuren.
  Widget _paarsBijSelectie(Widget kind) {
    if (!isTv || !_focused || !widget.ringOnFocus) return kind;
    return DefaultTextStyle.merge(
      style: TextStyle(color: kPaarsOpGlas),
      child: IconTheme.merge(data: IconThemeData(color: kPaarsOpGlas), child: kind),
    );
  }

  /// When OK went down, so the way up can tell a press from a hold.
  DateTime? _downAt;

  /// Set when the key started auto-repeating, which is Android's own way of saying "still held".
  ///
  /// Checked as well as the clock, not instead of it: a remote that repeats quickly would beat a
  /// wall-clock threshold, and one that does not repeat at all still gets caught by the clock.
  bool _repeated = false;

  static const _holdFor = Duration(milliseconds: 500);

  KeyEventResult _onHoldKey(FocusNode _, KeyEvent e) {
    final k = e.logicalKey;
    final ours = k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.gameButtonA ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter ||
        k == LogicalKeyboardKey.space;
    if (!ours) return KeyEventResult.ignored;
    // Repeats are what a held button produces; they are not extra presses.
    if (e is KeyRepeatEvent) {
      _repeated = true;
      return KeyEventResult.handled;
    }
    if (e is KeyDownEvent) {
      _downAt = DateTime.now();
      _repeated = false;
      return KeyEventResult.handled;
    }
    if (e is KeyUpEvent) {
      final down = _downAt;
      final held = _repeated;
      _downAt = null;
      _repeated = false;
      if (down == null) return KeyEventResult.ignored;
      if (held || DateTime.now().difference(down) >= _holdFor) {
        widget.onLongPress?.call();
      } else {
        _activate();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }
}

/// Het woord bij een knop op een tv: [label] komt in beeld zodra de afstandsbediening op [child] staat.
///
/// Alleen een merkje; het kind blijft precies zoals het is, dus de iconen van een rij staan altijd op één lijn. Het
/// woord zelf tekent de laag over de hele app: zie [TvOnderschriftLaag] in `ui/tv_onderschrift.dart`, met waarom.
///
/// Nodig voor een korter woord dan de tip van een [IconButton], of voor iets dat geen [IconButton] is. Een
/// [IconButton] met een tip heeft dit niet nodig.
class TvLabelled extends StatelessWidget {
  const TvLabelled({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// A [Pressable] on a television and nothing at all anywhere else.
///
/// For the handful of places where the remote needs a step that a mouse must not get. Written as a
/// widget rather than an `if` at each call site so the child is built once and reads the same in
/// both cases — a conditional tree there would mean the field is rebuilt from scratch whenever the
/// condition is touched, losing what you were typing.
class MaybePressable extends StatelessWidget {
  const MaybePressable({
    super.key,
    required this.enabled,
    required this.child,
    this.onPressed,
    this.borderRadius = const BorderRadius.all(Radius.circular(10)),
  });

  final bool enabled;
  final Widget child;
  final VoidCallback? onPressed;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return Pressable(
      onPressed: onPressed,
      borderRadius: borderRadius,
      scaleOnFocus: false,
      child: child,
    );
  }
}

/// The app's own accent, not Flutter's default focus colour. From three metres away a thin grey
/// outline on a dark panel is invisible, and "where am I" is the only question a remote asks.
///
/// **Op een tv wit, sinds 15-10-2026.** Saber, op de Shield: *"die paarse randen rond de selectie
/// zijn lelijk … ik weet nooit welke geselecteerde knoppen het zijn."* Nagekeken met schermafdrukken
/// via adb: de paarse rand viel weg op precies de knop die het meest gebruikt wordt ("Shuffle alles"
/// is zelf paars), en een geselecteerde nummerrij was een vierkante paarse balk over de volle breedte.
/// Wit is wat Google TV en Apple TV doen: het staat los van elke kleur in de app, ook van paars.
Color get kTvSelectie => isTv ? kFel : kAccent;
Color get _ring => kTvSelectie;

double get _ringWidth => isTv ? 3 : 2;

/// How much a cover tile grows while it holds the highlight.
///
/// On a television this IS the answer to "which one is selected": there is no pointer, and a tile
/// that carries artwork gets no ring, because a frame around a record sleeve competes with the
/// sleeve. From three metres 1.06 reads as a rendering artefact; 1.14 reads as a choice. With a
/// mouse the pointer already answers the question, so hovering keeps the gentle lift it had.
///
/// Anything that uses this must leave room for it — a horizontal list hands its children a tight
/// height and clips whatever grows past it. See the row height in `_section`.
double get tileFocusScale => isTv ? 1.14 : 1.06;

/// Hoe lang een hoes op een tv over het groeien doet. Zie [Pressable].
const kTvFocusGroei = Duration(milliseconds: 200);

/// Ruimte boven een raster met hoezen onder een kop. Een gekozen tegel groeit ook naar boven, en lag op Verzamelingen over
/// de kop en de knoppen heen (Shield, 18-12-2026).
double get tvTegelLucht => isTv ? 16 : 0;

/// Hoeveel een kaart over de volle breedte groeit met de selectie op een tv ("Zeg wat je wil
/// horen"). Een hoes groeit 14 %; een kaart van 860 punten zou dan 120 punten het scherm uit lopen.
const double kTvKaartGroei = 1.03;

/// De glazen pil onder wat op een tv de selectie heeft en niet groeit (een link, een chip, een
/// knop): wit op 14 %, geen rand, geen gloed. Op licht zwart op 8 %.
Color get kTvSelectieGlas => Thema.licht ? const Color(0x14000000) : const Color(0x24FFFFFF);

/// Een tekstlink: een naam onder "Ook in", "Toon alles", "Meer lezen".
///
/// Op een tv zonder vak en zonder paars: met de selectie worden de letters wit, met een witte lijn
/// eronder, net als een gekozen regel van "In mijn bibliotheek" (Saber, 16-10-2026: "witte tekst,
/// onderstreept"). Het grijze vak dat hij hiervoor kreeg stond soms scheef over de letters. Elders
/// verandert er niets: daar zegt de muis waar je bent.
///
/// [bouw] krijgt mee of de link nu de selectie heeft; [tvLinkStijl] maakt daar de letters bij.
class TekstLink extends StatefulWidget {
  const TekstLink({
    super.key,
    required this.onPressed,
    required this.bouw,
    this.borderRadius = const BorderRadius.all(Radius.circular(4)),
    this.schuifInBeeld = true,
  });

  final VoidCallback? onPressed;
  final Widget Function(bool gekozen) bouw;
  final BorderRadius borderRadius;

  /// Zie [Pressable.schuifInBeeld].
  final bool schuifInBeeld;

  @override
  State<TekstLink> createState() => _TekstLinkState();
}

class _TekstLinkState extends State<TekstLink> {
  bool _gekozen = false;

  @override
  Widget build(BuildContext context) => Pressable(
        onPressed: widget.onPressed,
        borderRadius: widget.borderRadius,
        // Op een tv is de lijn onder de letters de selectie; elders de ring, zoals altijd.
        ringOnFocus: !isTv,
        // Een tekstlink en geen tegel: uitvergroot duwt hij tegen zijn buurman en valt de rand scheef
        // over de letters. Gezien op de Shield, 11-09-2026.
        scaleOnFocus: false,
        schuifInBeeld: widget.schuifInBeeld,
        onFocusChange: (heeft) {
          if (isTv && heeft != _gekozen && mounted) setState(() => _gekozen = heeft);
        },
        child: widget.bouw(isTv && _gekozen),
      );
}

/// De markering boven op een gekleurd vak in een `InkWell`.
///
/// Een `InkWell` tekent zijn selectie op het vel eronder. Heeft het kind een eigen kleur, dan ligt die er overheen, en op
/// een tv zag je niet waar je stond: een filter op "Online zoeken", een opengeklapt nummer (18-12-2026). Zet dit tussen
/// de `InkWell` en zijn gekleurde kind. [aan] uit als het kind nu geen kleur heeft: dan is de gewone markering te zien.
class TvMarkering extends StatelessWidget {
  const TvMarkering({super.key, this.hoek = 8, this.aan = true, required this.child});

  final double hoek;
  final bool aan;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!isTv) return child;
    final gekozen = aan && (Focus.maybeOf(context)?.hasPrimaryFocus ?? false);
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
          color: gekozen ? kTvSelectieGlas : Colors.transparent, borderRadius: BorderRadius.circular(hoek)),
      child: child,
    );
  }
}

/// De letters van een [TekstLink]: gekozen wit met een witte lijn eronder, anders [basis].
TextStyle tvLinkStijl(TextStyle basis, bool gekozen) => gekozen
    ? basis.copyWith(
        color: kTekst,
        decoration: TextDecoration.underline,
        decorationColor: kTekst,
        decorationThickness: 2,
      )
    : basis;

/// Hoeveel ruimte er op een tv boven de selectie blijft in een lijst die omhoog en omlaag schuift:
/// genoeg voor de kop van een rij ("Recent toegevoegd") met wat lucht. Zie [tvVastePlek].
const double kTvBovenruimte = 56;

/// Waar een lijst heen moet om een element op de vaste plek te zetten.
///
/// [onthul] is de stand waarbij het element precies tegen de voorrand staat, [voorrand] hoeveel
/// ruimte ervoor moet blijven; [min] en [max] zijn de grenzen van de lijst. Zuiver, voor de toets.
///
/// **Blijf bovenaan als het maar een stukje is** ([bovenaanTot]). Zou de lijst voor de vaste plek
/// maar een klein eind van het begin af hoeven, dan blijft hij aan het begin: anders knipt die
/// verschuiving de kop van de pagina doormidden. Op Start stond "Goedemorgen" zo half onder de balk
/// zodra de selectie op "Zeg wat je wil horen" kwam — 64 punten verschoven, en de kop is 70 hoog
/// (Shield, 17-10-2026). De selectie staat aan het begin toch ruim in beeld.
///
/// **Maar niet onder de onderrand ([onthulEinde]).** Op Albums (Shield, 18-10-2026) stond de eerste
/// rij onder de paginatitel en de kop "#", en bleef hij dus bovenaan — met de artiestnamen onder de
/// spelerbalk. [onthulEinde] is de stand waarbij de onderkant van het element precies tegen de
/// onderrand staat, [eindmarge] wat hij daaronder nog nodig heeft (zijn groei met de selectie). Dan
/// schuift de lijst net zo ver als nodig, nooit verder dan de vaste plek, en blijft de kop zoveel
/// mogelijk staan.
double vastePlekDoel({
  required double onthul,
  required double voorrand,
  required double min,
  required double max,
  double bovenaanTot = 0,
  double? onthulEinde,
  double eindmarge = 0,
}) {
  final naar = (onthul - voorrand).clamp(min, max).toDouble();
  if (naar - min > bovenaanTot) return naar;
  if (onthulEinde == null) return min;
  return (onthulEinde + eindmarge).clamp(min, naar).toDouble();
}

/// Hoe ver een staande lijst hoogstens van zijn begin af hoeft voor de vaste plek, en dan toch aan
/// het begin blijft — zie [vastePlekDoel]. Anderhalve [kTvBovenruimte]: de kop van Start (begroeting
/// en onderregel) en de kop van Tracks (titel, telling, knoppen) vallen erbinnen, de derde rij van een
/// lijst niet meer — die schuift gewoon naar zijn vaste plek.
const double kTvBovenaanTot = kTvBovenruimte * 1.5;

/// Brengt wat de selectie heeft naar zijn vaste plek, in elke lijst eromheen.
///
/// **Waarom (Saber, 16-10-2026).** Hij koos "selectie op een vaste plek", zoals Netflix en Apple TV:
/// de rij waar je op staat blijft bovenaan in beeld en de pagina schuift eronder door, en in een rij
/// blijft de gekozen hoes links staan terwijl de andere schuiven. Het was het midden
/// (`ensureVisible` met 0,5): dan dwaalde de selectie over het scherm, en op Tracks viel de vierde
/// rij half onder de spelerbalk.
///
/// In een liggende lijst komt het element waar de eerste staat als de lijst in rust is (de
/// binnenmarge van de lijst); in een staande lijst [kTvBovenruimte] onder de bovenrand, zodat de kop
/// van de rij erboven nog leesbaar is. Een lijst die niet verder kan, blijft staan.
///
/// **Een staande lijst die zelf niet schuift, telt niet mee** (17-12-2026). De platen van Favorieten zijn zo hoog als hun
/// inhoud en schuiven met de pagina mee. De pagina bracht dan de BOVENKANT van die lijst op de vaste plek in plaats van de
/// rij: vanaf de tweede rij stond de selectie onder de spelerbalk.
///
/// **In een [NestedScrollView] schuift er maar één.** De kop en de lijst eronder zijn daar samen één schuif: de lijst
/// schuiven neemt de kop mee weg. Schoof de kop daarna nog naar zijn eigen plek, dan sprong de lijst terug naar het begin
/// (de pagina van een verzameling, derde rij).
void tvVastePlek(BuildContext context, {Duration duur = const Duration(milliseconds: 220)}) {
  RenderObject? doel = context.findRenderObject();
  var lijst = Scrollable.maybeOf(context);
  // De overgeslagen lijst, om er het kijkvenster van de lijst erbuiten bij te vinden.
  RenderObject? overgeslagen;
  while (lijst != null && doel != null && doel.attached) {
    final pos = lijst.position;
    final buiten = Scrollable.maybeOf(lijst.context);
    if (buiten != null && _schuiftNiet(pos)) {
      overgeslagen = lijst.context.findRenderObject();
      lijst = buiten;
      continue;
    }
    final kopErboven = _kopErboven(lijst);
    final viewport = RenderAbstractViewport.maybeOf(overgeslagen ?? doel);
    overgeslagen = null;
    // De balk telt alleen voor de buitenste lijst, de pagina zelf. Een lijst ín de pagina (de albums
    // van "In mijn bibliotheek" op een tv) schuift tegelijk met de pagina, en waar die nu staat zegt
    // niets over waar hij zo meteen staat.
    final pagina = buiten == null;
    if (viewport != null && pos.hasContentDimensions) {
      final liggend = pos.axis == Axis.horizontal;
      final naar = vastePlekDoel(
        onthul: viewport.getOffsetToReveal(doel, 0).offset,
        onthulEinde: liggend ? null : viewport.getOffsetToReveal(doel, 1).offset,
        eindmarge: liggend ? 0 : _groeiOnder(doel),
        voorrand: liggend
            ? _binnenmarge(viewport)
            : kTvBovenruimte + (pagina ? _onderDeBalk(context, viewport) : 0),
        min: pos.minScrollExtent,
        max: pos.maxScrollExtent,
        bovenaanTot: liggend ? 0 : kTvBovenaanTot,
      );
      if (kopErboven != null && naar <= pos.minScrollExtent + .5) {
        // Bovenaan de lijst: de kop bepaalt waar hij staat, en die zet de lijst zelf op zijn begin.
      } else {
        if ((naar - pos.pixels).abs() > .5) pos.animateTo(naar, duration: duur, curve: Curves.easeOutCubic);
        if (kopErboven != null) return;
      }
    }
    doel = lijst.context.findRenderObject();
    lijst = buiten;
  }
}

/// Een staande lijst zo hoog als zijn inhoud: er valt niets te schuiven.
bool _schuiftNiet(ScrollPosition pos) =>
    pos.axis == Axis.vertical && pos.hasContentDimensions && pos.maxScrollExtent <= pos.minScrollExtent;

/// De schuif van de kop boven [lijst], als die twee samen in een [NestedScrollView] zitten.
ScrollPosition? _kopErboven(ScrollableState lijst) {
  if (lijst.position.axis != Axis.vertical) return null;
  final samen = lijst.context.findAncestorStateOfType<NestedScrollViewState>();
  if (samen == null || !samen.innerController.positions.contains(lijst.position)) return null;
  return samen.outerController.hasClients ? samen.outerController.position : null;
}

/// Het focusverzoek van een pijlstap op een tv: de selectie verhuist, en de lijst schuift ZACHT mee.
///
/// **Waarom (Saber, 18-10-2026: "bij het navigeren van links naar rechts springen de hoezen, is te
/// bruut").** Flutter schuift bij elke pijl eerst zelf: `ensureVisible` met duur nul, in één beeld.
/// Daarna schoof [Pressable] de lijst naar de vaste plek, in 220 ms. Op de Shield gefilmd (b12000):
/// een rij hoezen stond net te hoog voor het beeld, dus elke pijl naar rechts sprong de pagina 35
/// punten omhoog en gleed hij daarna terug. Een sprong en een terugweg voor een stap die niets hoefde.
///
/// Hier dus geen sprong. Een [Pressable] die zelf schuift ([Pressable.schuifInBeeld]) regelt het
/// helemaal; al het andere (een InkWell, een knop, een veld) brengt [tvInZicht] in beeld, in 220 ms. Na
/// het beeld: de selectie wordt pas in een microtaak doorgegeven, en pas dan weet een [Pressable] dat hij
/// hem heeft.
void tvFocusZonderSprong(
  FocusNode node, {
  ScrollPositionAlignmentPolicy? alignmentPolicy,
  double? alignment,
  Duration? duration,
  Curve? curve,
}) {
  node.requestFocus();
  final ctx = node.context;
  if (ctx == null) return;
  // Een beeld vragen: zonder zichtbare verandering komt er geen, en dan schoof de lijst nooit.
  WidgetsBinding.instance.ensureVisualUpdate();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!ctx.mounted || !node.hasPrimaryFocus) return;
    if (!schuiftZelf(ctx)) tvInZicht(ctx, duur: duration ?? const Duration(milliseconds: 220));
  });
}

/// Schuift elke lijst rond [context] net zo ver dat het element te zien is, en nooit achter het zwevende menu.
///
/// **Waarom (Shield, 18-12-2026).** Flutters `ensureVisible` brengt iets tot tegen de rand van zijn lijst, en bij een
/// pagina die onder het menu door loopt ligt die rand erachter. Op een albumpagina ging de selectie zo met omhoog van
/// "Lees meer" naar "Bronnen voor album": achter het menu, en de pagina bewoog niet.
///
/// Is het element al te zien, dan blijft alles staan. Ga je omhoog en past het ook met de pagina helemaal bovenaan, dan gaat
/// ze daarheen: een knop in de kop hoort bij de titel erboven.
void tvInZicht(BuildContext context, {Duration duur = const Duration(milliseconds: 220)}) {
  RenderObject? doel = context.findRenderObject();
  var lijst = Scrollable.maybeOf(context);
  RenderObject? overgeslagen;
  while (lijst != null && doel != null && doel.attached) {
    final pos = lijst.position;
    final buiten = Scrollable.maybeOf(lijst.context);
    if (buiten != null && _schuiftNiet(pos)) {
      overgeslagen = lijst.context.findRenderObject();
      lijst = buiten;
      continue;
    }
    final kopErboven = _kopErboven(lijst);
    final viewport = RenderAbstractViewport.maybeOf(overgeslagen ?? doel);
    overgeslagen = null;
    if (viewport != null && pos.hasContentDimensions && pos.hasPixels) {
      final balk = buiten == null && pos.axis == Axis.vertical ? _onderDeBalk(context, viewport) : 0.0;
      final naar = inZichtDoel(
        nu: pos.pixels,
        bovenrand: viewport.getOffsetToReveal(doel, 0).offset - balk,
        onderrand: viewport.getOffsetToReveal(doel, 1).offset,
        min: pos.minScrollExtent,
        max: pos.maxScrollExtent,
        helemaalTerug: pos.axis == Axis.vertical,
        lucht: balk > 0 ? kTvLucht : 0,
      );
      if (kopErboven != null && naar <= pos.minScrollExtent + .5) {
        // Bovenaan de lijst: de kop bepaalt waar hij staat (zie [tvVastePlek]).
      } else {
        if ((naar - pos.pixels).abs() > .5) pos.animateTo(naar, duration: duur, curve: Curves.easeOutCubic);
        if (kopErboven != null) return;
      }
    }
    doel = lijst.context.findRenderObject();
    lijst = buiten;
  }
}

/// Hoeveel lucht [tvInZicht] laat tussen het zwevende menu en het element.
const double kTvLucht = 16;

/// De stand waarin een element te zien is, zo dicht mogelijk bij [nu].
///
/// [bovenrand] is de stand waarbij het net onder de bovenrand (of het menu) staat, [onderrand] die waarbij het net boven
/// de onderrand staat: ertussen is het helemaal te zien. Is het hoger dan het beeld, dan telt de bovenkant.
@visibleForTesting
double inZichtDoel({
  required double nu,
  required double bovenrand,
  required double onderrand,
  required double min,
  required double max,
  bool helemaalTerug = false,
  double lucht = 0,
}) {
  if (nu <= bovenrand && nu >= onderrand) return nu;
  final omhoog = nu > bovenrand;
  final naar = (omhoog ? bovenrand - lucht : (onderrand > bovenrand ? bovenrand : onderrand)).clamp(min, max).toDouble();
  return omhoog && helemaalTerug && onderrand <= min ? min : naar;
}

/// De pagina waar [hier] in staat terug naar haar begin: wie met omhoog het menu bereikt, ziet de titel er weer bij, en
/// omlaag landt straks op de eerste rij en niet op een die nog half achter het menu zit.
void tvNaarBegin(FocusNode hier, {Duration duur = const Duration(milliseconds: 220)}) {
  final ctx = hier.context;
  if (ctx == null) return;
  for (var s = Scrollable.maybeOf(ctx); s != null; s = Scrollable.maybeOf(s.context)) {
    final pos = s.position;
    if (pos.axis != Axis.vertical || !pos.hasContentDimensions || !pos.hasPixels) continue;
    if (pos.pixels > pos.minScrollExtent + .5) {
      pos.animateTo(pos.minScrollExtent, duration: duur, curve: Curves.easeOutCubic);
    }
  }
}

/// Hoeveel van [n] er te zien is, van 0 (niets) tot 1: niet achter het zwevende menu, niet buiten zijn lijst of het scherm.
double tvDeelInBeeld(FocusNode n) {
  final ctx = n.context;
  final vak = n.rect;
  if (ctx == null || !ctx.mounted || vak.isEmpty) return 0;
  final scherm = View.of(ctx);
  var zicht = Offset.zero & (scherm.physicalSize / scherm.devicePixelRatio);
  for (var s = Scrollable.maybeOf(ctx); s != null; s = Scrollable.maybeOf(s.context)) {
    final ro = s.context.findRenderObject();
    if (ro is RenderBox && ro.hasSize) zicht = zicht.intersect(ro.localToGlobal(Offset.zero) & ro.size);
  }
  final balk = BalkRuimte.van(ctx);
  if (zicht.top < balk) zicht = Rect.fromLTRB(zicht.left, balk, zicht.right, zicht.bottom);
  final deel = vak.intersect(zicht);
  if (deel.width <= 0 || deel.height <= 0) return 0;
  // Iets dat hoger is dan het beeld, kan nooit helemaal te zien zijn.
  final hoogst = vak.height < zicht.height ? vak.height : zicht.height;
  return (deel.width / vak.width) * (deel.height / hoogst);
}

/// Is [n] van het scherm, maar staat hij in de pagina die je ziet? Dan is hij niet kwijt: de pagina schuift nog naar hem
/// toe, en een pijl brengt je gewoon verder.
///
/// **Waarom (Shield, 18-12-2026).** Snel omhoog drukken op Start, Tracks of een artiest sprong naar het menu, met de pagina
/// nog halverwege. De selectie loopt dan even voor de pagina uit, en het vangnet in de schil hield haar voor kwijt.
bool tvOnderweg(FocusNode n) {
  final ctx = n.context;
  if (ctx == null || !ctx.mounted || n is FocusScopeNode || nietOpgemaakt(n)) return false;
  if (ModalRoute.of(ctx)?.isCurrent == false) return false;
  return _staandVenster(n) != null;
}

/// De staande lijst waar [n] in staat (de binnenste), of null.
ScrollableState? _staandVenster(FocusNode n) {
  final ctx = n.context;
  if (ctx == null) return null;
  for (var s = Scrollable.maybeOf(ctx); s != null; s = Scrollable.maybeOf(s.context)) {
    if (s.position.axis == Axis.vertical) return s;
  }
  return null;
}

/// Hoe lang een scherm de tijd krijgt om zelf te zeggen waar de selectie begint ([TvSelectieWacht]): de overgang van een
/// venster duurt 150 tot 300 ms, en een `autofocus` komt daarin.
const Duration kTvSelectieNa = Duration(milliseconds: 350);

/// Op een tv: wat de selectie heeft is te zien, en er ís altijd een selectie.
///
/// **Waarom (Shield, 18-12-2026).** Twee dingen die elk scherm zelf goed moest doen en die daarom telkens ergens misgingen:
///  * een selectie die er zonder pijl komt (uit het menu de pagina in, na Terug) stond achter het zwevende menu;
///  * een venster dat openging (Instellingen, Speaker & Room) had nergens een selectie tot je een pijl drukte, en die
///    eerste pijl koos dan iets.
///
/// Dit kijkt mee bij elke wissel. Schuift de pagina al ([tvVastePlek]), dan wacht hij tot ze stilstaat en doet alleen iets
/// als het dan nog niet te zien is. Waar [kTvSelectieNa] later nog niets de selectie heeft, krijgt het eerste element haar;
/// een scherm met een eigen `autofocus` is dan al klaar. Buiten een tv is dit gewoon [child].
class TvSelectieWacht extends StatefulWidget {
  const TvSelectieWacht({super.key, required this.child});

  final Widget child;

  @override
  State<TvSelectieWacht> createState() => _TvSelectieWachtState();
}

class _TvSelectieWachtState extends State<TvSelectieWacht> {
  Timer? _leeg;

  @override
  void initState() {
    super.initState();
    if (isTv) FocusManager.instance.addListener(_opFocus);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_opFocus);
    _leeg?.cancel();
    super.dispose();
  }

  void _opFocus() {
    _leeg?.cancel();
    final hier = FocusManager.instance.primaryFocus;
    if (hier == null) return;
    if (hier is FocusScopeNode) {
      _leeg = Timer(kTvSelectieNa, () {
        if (mounted && hier.hasPrimaryFocus) _eersteIn(hier)?.requestFocus();
      });
      return;
    }
    _kijk(hier);
  }

  /// Na het beeld, en pas als de pagina stilstaat.
  void _kijk(FocusNode n) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = n.context;
      if (!mounted || !n.hasPrimaryFocus || ctx == null || !ctx.mounted) return;
      for (var s = Scrollable.maybeOf(ctx); s != null; s = Scrollable.maybeOf(s.context)) {
        if (s.position.isScrollingNotifier.value) {
          _kijk(n);
          return;
        }
      }
      if (_staandVenster(n) != null && tvDeelInBeeld(n) < .6) tvInZicht(ctx);
    });
  }

  /// Het eerste element dat te zien is, van boven naar beneden en van links naar rechts.
  ///
  /// Nooit een tekstveld: dat opent het toetsenbord zonder dat iemand erom vroeg. En Terug haalt je net uit zo'n veld
  /// ([TvTextFieldEscape]): zette dit je er weer in, dan ging het toetsenbord dicht en open en kwam je het zoekvenster nooit
  /// meer uit (Shield, 18-12-2026).
  FocusNode? _eersteIn(FocusScopeNode scope) {
    final te = [
      for (final n in scope.traversalDescendants)
        if (n is! FocusScopeNode &&
            n.canRequestFocus &&
            !TvTextFieldEscape.isTekstveld(n) &&
            !nietOpgemaakt(n) &&
            tvDeelInBeeld(n) > .6)
          n,
    ];
    if (te.isEmpty) return null;
    return te.reduce((a, b) {
      if ((a.rect.center.dy - b.rect.center.dy).abs() > 24) return a.rect.center.dy < b.rect.center.dy ? a : b;
      return a.rect.left <= b.rect.left ? a : b;
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Brengt de [Pressable] rond [ctx] zichzelf in beeld? Alleen als HIJ de selectie heeft: een knop
/// ín een tegel die zelf niet geselecteerd is, schuift niets.
@visibleForTesting
bool schuiftZelf(BuildContext ctx) {
  final p = ctx.findAncestorStateOfType<_PressableState>();
  return p != null && p._focused && p.widget.schuifInBeeld;
}

/// Hoeveel een element met de selectie onder zijn eigen onderkant uitgroeit: de helft van wat
/// [tileFocusScale] erbij doet (hij groeit om het midden), plus wat lucht voor de schaduw.
double _groeiOnder(RenderObject doel) =>
    doel is RenderBox && doel.hasSize ? doel.size.height * (tileFocusScale - 1) / 2 + 8 : 0;

/// [tvVastePlek] voor iets dat geen [Pressable] is (een InkWell, een rij met een eigen achtergrond):
/// `onFocusChange: tvVolgFocus(context)`, met de context van het element zelf of van een Builder er
/// net boven. Alleen op een tv, en na het beeld alleen als de selectie er nog binnen staat.
ValueChanged<bool> tvVolgFocus(BuildContext context) => (heeft) {
      if (!isTv || !heeft) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        final hier = FocusManager.instance.primaryFocus?.context;
        if (hier == null) return;
        var binnen = identical(hier, context);
        if (!binnen) {
          hier.visitAncestorElements((e) {
            if (identical(e, context)) binnen = true;
            return !binnen;
          });
        }
        if (binnen) tvVastePlek(context);
      });
    };

/// Op tv verzetten alleen ← en → een schuif; ↑ en ↓ gaan naar wat erboven of eronder staat (Saber, 24-10-2026:
/// "geraak ik er niet meer uit om dat up en down ook de schuiver verzet … enkel links en rechts"). Flutter's
/// [Slider] laat ↑/↓ zelf los in [NavigationMode.directional]; dat zetten we alleen rond de schuif, want
/// app-breed maakt die stand ook uitgeschakelde knoppen kiesbaar.
Widget schuifOpTv(BuildContext context, Widget schuif) => isTv
    ? MediaQuery(data: MediaQuery.of(context).copyWith(navigationMode: NavigationMode.directional), child: schuif)
    : schuif;

/// Na hoe lang ingedrukt houden een pijl gaat spoelen in plaats van een nummer verder te gaan.
const kSpoelNa = Duration(milliseconds: 350);

/// Hoe vaak er gespoeld wordt zolang je hem vasthoudt. Een afstandsbediening herhaalt een toets
/// twintig keer per seconde; zoveel sprongen naar de pc zou de stroom laten haperen.
const kSpoelTussen = Duration(milliseconds: 250);

/// Na hoeveel sprongen spoelen uit zichzelf ophoudt (30 seconden vasthouden).
const kSpoelHoogstens = 120;

/// Hoeveel seconden één sprong is, na zo lang vasthouden: eerst fijn, dan steeds sneller.
int spoelStap(Duration ingedrukt) => ingedrukt < const Duration(seconds: 2)
    ? 5
    : ingedrukt < const Duration(seconds: 5)
        ? 10
        : 20;

/// Links en rechts op de hoes van Nu speelt op een tv: even tikken = vorige of volgende, ingedrukt
/// houden = spoelen (Saber, 16-10-2026: "die vooruit en achteruitspoelen knoppen mogen weg, is te
/// druk, ik wil dit doen met de afstandsbediening door blijven drukken").
///
/// Het nummer wisselt daarom bij het LOSLATEN en niet meer bij het neerdrukken: pas dan weet je dat
/// het geen vasthouden was.
///
/// **Op een eigen klok, niet op de herhaling van de toets.** Eerst spoelde hij bij elke herhaling die
/// de afstandsbediening stuurt. Een ingedrukte toets via adb stuurt alleen neer en los, zonder
/// herhalingen, en dan sprong hij op de Shield naar het volgende nummer in plaats van te spoelen. Nu
/// loopt er een klok zolang de toets neer is; herhalingen tellen niet. Na [kSpoelHoogstens] sprongen
/// houdt hij uit zichzelf op, voor het geval het loslaten nooit aankomt.
class SpoelPijlen {
  SpoelPijlen({required this.vorige, required this.volgende, required this.spoel});

  final VoidCallback vorige, volgende;

  /// Spoel zoveel seconden (negatief = terug).
  final void Function(int seconden) spoel;

  LogicalKeyboardKey? _neer;
  Timer? _wacht, _herhaal;
  int _sprongen = 0;

  KeyEventResult opToets(KeyEvent e) {
    final k = e.logicalKey;
    if (k != LogicalKeyboardKey.arrowLeft && k != LogicalKeyboardKey.arrowRight) return KeyEventResult.ignored;
    final vooruit = k == LogicalKeyboardKey.arrowRight;
    if (e is KeyDownEvent) {
      vergeet();
      _neer = k;
      _wacht = Timer(kSpoelNa, () {
        _spring(vooruit);
        _herhaal = Timer.periodic(kSpoelTussen, (_) => _spring(vooruit));
      });
      return KeyEventResult.handled;
    }
    if (_neer != k) return KeyEventResult.ignored;
    if (e is KeyRepeatEvent) return KeyEventResult.handled;
    if (e is KeyUpEvent) {
      final gespoeld = _sprongen > 0;
      vergeet();
      if (!gespoeld) (vooruit ? volgende : vorige)();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _spring(bool vooruit) {
    if (_sprongen >= kSpoelHoogstens) return vergeet();
    final ingedrukt = kSpoelNa + kSpoelTussen * _sprongen;
    _sprongen++;
    final stap = spoelStap(ingedrukt);
    spoel(vooruit ? stap : -stap);
  }

  /// Een toets die nog neer was, telt niet meer (de selectie ging van de hoes af, of het scherm sluit).
  void vergeet() {
    _wacht?.cancel();
    _herhaal?.cancel();
    _wacht = _herhaal = null;
    _neer = null;
    _sprongen = 0;
  }
}

/// De OK-toets: van een afstandsbediening ([LogicalKeyboardKey.select]), een spelcomputer of een toetsenbord.
final kOkToetsen = <LogicalKeyboardKey>{
  LogicalKeyboardKey.select,
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.gameButtonA,
};

/// Hoe kort twee keer OK na elkaar moet zijn om samen een dubbele druk te zijn, van neerslag tot neerslag.
const kDubbelOk = Duration(milliseconds: 400);

/// Twee keer OK vlak na elkaar herkennen (Saber, 25-10-2026: "als ik 2 maal op ok knop druk op de afstandsbediening dat
/// ik van gelijk waar, direct naar de now playing venster spring"). Op de neerslag: lang OK geeft één neerslag en daarna
/// herhalingen, en telt dus niet mee.
class DubbelOk {
  Duration? _vorige;

  /// Een neerslag van OK op [tijd] (de tijd van de toets). True als dit de tweede van twee is; de volgende telt dan weer
  /// als eerste.
  bool neer(Duration tijd) {
    final v = _vorige;
    if (v != null && tijd >= v && tijd - v <= kDubbelOk) {
      _vorige = null;
      return true;
    }
    _vorige = tijd;
    return false;
  }

  /// Een andere toets ertussen: dan hoort de volgende OK niet meer bij de vorige.
  void anders() => _vorige = null;
}

/// Eén stap met een pijl, maar alleen naar iets dat werkelijk een plek op de pagina heeft.
///
/// **Waarom niet gewoon `focusInDirection`.** Gemeten op de Shield (17-10-2026, meetversie b11975):
/// alles in een sliver die verder dan het voorraadstuk onder (of boven) het beeld ligt, wordt niet
/// opgemaakt — maar een `SliverToBoxAdapter` bouwt zijn kind wél, en die knop bestaat dus, met als
/// plek de ONDERRAND van het beeld. Op de artiestpagina stonden zo "Toon alle 29", de albums en heel
/// "Klinkt als" op y = 436, vlak onder Radio; de eerste plaat van "In mijn bibliotheek" echt op 444.
/// Op het midden gemeten lag "Toon alle 29" vijf punten dichterbij, en omlaag sprong daarheen.
///
/// Zulke knoppen tellen voor deze ene stap niet mee (even `skipTraversal`, daarna meteen terug). Wie
/// echt dichtbij ligt, staat binnen het voorraadstuk en heeft zijn ware plek; verder dan dat ga je
/// met een pijl nooit in één stap.
///
/// Links en rechts blijven bovendien in de rij ([_naast]). Staat er niets meer naast je, dan neemt Flutter het
/// dichtstbijzijnde erboven of eronder: rechts voorbij de laatste artiest landde op de Shield (18-12-2026) op een genre
/// boven beeld, en OK filterde dan zonder dat je het zag.
bool tvPijlStap(FocusNode hier, TraversalDirection richting) {
  // Een andere pijl dan waar nog stappen op wachten ([tvSchuifVerder]): die horen bij waar je net wegging. Rechts aan het
  // eind van een rij en dan omlaag zette de wachtende stap in de rij eronder, en je stond op de tweede hoes (18-12-2026).
  if (_verderStappen > 0 && richting != _verderRichting) _verderStappen = 0;
  final opzij = richting == TraversalDirection.left || richting == TraversalDirection.right;
  final weg = <FocusNode>[
    for (final n in hier.nearestScope?.traversalDescendants ?? const <FocusNode>[])
      if (!identical(n, hier) && (nietOpgemaakt(n) || (opzij && n is! FocusScopeNode && !_naast(hier, n)))) n,
  ];
  for (final n in weg) {
    n.skipTraversal = true;
  }
  try {
    if (!hier.focusInDirection(richting)) {
      final knop = richting == TraversalDirection.right ? _eersteInDeRegel(hier) : null;
      knop?.requestFocus();
      return knop != null;
    }
    (_overgeslagenRij(hier, richting) ?? _ingangVanRaster(hier, richting) ?? _regelVanKnop(hier, richting))
        ?.requestFocus();
    return true;
  } finally {
    for (final n in weg) {
      n.skipTraversal = false;
    }
  }
}

/// Staat [n] op dezelfde hoogte als [hier]? Of in een kolom ernaast: een lijst naast je is met rechts te bereiken, ook als
/// wat erin staat hoger of lager begint.
bool _naast(FocusNode hier, FocusNode n) {
  final a = hier.rect, b = n.rect;
  if (_zelfdeHoogte(a, b)) return true;
  final lijstA = _staandVenster(hier), lijstB = _staandVenster(n);
  if (identical(lijstA, lijstB)) return false;
  final vakA = _vak(lijstA) ?? a, vakB = _vak(lijstB) ?? b;
  return _zelfdeHoogte(vakA, vakB) && (vakA.right <= vakB.left + 1 || vakB.right <= vakA.left + 1);
}

/// Minstens een kwart van de laagste van de twee: twee rijen die elkaar net raken, tellen niet.
bool _zelfdeHoogte(Rect a, Rect b) {
  final samen = (a.bottom < b.bottom ? a.bottom : b.bottom) - (a.top > b.top ? a.top : b.top);
  return samen > (a.height < b.height ? a.height : b.height) / 4;
}

Rect? _vak(ScrollableState? lijst) {
  final ro = lijst?.context.findRenderObject();
  return ro is RenderBox && ro.hasSize ? ro.localToGlobal(Offset.zero) & ro.size : null;
}

/// De rijen die nu op het scherm staan (`TvRij`, ui/tv_rij.dart), voor [_overgeslagenRij].
final Set<FocusNode> tvRijen = {};

/// Iets in de rij die een stap omhoog of omlaag oversloeg, of null.
///
/// Flutter zoekt eerst recht onder je, hoe ver ook. In een verzameling sprong omlaag van het vakje "Artiesten" zo over de
/// stijlen ("Alles", "Frans 15", links) naar de derde artiest, en omhoog kwam je er ook niet (17-12-2026). Een rij die
/// helemaal tussen hier en de landing ligt, gaat voor; welke plek in die rij het wordt, zegt de rij zelf.
FocusNode? _overgeslagenRij(FocusNode hier, TraversalDirection richting) {
  if (richting != TraversalDirection.down && richting != TraversalDirection.up) return null;
  final scope = hier.nearestScope;
  final doel = scope?.focusedChild;
  if (scope == null || doel == null || doel is FocusScopeNode || identical(doel, hier)) return null;
  final omlaag = richting == TraversalDirection.down;
  final boven = omlaag ? hier.rect.bottom : doel.rect.bottom;
  final onder = omlaag ? doel.rect.top : hier.rect.top;
  FocusNode? beste;
  for (final r in tvRijen) {
    if (r.context == null || !r.ancestors.contains(scope)) continue;
    if (hier.ancestors.contains(r) || doel.ancestors.contains(r) || nietOpgemaakt(r)) continue;
    final vak = r.rect;
    if (vak.height <= 0 || vak.top < boven - 1 || vak.bottom > onder + 1) continue;
    if (beste == null || (omlaag ? vak.top < beste.rect.top : vak.bottom > beste.rect.bottom)) {
      if (r.traversalDescendants.any((n) => n is! FocusScopeNode && n.canRequestFocus)) beste = r;
    }
  }
  return beste?.traversalDescendants.firstWhere((n) => n is! FocusScopeNode && n.canRequestFocus);
}

RenderSliverGrid? _rasterVan(FocusNode n) => n.context?.findAncestorRenderObjectOfType<RenderSliverGrid>();

/// Waar je in een raster het laatst stond toen je eruit ging.
final Expando<FocusNode> _laatsteInRaster = Expando();

/// Waar een stap omlaag een raster tegels binnenkomt, als dat ergens anders is dan waar Flutter landt: waar je er het
/// laatst stond, en de eerste keer op de eerste tegel. Dezelfde regel als voor een liggende rij (`TvRij`).
///
/// Van "Nieuwe verzameling", in het midden, kwam je op de DERDE verzameling, en zo stond het bij elk raster onder een
/// knop (17-12-2026, zelfde klacht van Saber als bij Albums). Binnen een raster, en van het ene raster naar het volgende,
/// blijf je in je kolom.
FocusNode? _ingangVanRaster(FocusNode hier, TraversalDirection richting) {
  if (richting != TraversalDirection.down && richting != TraversalDirection.up) return null;
  final scope = hier.nearestScope;
  final doel = scope?.focusedChild;
  if (scope == null || doel == null || doel is FocusScopeNode || identical(doel, hier)) return null;
  final van = _rasterVan(hier);
  final raster = _rasterVan(doel);
  if (identical(van, raster)) return null;
  if (van != null) {
    _laatsteInRaster[van] = hier;
    return null;
  }
  // In een [TvRij] zegt de rij het zelf.
  if (raster == null || doel.ancestors.any(tvRijen.contains)) return null;
  final erin = [
    for (final n in scope.traversalDescendants)
      if (n is! FocusScopeNode && n.canRequestFocus && identical(_rasterVan(n), raster)) n,
  ];
  final laatst = _laatsteInRaster[raster];
  if (laatst != null && erin.contains(laatst)) return laatst;
  if (richting == TraversalDirection.up) return null;
  final rand = hier.rect.bottom - 1;
  return erin.where((n) => n.rect.top >= rand).fold<FocusNode?>(null, (beste, n) {
    if (beste == null) return n;
    final hoger = n.rect.top - beste.rect.top;
    return hoger < -1 || (hoger <= 1 && n.rect.left < beste.rect.left) ? n : beste;
  });
}

/// De knoppen in een regel die zelf ook te kiezen is (een nummer van een online album: OK toont de bronnen, en erin staan
/// voorproef, speel en download), van links naar rechts. Een tegel met een knop erop is geen regel.
List<FocusNode> _knoppenInRegel(FocusNode regel) {
  if (regel is FocusScopeNode || !regel.canRequestFocus || regel.rect.width < regel.rect.height * 4) return const [];
  return [
    for (final n in regel.traversalDescendants)
      if (n is! FocusScopeNode && n.canRequestFocus) n,
  ]..sort((a, b) => a.rect.left.compareTo(b.rect.left));
}

/// De regel zelf, als een stap omhoog of omlaag op een knop ERIN landde, of null.
///
/// Van "Shuffle alles" op Favorieten kwam je met omlaag op het hartje van het eerste nummer, want dat staat er recht
/// onder: één OK te veel, en het was geen favoriet meer (Shield, 18-12-2026). Wie al op zo'n knop staat, blijft in zijn
/// kolom: van hartje naar hartje.
FocusNode? _regelVanKnop(FocusNode hier, TraversalDirection richting) {
  if (richting != TraversalDirection.down && richting != TraversalDirection.up) return null;
  final doel = hier.nearestScope?.focusedChild;
  if (doel == null || doel is FocusScopeNode || identical(doel, hier)) return null;
  final regel = _regelOm(doel);
  return regel == null || identical(regel, hier) || _regelOm(hier) != null ? null : regel;
}

/// De kiesbare regel waar knop [n] in staat ([_knoppenInRegel]), of null.
FocusNode? _regelOm(FocusNode n) {
  for (final a in n.ancestors) {
    if (a is FocusScopeNode) return null;
    if (a.canRequestFocus && !a.skipTraversal && _knoppenInRegel(a).contains(n)) return a;
  }
  return null;
}

/// Links en rechts op een tv, over de hele app heen, dus ook in een venster: in de rij ([_naast]), een regel met knoppen in
/// ([_eersteInDeRegel]), en in een rij die nog gebouwd wordt telt elke druk ([tvSchuifVerder]). Is er niets meer naast je,
/// dan blijft de selectie staan.
///
/// Niet in een tekstveld (daar verzetten ze de cursor), en niet zolang nog niets de selectie heeft: dan kiest Flutter.
/// Wat zelf iets met links en rechts doet (een schuif, de hoes op Nu speelt) krijgt de toets eerder.
KeyEventResult tvOpzij(KeyEvent e) {
  final richting = switch (e.logicalKey) {
    LogicalKeyboardKey.arrowLeft => TraversalDirection.left,
    LogicalKeyboardKey.arrowRight => TraversalDirection.right,
    _ => null,
  };
  final hier = FocusManager.instance.primaryFocus;
  if (!isTv || e is KeyUpEvent || richting == null || hier == null || hier is FocusScopeNode) {
    return KeyEventResult.ignored;
  }
  if (TvTextFieldEscape.editingText()) return KeyEventResult.ignored;
  if (!tvPijlStap(hier, richting)) tvSchuifVerder(hier, richting);
  return KeyEventResult.handled;
}

/// Rechts op een regel waar niets meer naast staat: de eerste knop erin. Flutter zoekt alleen voorbij de rechterrand, en
/// die van de regel is de rand van het scherm: aan downloaden kwam je zo niet (17-12-2026).
FocusNode? _eersteInDeRegel(FocusNode hier) => _knoppenInRegel(hier).firstOrNull;

/// Hoeveel een lijst nog minstens verder moet kunnen voor [tvSchuifVerder] schuift. Een rij die
/// dichterbij ligt, valt binnen het voorraadstuk van de lijst (250 punten) en is dus al opgemaakt: vond
/// de pijl hem niet, dan is hij er niet. Daaronder (de kop "Albums" boven de eerste rij, de lucht onder
/// de laatste) gaat de pijl gewoon door naar de bovenbalk of de spelerbalk.
const double kTvVerderVanaf = 160;

/// Een pijl omhoog of omlaag die in de pagina niets meer vond, terwijl de pagina nog verder kan.
///
/// **Waarom (Shield, 19-10-2026).** Vijf keer snel omlaag in Albums, of de toets vasthouden: de focus
/// stond na één stap in de spelerbalk ("Kelis"), en de pagina was niet verschoven. Een rij buiten
/// beeld wordt pas gebouwd als hij binnen het voorraadstuk valt; de lijst schuift 220 ms na een stap
/// mee, en een tweede pijl die eerder komt, vindt onder zich nog geen rij — alleen de spelerbalk. Ook
/// op Start, na twee rijen.
///
/// Dan wacht de stap tot die rij er is, en wordt hij daarna alsnog gezet ([tvPijlStap]). Pas als de
/// pagina aan zijn eind is, mag de pijl eruit. Geeft true als de pijl hiermee is afgehandeld.
///
/// **Elke pijl telt.** Een pijl die binnenkomt terwijl er al stappen wachten, wacht mee. Ze worden beeld
/// voor beeld gezet zodra de volgende rij bestaat: na elke stap schuift er iets (de rij naar zijn vaste
/// plek, of het focusverzoek met `ensureVisible`), en daarmee komt de rij eronder binnen het
/// voorraadstuk. Zonder dit leverden tien snelle pijlen op de Shield twee rijen op (19-10-2026,
/// proef b12070).
///
/// Opzij net zo, in de rij waar je staat: daar zocht de pijl anders iets naast een hoes die nog niet gebouwd was.
bool tvSchuifVerder(FocusNode hier, TraversalDirection richting) {
  final ctx = hier.context;
  if (ctx == null) return false;
  final staand = richting == TraversalDirection.down || richting == TraversalDirection.up;
  // Omlaag de buitenste staande lijst: de pagina. Opzij de binnenste liggende: de rij waar je in staat.
  ScrollableState? pagina;
  for (var s = Scrollable.maybeOf(ctx); s != null; s = Scrollable.maybeOf(s.context)) {
    if (s.position.axis == (staand ? Axis.vertical : Axis.horizontal) && (staand || pagina == null)) pagina = s;
  }
  var pos = pagina?.position;
  if (pos == null || !pos.hasContentDimensions || !pos.hasPixels) return false;
  final omlaag = richting == TraversalDirection.down || richting == TraversalDirection.right;
  // Onder een meeschuivende kop ([NestedScrollView]) is de kop de buitenste, en die is al weg zodra je in de lijst staat.
  // Hoe ver de pagina nog kan, zegt dan de lijst.
  for (var s = staand ? Scrollable.maybeOf(ctx) : null; s != null; s = Scrollable.maybeOf(s.context)) {
    if (_kopErboven(s) != null && _nogRuimte(s.position, omlaag) > 0) pos = s.position;
  }
  final bezig = _verderStappen > 0 && _verderRichting == richting && identical(_verderPos, pos);
  // Aan het eind en stil: dan komt er niets meer, ook niet voor stappen die nog wachtten. Zonder die laatste voorwaarde
  // hield snel doordrukken zichzelf vast: elke pijl gaf het wachten een nieuwe seconde, en de spelerbalk kwam nooit
  // (17-12-2026).
  final stil = !pos!.isScrollingNotifier.value;
  if (_nogRuimte(pos, omlaag) <= kTvVerderVanaf && (!bezig || stil)) {
    _verderStappen = 0;
    return false;
  }
  _verderPos = pos;
  _verderRichting = richting;
  _verderBeelden = 0;
  _verderStappen = bezig ? _verderStappen + 1 : 1;
  // Staat de pagina stil, dan komt er vanzelf niets bij: zelf een stuk verder. Onder het laatste album van een artiest
  // staat nog tekst ("Vinyl & LP"), zonder iets om op te staan; omlaag deed daar niets, en de spelerbalk was ook niet te
  // bereiken (17-12-2026). Nu schuift de pagina door, en aan het eind ervan gaat de pijl naar de balk.
  if (stil) {
    final stuk = pos.viewportDimension * .6;
    pos.animateTo((pos.pixels + (omlaag ? stuk : -stuk)).clamp(pos.minScrollExtent, pos.maxScrollExtent).toDouble(),
        duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
  }
  if (!bezig) _volgendeStap(richting, ++_verderBeurt);
  return true;
}

double _nogRuimte(ScrollPosition pos, bool omlaag) =>
    omlaag ? pos.maxScrollExtent - pos.pixels : pos.pixels - pos.minScrollExtent;

/// Na het volgende beeld: een wachtende stap zetten als de rij er is, anders nog een beeld wachten.
void _volgendeStap(TraversalDirection richting, int beurt) {
  WidgetsBinding.instance.ensureVisualUpdate();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_verderStappen <= 0 || beurt != _verderBeurt) return;
    final nu = FocusManager.instance.primaryFocus;
    if (nu != null && tvPijlStap(nu, richting)) {
      _verderStappen--;
      _verderBeelden = 0;
    } else if (++_verderBeelden > kTvVerderGeduld) {
      _verderStappen = 0;
      return;
    }
    if (_verderStappen > 0) _volgendeStap(richting, beurt);
  });
}

/// Hoeveel beelden een wachtende stap op zijn rij wacht voor hij vervalt (een seconde op 60 Hz).
const int kTvVerderGeduld = 60;

/// De pagina waar stappen op wachten, in welke richting, hoeveel, en hoe lang al. [_verderBeurt] telt de keren dat het
/// wachten opnieuw begon: de vorige keer mag dan geen stap meer zetten.
ScrollPosition? _verderPos;
TraversalDirection? _verderRichting;
int _verderBeurt = 0;
int _verderStappen = 0;
int _verderBeelden = 0;

/// Staat [n] in een sliver die in deze opmaak niet aan de beurt kwam (buiten beeld én buiten het
/// voorraadstuk)? Dan is zijn plek op het scherm verzonnen: zie [tvPijlStap].
@visibleForTesting
bool nietOpgemaakt(FocusNode n) {
  RenderObject? r = n.context?.findRenderObject();
  while (r != null) {
    if (r is RenderSliver) {
      final g = r.geometry;
      if (g == null || (g.cacheExtent <= 0 && g.paintExtent <= 0)) return true;
    }
    r = r.parent;
  }
  return false;
}

/// Hoeveel ruimte er in de staande lijst rond [context] boven de selectie blijft: [kTvBovenruimte],
/// plus wat er van die lijst achter de zwevende balk ligt. Voor wie zelf zijn lijst laat schuiven, zoals
/// "In mijn bibliotheek" op de artiestpagina.
double tvBovenruimteIn(BuildContext context) {
  final ro = context.findRenderObject();
  final vp = ro == null ? null : RenderAbstractViewport.maybeOf(ro);
  return kTvBovenruimte + (vp == null ? 0 : _onderDeBalk(context, vp));
}

/// Hoeveel van een staande lijst achter de zwevende balk ligt.
///
/// Op een pagina die onder de balk door tekent (de artiestpagina, sinds de balk ook op een tv zweeft)
/// begint de lijst bovenaan het venster. Zonder dit kwam de vaste plek van de selectie 56 punten onder
/// de bovenrand — achter de capsule. Elke andere pagina begint al onder de balk, en daar is dit nul.
double _onderDeBalk(BuildContext context, RenderAbstractViewport viewport) {
  final ruimte = BalkRuimte.van(context);
  if (ruimte <= 0 || viewport is! RenderBox) return 0;
  final vak = viewport as RenderBox;
  if (!vak.hasSize) return 0;
  final boven = vak.localToGlobal(Offset.zero).dy;
  return boven >= ruimte ? 0 : ruimte - boven;
}

/// De marge aan het begin van een lijst (`ListView(padding: …)` wordt een [RenderSliverPadding]).
double _binnenmarge(RenderAbstractViewport viewport) {
  if (viewport is RenderViewportBase) {
    final eerste = viewport.firstChild;
    if (eerste is RenderSliverPadding) {
      final p = eerste.resolvedPadding;
      if (p != null) return viewport.axis == Axis.horizontal ? p.left : p.top;
    }
  }
  return 0;
}

/// De kleur van een pictogramknop met een eigen vaste kleur, die op een tv paars wordt als hij de
/// selectie heeft (Saber, 16-10-2026: "paars gekleurde tekst, geen rand, glass look").
///
/// Nodig omdat `IconButton(color: …)` een vaste kleur is voor élke stand: de themaregel die een
/// geselecteerde knop paars maakt, komt daar nooit doorheen. Een `style` gaat wél boven `color`.
ButtonStyle tvIcoonStijl(Color kleur, {bool opWit = false}) => ButtonStyle(
      foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled)
          ? null
          : (isTv && s.contains(WidgetState.focused) ? (opWit ? kAccent : kPaarsOpGlas) : kleur)),
    );

/// What counts as "press this".
///
/// Flutter maps Enter and Space by default. A remote sends neither: the OK button is
/// [LogicalKeyboardKey.select], and a game controller sends `gameButtonA`. Without these the
/// highlight moves perfectly and pressing OK does nothing, which is the worst of both worlds.
const Map<ShortcutActivator, Intent> _activateShortcuts = <ShortcutActivator, Intent>{
  SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
};

/// BACK leaves the text field first, and only then the screen.
///
/// A television has no Escape key and no way to tap somewhere else, and a focused text field claims
/// all four arrows: `DirectionalFocusAction.forTextField` deliberately ignores directional intents
/// so that the arrows can move the caret. So once the highlight is inside a field, BACK is the only
/// key left — and BACK popped the whole route. Type a TorBox key into Settings, press BACK to get
/// out of the field, and the dialog closes with the key unsaved. The app never called `unfocus()`
/// anywhere, so there was no way out that kept your typing.
///
/// One listener at the root rather than a PopScope in every dialog: this is a property of the
/// remote, not of any one screen. Off a television it does nothing at all — there Escape and the
/// pointer both already work, and swallowing a back gesture would be wrong.
class TvTextFieldEscape extends StatefulWidget {
  const TvTextFieldEscape({super.key, required this.child});

  final Widget child;

  /// True when the highlight is inside something that edits text.
  ///
  /// Asked of the focused node's own context rather than of a flag, because `SelectableText` builds
  /// an `EditableText` too — and that one is the worse trap of the two: it takes the arrows without
  /// even opening a keyboard to explain why nothing moves.
  static bool editingText() => isTekstveld(FocusManager.instance.primaryFocus);

  /// Is [n] de plek waar je typt?
  static bool isTekstveld(FocusNode? n) {
    final ctx = n?.context;
    return ctx != null && ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  @override
  State<TvTextFieldEscape> createState() => _TvTextFieldEscapeState();
}

/// Not [BackButtonListener], which needs a [Router] ancestor — this app is built on `MaterialApp`
/// with a `home:` and a plain [Navigator], so that widget throws here. A binding observer is the
/// mechanism that matches: [WidgetsBinding.handlePopRoute] walks its observers in reverse
/// registration order, and this one registers inside the app, hence after `WidgetsApp`'s — so it is
/// asked first and can decline by returning false.
class _TvTextFieldEscapeState extends State<TvTextFieldEscape> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    if (isTv) WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    if (isTv) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Future<bool> didPopRoute() async {
    if (!isTv || !TvTextFieldEscape.editingText()) return false;
    FocusManager.instance.primaryFocus?.unfocus();
    return true;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
