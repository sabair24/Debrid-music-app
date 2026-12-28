"""Schrijft de layouts, iconen en vormen van de muziekwidgets (Saber, 28-12-2026).

De maten zijn die van de voorbeelden die Saber goedkeurde, in dp, op een vak van 344x176 (4x2), 344x372 (4x4),
166x176 (2x2) en 344x84 (4x1). Kotlin (widget/WidgetTekenaar.kt) schaalt ze naar de echte maat; daarom krijgt elk
element een id. Iets verschuiven: hier het getal wijzigen, dan `python gereedschap/widget_lagen.py` in `desktop/android`.
"""
import math
import pathlib

RES = pathlib.Path(__file__).resolve().parent.parent / 'app/src/main/res'
KOP = '<?xml version="1.0" encoding="utf-8"?>\n<!-- Gemaakt door android/gereedschap/widget_lagen.py: daar wijzigen. -->\n'
NS = 'xmlns:android="http://schemas.android.com/apk/res/android"'
_naam, _teller = '', 0


def schrijf(pad, tekst):
    f = RES / pad
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(KOP + tekst.strip() + '\n', encoding='utf-8', newline='\n')


def dp(x):
    return ('%.1f' % x).rstrip('0').rstrip('.') + 'dp'


def el(soort, kids='', id=None, w=None, h=None, l=None, t=None, r=None, b=None, midden='', gewicht=False, **x):
    """Een element. [l] en [r] samen: zo breed als het vak. [midden]: 'h', 'v' of 'hv'."""
    global _teller
    if id is None:
        _teller += 1
        id = f'{_naam}_{_teller}'
    a = {'id': id if id.startswith('@') else '@+id/' + id}
    rek_h, rek_v = l is not None and r is not None, t is not None and b is not None
    a['layout_width'] = '0dp' if gewicht else 'match_parent' if rek_h or w is None else dp(w) if w != 'om' else 'wrap_content'
    a['layout_height'] = 'match_parent' if rek_v or h is None else dp(h) if h != 'om' else 'wrap_content'
    if gewicht:
        a['layout_weight'] = '1'
    g = ['center_horizontal' if 'h' in midden else 'right' if r is not None and l is None else 'left',
         'center_vertical' if 'v' in midden else 'bottom' if b is not None and t is None else 'top']
    if not gewicht and (l, t, r, b) != (None,) * 4 or midden:
        a['layout_gravity'] = '|'.join(g)
    for k, v in (('Left', l), ('Top', t), ('Right', r), ('Bottom', b)):
        if v:
            a['layout_margin' + k] = dp(v)
    a.update({k: str(v) for k, v in x.items() if v is not None})
    s = ' '.join(f'android:{k}="{v}"' for k, v in a.items())
    return f'<{soort} {s}>{kids}</{soort}>' if kids else f'<{soort} {s}/>'


def beeld(id=None, src=None, **p):
    p.setdefault('scaleType', 'fitCenter')
    return el('ImageView', id=id, src=src and '@drawable/' + src, **p)


TIP = dict(vo='Vorige', na='Volgende', sh='Shuffle', rp='Herhalen', vm='Zachter', vp='Harder', ht='Hartje',
           zn='Speaker kiezen', ra='Radio van dit nummer', op='App openen', pp='Afspelen of pauze', ld='Shuffle alles',
           vd='Verder')
ICOON = dict(vo='w_vorige', na='w_volgende', sh='w_shuffle', rp='w_herhaal', vm='w_min', vp='w_plus', ht='w_hart',
             zn='w_zone', ra='w_radio', op='w_open', pp='w_speel', ld='w_shuffle', vd='w_speel')
DRUK = dict(stateListAnimator='@animator/w_druk', clickable='true')


def knop(n, maat=44, ic=24, bg='w_rimpel', kleur='#FFFFFFFF', alpha=None, **p):
    """Een losse knop. Zonder plaats: een vak in een rij, met de hele hoogte als tikvlak."""
    los = any(k in p for k in 'ltrb')
    if los:
        p['w'] = maat
        p['h'] = maat
        rand = (maat - ic) / 2
        return beeld('w_' + n, ICOON[n], background='@drawable/' + bg, padding=dp(rand), tint=kleur, alpha=alpha,
                     contentDescription=TIP[n], **DRUK, **p)
    rand = (maat - ic) / 2
    return beeld('w_' + n, ICOON[n], gewicht=True, h=maat, background='@drawable/' + bg, paddingTop=dp(rand),
                 paddingBottom=dp(rand), tint=kleur, alpha=alpha, contentDescription=TIP[n], **DRUK, **p)


def pp(maat=44, bg='w_wit', kleur='#FF16130F', **p):
    rand = maat * .27
    b = dict(background='@drawable/' + bg, padding=dp(rand), tint=kleur, duplicateParentState='true')
    if any(k in p for k in 'ltrb'):
        return el('FrameLayout', beeld('w_ppi', 'w_speel', **b), id='w_pp', w=maat, h=maat,
                  contentDescription=TIP['pp'], **DRUK, **p)
    return el('FrameLayout', beeld('w_ppi', 'w_speel', w=maat, h=maat, midden='hv', **b), id='w_pp', gewicht=True,
              h=maat, contentDescription=TIP['pp'], **DRUK)


def rij(*kids, h=44, **p):
    p.setdefault('gravity', 'center_vertical')
    return el('LinearLayout', ''.join(kids), h=h, orientation='horizontal', **p)


def kolom(*kids, **p):
    return el('LinearLayout', ''.join(kids), orientation='vertical', **p)


def tekst(id, maat, kleur='#FFFFFFFF', vet=False, regels=1, tag='TextView', tag_=None, **p):
    p.setdefault('w', None)
    if tag_:
        p['tag'] = tag_
    if vet:
        p.setdefault('fontFamily', 'sans-serif')
        p['textStyle'] = 'bold'
    return el(tag, id=id, h=p.pop('h', 'om'), textSize=dp(maat), textColor=kleur, maxLines=regels, ellipsize='end',
              singleLine='true' if regels == 1 else None, includeFontPadding='false', textDirection='locale', **p)


ZACHT = '#D4FFFFFF'


def titels(groot_, klein, samen=0, **p):
    """[samen]: zoveel regels is er plaats voor titel en artiest samen; [WidgetTekenaar] verdeelt ze."""
    p.setdefault('h', 'om')
    r = dict(regels=2, tag_=samen) if samen else {}
    return kolom(tekst('w_t', groot_, vet=True, **r), tekst('w_a', klein, ZACHT, paddingTop=dp(klein * .22), **r), **p)


def volume(gewicht=False, **p):
    vak = ''.join(el('FrameLayout', beeld(f'w_s{i}', 'w_vak_uit', h=8, midden='v', scaleType='fitXY', l=1.5, r=1.5),
                     id=f'w_v{i}', gewicht=True, clickable='true', contentDescription=f'Volume {i * 10}')
                  for i in range(1, 11))
    if gewicht:
        return el('LinearLayout', vak, id='w_vol', gewicht=True, h=44, orientation='horizontal')
    return rij(vak, id='w_vol', **p)


def cd(l=None, t=None, m=0, **p):
    """De plek van de schijf. Iets ruimer dan de schijf zelf: daar valt zijn schaduw ([RAND] in WidgetTekenaar)."""
    ruim = m * .08
    for k in ('r', 'b'):
        if k in p:
            p[k] -= ruim
    return el('FrameLayout', id='w_cd', w=m + 2 * ruim, h=m + 2 * ruim, l=None if l is None else l - ruim,
              t=None if t is None else t - ruim, contentDescription='Cd omdraaien', clipChildren='false', **p)


def kaart(m, **p):
    return el('FrameLayout', id='w_kaart', w=m, h=m, contentDescription='Cd omdraaien', clipChildren='false', **p)


def kleurvlak(id='w_bk', **p):
    return beeld(id, scaleType='fitXY', **p)


def pil(*kids, straal=24, **p):
    return rij(*kids, background=f'@drawable/w_pil_{straal}', **p)


def extra(*namen, **p):
    return kolom(*[beeld('w_' + n, ICOON[n], w=44, h=44, b=0 if i == len(namen) - 1 else 6, padding='10dp',
                         background='@drawable/w_rond_donker', tint='#FFFFFFFF', contentDescription=TIP[n], **DRUK)
                   for i, n in enumerate(namen)], w=44, h='om', **p)


def layout(naam, w, h, kids, vol=True):
    """[vol]: een gevuld vlak met ronde hoeken. Anders ligt alles los op de achtergrond van het startscherm."""
    global _naam, _teller
    _naam, _teller = naam, 0
    inhoud = kids()
    # Zo hoog als het voorbeeld, in de breedte uitgerekt; het vlak erachter vult de hele widget.
    vak = f'<FrameLayout android:id="@+id/w_vak" android:layout_width="match_parent" android:layout_height="{dp(h)}" ' \
          f'android:layout_gravity="center_vertical" android:clipChildren="false">{inhoud[1]}</FrameLayout>'
    wortel = 'android:id="@android:id/background" android:background="@drawable/w_hoek" android:clipToOutline="true" android:clipChildren="false"' \
        if vol else 'android:id="@+id/w_wortel" android:clipChildren="false"'
    schrijf(f'layout-v31/{naam}.xml', f'<FrameLayout {NS} {wortel} android:tag="{w}x{h}" '
            f'android:layout_width="match_parent" android:layout_height="match_parent">{inhoud[0]}{vak}</FrameLayout>'
            .replace('><', '>\n<'))


LOS = dict(id='@android:id/background', clipToOutline='true')
GLAS = dict(bg='w_glas')

# ── A. Uit de hoes ──────────────────────────────────────────────────────────
layout('w_a_42', 344, 176, lambda: (kleurvlak(), cd(69, 17, 96) + kaart(98, l=16, t=16) + titels(17, 14, 3, l=180, r=44, t=18)
       + knop('op', 36, 18, r=6, t=12, alpha='.8') + volume(l=180, r=16, t=68)
       + rij(knop('sh'), knop('vo'), pp(), knop('na'), knop('rp'), knop('vm'), knop('vp'), l=8, r=8, b=6)))
layout('w_a_22', 166, 176, lambda: (kleurvlak(), cd(65, 15, 84) + kaart(86, l=14, t=14)
       + tekst('w_t', 14, vet=True, l=14, r=40, t=107) + knop('op', 36, 16, r=2, t=97, alpha='.8')
       + rij(knop('vo'), pp(), knop('na'), l=12, r=12, b=4)))
layout('w_a_44', 344, 372, lambda: (kleurvlak(), cd(106, 22, 168) + kaart(172, l=20, t=20)
       + extra('ht', 'zn', 'ra', 'op', r=10, t=12) + titels(22, 15, l=20, r=20, t=208)
       + el('ProgressBar', id='w_balk', style=None, l=20, r=66, t=268, h=4, max=1000, indeterminateOnly='false',
            indeterminate='false', progressDrawable='@drawable/w_lijn', minHeight='1dp')
       + tekst('w_tijd', 13, ZACHT, tag='Chronometer', w=46, r=18, t=262, gravity='right')
       + rij(knop('sh', 52), knop('vo', 52), pp(52), knop('na', 52), knop('rp', 52), h=52, l=14, r=14, t=278)
       + rij(knop('vm').replace('0dp" android:layout_height', '44dp" android:layout_height').replace(' android:layout_weight="1"', ''),
             volume(True),
             knop('vp').replace('0dp" android:layout_height', '44dp" android:layout_height').replace(' android:layout_weight="1"', ''),
             l=8, r=8, b=0)))


def vast(n, **k):
    """Een knop in een rij die niet meerekt."""
    return knop(n, **k).replace('android:layout_width="0dp"', 'android:layout_width="44dp"', 1) \
        .replace(' android:layout_weight="1"', '', 1)


# ── B. Zwevende cd ──────────────────────────────────────────────────────────
def ring(tekening, m, draai, **p):
    return el('ProgressBar', id='w_ring', w=m, h=m, max=1000, indeterminateOnly='false', indeterminate='false',
              progressDrawable='@drawable/' + tekening, rotation=draai, **p)


layout('w_b_22', 166, 176, lambda: ('', el('FrameLayout', cd(9, 14, 148) + ring('w_ring_rond', 160, -90, l=3, t=8)
       + kaart(112, l=27, t=32) + pp(56, l=55, t=60), w=166, h=176, midden='h', clipChildren='false')
       + el('FrameLayout', w=1, h=1, l=0, t=0, background='@drawable/w_leegte', **LOS)
       + knop('vo', l=0, b=0, **GLAS) + knop('na', r=0, b=0, **GLAS) + knop('op', 36, 16, r=0, t=0, **GLAS)), vol=False)
layout('w_b_42', 344, 176, lambda: ('', el('FrameLayout', kleurvlak(), l=80, r=0, t=12, b=12,
                                           background='@drawable/w_hoek_24', **LOS)
       + cd(6, 12, 152) + kaart(122, l=21, t=27) + pp(54, l=55, t=61) + titels(17, 14, 3, l=174, r=42, t=22)
       + knop('op', 36, 18, r=4, t=18, alpha='.8') + volume(l=174, r=16, t=66)
       + rij(knop('vo'), knop('na'), knop('sh'), knop('rp'), l=164, r=6, b=18)), vol=False)


def volumeboog():
    uit = ''
    for i in range(10):
        g = 45 - 10 * i
        x, y = 172 + 143 * math.cos(math.radians(g)), 150 + 143 * math.sin(math.radians(g))
        uit += el('FrameLayout', beeld(f'w_s{i + 1}', 'w_vak_uit', w=7, h=17, midden='hv', scaleType='fitXY'),
                  id=f'w_v{i + 1}', w=36, h=25, l=x - 18, t=y - 12.5, rotation=g, clickable='true',
                  contentDescription=f'Volume {(i + 1) * 10}')
    return el('FrameLayout', uit, id='w_vol', w=344, h=316, l=0, t=0, clipChildren='false')


layout('w_b_44', 344, 372, lambda: ('', el('FrameLayout', cd(42, 20, 260)
       + ring('w_ring_boog', 344, 130, l=0, t=-22).replace('android:max="1000"', 'android:max="3600" android:secondaryProgress="1000"')
       + kaart(196, l=74, t=52) + volumeboog() + pp(68, l=138, t=116), w=344, h=372, midden='h', clipChildren='false')
       + knop('sh', l=0, t=0, **GLAS) + knop('rp', r=0, t=0, **GLAS)
       + knop('ht', l=0, b=76, **GLAS) + knop('op', ic=20, r=0, b=76, **GLAS)
       + el('FrameLayout', kleurvlak(), l=0, r=0, b=0, h=66, background='@drawable/w_hoek_33', **LOS)
       + knop('vo', l=11, b=11) + knop('na', r=11, b=11)
       + kolom(tekst('w_t', 17, vet=True, gravity='center_horizontal'),
               tekst('w_a', 14, ZACHT, gravity='center_horizontal', paddingTop='3dp'), h='om', l=62, r=62, b=13)), vol=False)

# ── C. Opkomst ──────────────────────────────────────────────────────────────
DIEP = dict(shadowColor='#B3000000', shadowRadius='10', shadowDy='1')
GROOT = dict(fontFamily='sans-serif-black', letterSpacing='-.02', lineSpacingMultiplier='.92', **DIEP)


def groot(titel, regels, klein, meer='', samen=0, **p):
    """[samen]: er is onder een titel van twee regels nog plaats voor de speaker op zijn eigen regel."""
    r = dict(regels=2, tag_=samen) if samen else {}
    return kolom(tekst('w_t', titel, regels=regels, **GROOT), tekst('w_a', klein, paddingTop='5dp', **DIEP, **r) + meer, h='om', **p)


layout('w_c_42', 344, 176, lambda: (kleurvlak(), cd(m=252, r=-88, t=-38) + kaart(150, r=12, t=13)
       + groot(26, 3, 14, samen=2, w=164, l=18, t=14) + pil(vast('vo'), pp().replace('0dp"', '44dp"', 1).replace(' android:layout_weight="1"', '', 1),
                                                   vast('na'), w='om', l=10, b=10)
       + pil(vast('vm'), vast('vp'), w='om', r=10, b=10, id='w_volp') + knop('op', 36, 18, r=8, t=8, **GLAS)))
layout('w_c_22', 166, 176, lambda: (kleurvlak(), cd(m=150, r=-31, b=-50) + kaart(92, r=8, b=8)
       + groot(20, 2, 13, l=14, r=46, t=14) + pp(50, l=12, b=12) + knop('op', 36, 16, r=6, t=6, **GLAS)))
layout('w_c_44', 344, 372, lambda: (kleurvlak(), cd(m=430, t=146, midden='h').replace('center_horizontal|top', 'center_horizontal|top')
       + kaart(200, t=152, midden='h')
       + groot(38, 2, 16, rij(tekst('w_tijd', 14, tag='Chronometer', w='om'), tekst('w_duur', 14, w='om'), h='om',
                              id='w_tijden', paddingTop='5dp'), l=20, r=72, t=20)
       + extra('ht', 'zn', 'ra', 'op', r=10, t=12)
       + pil(vast('vm'), volume(True), vast('vp'), l=60, r=60, b=84)
       + pil(knop('sh', 60), knop('vo', 60), pp(48), knop('na', 60), knop('rp', 60), straal=30, h=60, l=14, r=14, b=14)))


# ── D. Balk ─────────────────────────────────────────────────────────────────
def balk():
    return el('FrameLayout', kleurvlak() + el('ProgressBar', id='w_vul', max=1000, indeterminateOnly='false',
                                              indeterminate='false', progressDrawable='@drawable/w_balkvul'),
              l=16, r=0, t=8, h=68, background='@drawable/w_hoek_34', **LOS) \
        + cd(3, 3, 78) + kaart(60, l=12, t=12) + titels(16, 13, 3, l=90, r=158, t=8, h=68, gravity='center_vertical') \
        + rij(vast('vo').replace('"44dp"', '"38dp"', 1), pp().replace('0dp"', '44dp"', 1).replace(' android:layout_weight="1"', '', 1),
              vast('na').replace('"44dp"', '"38dp"', 1),
              vast('op', ic=16, alpha='.8').replace('"44dp"', '"30dp"', 1), w='om', r=6, t=20)


def bediening():
    return pil(vast('sh'), vast('rp'), vast('vm'), volume(True), vast('vp'), straal=30, h=60, l=0, r=0, t=92,
               paddingLeft='10dp', paddingRight='10dp')


def straks():
    return ''.join(rij(beeld(f'w_kh{i}', w=48, h=48, background='@drawable/w_hoek_7', clipToOutline='true',
                             scaleType='fitXY'),
                       kolom(tekst(f'w_kt{i}', 15, vet=True), tekst(f'w_ka{i}', 14, ZACHT, paddingTop='2dp'),
                             gewicht=True, h='om', l=12),
                       id=f'w_k{i}', h=60, background='@drawable/w_rimpel', **DRUK) for i in range(1, 4))


layout('w_d_41', 344, 84, lambda: ('', balk()), vol=False)
layout('w_d_42', 344, 176, lambda: ('', balk() + bediening()), vol=False)
layout('w_d_44', 344, 372, lambda: ('', balk() + bediening() + el(
    'FrameLayout', kolom(straks(), id='w_straks', l=14, r=66, t=14, h=180)
    + tekst('w_niets', 15, ZACHT, l=18, r=72, midden='v', regels=2, text='Hierna komt er niets meer')
    + extra('ht', 'zn', 'ra', r=10, midden='v').replace('left|center_vertical', 'right|center_vertical'),
    l=0, r=0, t=164, b=0, background='@drawable/w_pil_28')), vol=False)


# ── E. Discman ──────────────────────────────────────────────────────────────
def kunststof(n, maat=44, ic=22, led=False, **p):
    """Een knop van de cd-speler: licht kunststof, met een lampje als hij aan kan staan."""
    lamp = beeld(f'w_led_{n}', 'w_led_uit', w=7, h=7, midden='hv', scaleType='fitXY') if led else ''
    if lamp:
        d = maat * .33
        lamp = lamp.replace('android:layout_gravity="center_horizontal|center_vertical"',
                            f'android:layout_gravity="center" android:translationX="{dp(d)}" android:translationY="{dp(-d)}"')
    donker = n == 'pp'
    b = beeld(f'w_{n}i', ICOON[n], w=maat, h=maat, midden='hv', padding=dp((maat - ic) / 2),
              background='@drawable/' + ('w_kunst_donker' if donker else 'w_kunst'),
              tint='#FFFFFFFF' if donker else '#FF22242A')
    k = dict(id='w_' + n, h=maat, contentDescription=TIP[n], **DRUK)
    return el('FrameLayout', b + lamp, gewicht=True, **k) if not p else el('FrameLayout', b + lamp, w=maat, **k, **p)


def lcd(*kids, **p):
    return el('FrameLayout', ''.join(kids), background='@drawable/w_lcd', **p)


INKT = '#FF1D2A14'
KLOK = dict(kleur=INKT, tag='Chronometer', fontFamily='monospace', textStyle='bold')
layout('w_e_42', 344, 176, lambda: (kleurvlak(), beeld('w_put', 'w_put', w=160, h=160, l=10, t=8, scaleType='fitXY')
       + cd(18, 16, 144) + kaart(108, l=36, t=34) + beeld('w_ruit', 'w_ruit', w=156, h=156, l=12, t=10, scaleType='fitXY')
       + lcd(beeld('w_lcd1', scaleType='fitStart', l=11, r=8, t=7, h=12), beeld('w_lcd2', scaleType='fitStart', l=11, r=8, t=21.5, h=10),
             tekst('w_tijd', 15, w='om', l=11, b=4, **KLOK), beeld('w_lcd3', scaleType='fitStart', l=66, r=6, b=7.5, h=10),
             l=180, r=12, t=10, h=56)
       + rij(kunststof('vo'), kunststof('pp'), kunststof('na'), l=180, r=12, t=73)
       + rij(kunststof('sh', 36, 19, True), kunststof('vm', 36, 19), kunststof('vp', 36, 19), kunststof('op', 36, 15),
             h=36, l=180, r=12, t=127)))
layout('w_e_44', 344, 372, lambda: (kleurvlak(), el('FrameLayout',
       beeld('w_put', 'w_put', w=242, h=242, l=51, t=12, scaleType='fitXY') + cd(62, 23, 220) + kaart(164, l=90, t=51)
       + beeld('w_ruit', 'w_ruit', w=236, h=236, l=54, t=15, scaleType='fitXY'), w=344, h=260, l=0, t=0, midden='h',
       clipChildren='false')
       + kunststof('sh', led=True, l=14, t=14) + kunststof('rp', led=True, r=14, t=14)
       + kunststof('op', 36, 15, r=18, t=64) + kunststof('vm', l=14, t=208) + kunststof('vp', r=14, t=208)
       + lcd(beeld('w_lcd1', scaleType='fitStart', l=12, r=72, t=9, h=16),
             beeld('w_lcd2', scaleType='fitStart', l=12, r=72, b=7, h=11),
             tekst('w_tijd', 21, w='om', r=11, midden='v', **KLOK).replace('left|center_vertical', 'right|center_vertical'),
             l=20, r=20, t=262, h=50)
       + rij(kunststof('ht'), kunststof('vo'), kunststof('pp'), kunststof('na'), kunststof('zn'), l=14, r=14, t=320)))


# ── Er speelt niets ─────────────────────────────────────────────────────────
def platen(rijen, per, m, gat):
    uit, n = '', 0
    for _ in range(rijen):
        cellen = ''
        for _ in range(per):
            n += 1
            cellen += el('FrameLayout', beeld(f'w_p{n}', w=m, h=m, midden='hv', scaleType='fitXY',
                                              background='@drawable/w_hoek_9', clipToOutline='true'),
                         id=f'w_pk{n}', gewicht=True, h=m + gat, **DRUK)
        uit += rij(cellen, h=m + gat)
    return uit


def schud(tekst_, **p):
    return rij(beeld(None, 'w_shuffle', w=20, h=20, tint='#FF16130F'),
               tekst('w_ldt', 15, '#FF16130F', vet=True, w='om', text=tekst_, l=8, midden='v'), id='w_ld', gravity='center',
               background='@drawable/w_wit_pil', contentDescription='Shuffle alles', **DRUK, **p)


layout('w_leeg_42', 344, 176, lambda: (kleurvlak(), tekst('w_kop', 16, vet=True, l=18, r=96, t=16, text='Verder met')
       + knop('vd', 36, 18, r=48, t=6, bg='w_rond_donker') + knop('op', 36, 18, r=8, t=6, alpha='.8')
       + kolom(platen(1, 4, 68, 6), l=10, r=10, t=42, h=74) + schud('Shuffle alles', l=16, r=16, b=12, h=42)))
layout('w_leeg_22', 166, 176, lambda: (kleurvlak(), kolom(platen(2, 2, 54, 6), l=14, r=14, t=8, h=120)
       + rij(knop('vd', ic=22), knop('ld'), knop('op', ic=18, alpha='.8'), l=12, r=12, b=3)))
layout('w_leeg_44', 344, 372, lambda: (kleurvlak(), tekst('w_kop', 20, vet=True, l=20, r=110, t=20, text='Verder met')
       + knop('vd', r=54, t=8, bg='w_rond_donker') + knop('op', ic=20, r=8, t=8, alpha='.8')
       + kolom(platen(2, 2, 112, 10), l=40, r=40, t=58, h=244) + schud('Shuffle alles', l=20, r=20, b=14, h=46)))
layout('w_leeg_41', 344, 84, lambda: ('', el('FrameLayout', kleurvlak(), l=0, r=0, t=8, h=68,
                                             background='@drawable/w_hoek_34', **LOS)
       + rij(platen(1, 4, 40, 4).replace('match_parent', '0dp', 1).replace('android:orientation',
                                                                          'android:layout_weight="4" android:orientation', 1),
             knop('vd', ic=22), knop('ld'), knop('op', ic=16, alpha='.8'), l=18, r=8, t=20, h=44)), vol=False)

# ── De schijf zelf, en wat hij doet ─────────────────────────────────────────
for naam, anim in (('stil', None), ('draait', 'w_la_draai'), ('uit', 'w_la_uitloop')):
    a = f' android:layoutAnimation="@anim/{anim}"' if anim else ''
    schrijf(f'layout-v31/w_schijf_{naam}.xml', f'''<FrameLayout {NS} android:layout_width="match_parent"
    android:layout_height="match_parent" android:clipChildren="false">
<ImageView android:id="@+id/w_schaduw" android:layout_width="match_parent" android:layout_height="match_parent"
    android:src="@drawable/w_schaduw" android:scaleType="fitXY"/>
<FrameLayout android:id="@+id/w_draai" android:layout_width="match_parent" android:layout_height="match_parent"{a}>
<ImageView android:id="@+id/w_schijf" android:layout_width="match_parent" android:layout_height="match_parent"
    android:scaleType="fitCenter"/>
</FrameLayout>
<ImageView android:id="@+id/w_glans" android:layout_width="match_parent" android:layout_height="match_parent"
    android:scaleType="fitCenter"/>
</FrameLayout>''')
SCHUIF_VER = {'22': 51.3, '42': 46.7, '44': 43.1}
SCHUIF = [f'schuif_{kant}_{maat}' for kant in ('uit', 'in') for maat in SCHUIF_VER]
for naam in ('stil', 'krimp', 'groei', *SCHUIF, 'op'):
    a = '' if naam == 'stil' else f' android:layoutAnimation="@anim/w_la_{naam}"'
    schrijf(f'layout-v31/w_laag_{naam}.xml', f'''<FrameLayout {NS} android:id="@+id/w_in" android:layout_width="match_parent"
    android:layout_height="match_parent" android:clipChildren="false"{a}/>''')
schrijf('layout-v31/w_kaart_beeld.xml', f'''<ImageView {NS} android:id="@+id/w_beeld" android:layout_width="match_parent"
    android:layout_height="match_parent" android:scaleType="fitCenter" android:background="@drawable/w_hoek_8"
    android:clipToOutline="true" android:elevation="4dp"/>''')
schrijf('layout/w_laden.xml', f'''<FrameLayout {NS} android:id="@android:id/background" android:layout_width="match_parent"
    android:layout_height="match_parent"/>''')

LIN, REM = '@android:anim/linear_interpolator', '@android:anim/decelerate_interpolator'
VLOT = '@android:interpolator/fast_out_slow_in'
schrijf('anim/w_draai.xml', f'''<rotate {NS} android:fromDegrees="0" android:toDegrees="360" android:pivotX="50%"
    android:pivotY="50%" android:duration="9000" android:repeatCount="infinite" android:interpolator="{LIN}"/>''')
schrijf('anim/w_uitloop.xml', f'''<rotate {NS} android:fromDegrees="0" android:toDegrees="26" android:pivotX="50%"
    android:pivotY="50%" android:duration="1300" android:fillAfter="true" android:interpolator="{REM}"/>''')


def smal(van, naar, na, tolk):
    return f'''<scale {NS} android:fromXScale="{van}" android:toXScale="{naar}" android:fromYScale="1" android:toYScale="1"
    android:pivotX="50%" android:pivotY="50%" android:duration="190" android:startOffset="{na}" android:fillBefore="true"
    android:fillEnabled="true" android:fillAfter="true" android:interpolator="@android:anim/{tolk}_interpolator"/>'''


schrijf('anim/w_krimp.xml', smal(1, 0, 0, 'accelerate'))
schrijf('anim/w_groei.xml', smal(0, 1, 190, 'decelerate'))
# Van midden achter de hoes naar ernaast, in delen van het vak om de schijf.
for maat, ver in SCHUIF_VER.items():
    schrijf(f'anim/w_schuif_uit_{maat}.xml', f'''<translate {NS} android:fromXDelta="-{ver}%" android:toXDelta="0"
    android:duration="700" android:interpolator="{VLOT}"/>''')
    schrijf(f'anim/w_schuif_in_{maat}.xml', f'''<translate {NS} android:fromXDelta="0" android:toXDelta="-{ver}%"
    android:duration="700" android:fillAfter="true" android:interpolator="{VLOT}"/>''')
schrijf('anim/w_op.xml', f'''<alpha {NS} android:fromAlpha="0" android:toAlpha="1" android:duration="320"
    android:interpolator="{REM}"/>''')
for n in ('draai', 'uitloop', 'krimp', 'groei', *SCHUIF, 'op'):
    schrijf(f'anim/w_la_{n}.xml', f'<layoutAnimation {NS} android:delay="0" android:animation="@anim/w_{n}"/>')
schrijf('animator/w_druk.xml', f'''<selector {NS}>
<item android:state_pressed="true"><set>
<objectAnimator android:propertyName="scaleX" android:valueTo=".86" android:duration="80"/>
<objectAnimator android:propertyName="scaleY" android:valueTo=".86" android:duration="80"/></set></item>
<item><set>
<objectAnimator android:propertyName="scaleX" android:valueTo="1" android:duration="160"/>
<objectAnimator android:propertyName="scaleY" android:valueTo="1" android:duration="160"/></set></item>
</selector>''')

# ── Vormen ──────────────────────────────────────────────────────────────────
def vorm(naam, kleur='#FF14121A', straal=None, soort='rectangle', rand='', meer=''):
    s = '<corners android:radius="%s"/>' % straal if straal else ''
    k = f'<solid android:color="{kleur}"/>' if kleur else ''
    schrijf(f'drawable/{naam}.xml', f'<shape {NS} android:shape="{soort}">{k}{s}{rand}{meer}</shape>')


schrijf('drawable-v31/w_hoek.xml', f'''<shape {NS} android:shape="rectangle"><solid android:color="#0014121A"/>
<corners android:radius="@android:dimen/system_app_widget_background_radius"/></shape>''')
vorm('w_hoek', straal='24dp')
for n in (7, 8, 9, 24, 33, 34):
    vorm(f'w_hoek_{n}', straal=f'{n}dp', kleur='#FF2A2730' if n < 10 else '#0014121A')
for n in (24, 28, 30):
    vorm(f'w_pil_{n}', '#CC0F0D13', f'{n}dp')
vorm('w_wit', '#FFFFFFFF', soort='oval')
vorm('w_wit_pil', '#FFFFFFFF', '24dp')
vorm('w_rond_donker', '#3D000000', soort='oval')
vorm('w_glas', '#CC14121A', soort='oval', rand='<stroke android:width="1dp" android:color="#38FFFFFF"/>')
vorm('w_leegte', '#00000000')
vorm('w_vak_aan', '#FFFFFFFF', '4dp', meer='<size android:width="4dp" android:height="4dp"/>')
vorm('w_vak_uit', '#4DFFFFFF', '4dp', meer='<size android:width="4dp" android:height="4dp"/>')
vorm('w_led_aan', '#FFFF3B30', soort='oval', meer='<size android:width="7dp" android:height="7dp"/>')
vorm('w_led_uit', '#FFBFC3CC', soort='oval', rand='<stroke android:width="1dp" android:color="#FF9A9EA8"/>', meer='<size android:width="7dp" android:height="7dp"/>')
schrijf('drawable/w_rimpel.xml', f'''<ripple {NS} android:color="#40FFFFFF"><item android:id="@android:id/mask">
<shape android:shape="rectangle"><solid android:color="#FFFFFFFF"/><corners android:radius="22dp"/></shape></item></ripple>''')
schrijf('drawable/w_lijn.xml', f'''<layer-list {NS}>
<item android:id="@android:id/background"><shape><solid android:color="#4DFFFFFF"/><corners android:radius="4dp"/></shape></item>
<item android:id="@android:id/progress"><scale android:scaleWidth="100%"><shape><solid android:color="#FFFFFFFF"/>
<corners android:radius="4dp"/></shape></scale></item></layer-list>''')
schrijf('drawable/w_balkvul.xml', f'''<layer-list {NS}><item android:id="@android:id/progress"><clip>
<shape><solid android:color="#36FFFFFF"/></shape></clip></item></layer-list>''')


def ringvorm(kleur, binnen, dik, niveau):
    return f'''<shape android:shape="ring" android:innerRadiusRatio="{binnen:.3f}" android:thicknessRatio="{dik:.2f}"
    android:useLevel="{niveau}"><solid android:color="{kleur}"/></shape>'''


schrijf('drawable/w_ring_rond.xml', f'''<layer-list {NS}>
<item android:id="@android:id/background">{ringvorm('#66FFFFFF', 160 / 76, 40, 'false')}</item>
<item android:id="@android:id/progress">{ringvorm('#FFFFFFFF', 160 / 76, 40, 'true')}</item></layer-list>''')
schrijf('drawable/w_ring_boog.xml', f'''<layer-list {NS}>
<item android:id="@android:id/secondaryProgress">{ringvorm('#73FFFFFF', 344 / 140.5, 68.8, 'true')}</item>
<item android:id="@android:id/progress">{ringvorm('#FFFFFFFF', 344 / 140.5, 68.8, 'true')}</item></layer-list>''')
schrijf('drawable/w_schaduw.xml', f'''<shape {NS} android:shape="oval"><gradient android:type="radial"
    android:gradientRadius="47.5%" android:centerX=".5" android:centerY=".525" android:startColor="#B3000000"
    android:centerColor="#A6000000" android:endColor="#00000000"/></shape>''')
schrijf('drawable/w_put.xml', f'''<layer-list {NS}><item><shape android:shape="oval"><gradient android:type="radial"
    android:gradientRadius="70%" android:centerX=".34" android:centerY=".24" android:startColor="#FF5B606B"
    android:endColor="#FF23252B"/><stroke android:width="1dp" android:color="#73FFFFFF"/></shape></item>
<item android:left="2dp" android:top="2dp" android:right="2dp" android:bottom="2dp"><shape android:shape="oval">
<stroke android:width="3dp" android:color="#59000000"/></shape></item></layer-list>''')
schrijf('drawable/w_ruit.xml', f'''<shape {NS} android:shape="oval"><gradient android:angle="315"
    android:startColor="#4DFFFFFF" android:centerColor="#00FFFFFF" android:centerX=".34" android:centerY=".34"
    android:endColor="#1FFFFFFF"/><stroke android:width="2dp" android:color="#52FFFFFF"/></shape>''')
schrijf('drawable/w_lcd.xml', f'''<shape {NS}><gradient android:angle="270" android:startColor="#FFA3B38E"
    android:centerColor="#FFB9C9A3" android:centerY=".18" android:endColor="#FFBDCDA8"/><corners android:radius="9dp"/>
<stroke android:width="1dp" android:color="#66404A34"/></shape>''')
for n, (a, b, r) in dict(w_kunst=('#FFFAFBFC', '#FFC3C7CF', '#FF9DA2AC'), w_kunst_donker=('#FF3C404A', '#FF17181C', '#FF0E0F12')).items():
    schrijf(f'drawable/{n}.xml', f'''<shape {NS} android:shape="oval"><gradient android:angle="270"
    android:startColor="{a}" android:endColor="{b}"/><stroke android:width="1dp" android:color="{r}"/></shape>''')

# ── Iconen, dezelfde als in de voorbeelden ──────────────────────────────────
NA = 'M4 5.6v12.8a1 1 0 0 0 1.6.8L15 13v5.5a1.2 1.2 0 0 0 1.2 1.2h1.6a1.2 1.2 0 0 0 1.2-1.2v-13a1.2 1.2 0 0 0-1.2-1.2h-1.6' \
     'A1.2 1.2 0 0 0 15 5.5V11L5.6 4.8A1 1 0 0 0 4 5.6z'
HART = 'M12 20S3.5 15 3.5 9.2A4.7 4.7 0 0 1 12 6.5a4.7 4.7 0 0 1 8.5 2.7C20.5 15 12 20 12 20z'
HERHAAL = 'M4 12V9.5A3.5 3.5 0 0 1 7.5 6H20M17.3 3.3 20 6l-2.7 2.7M20 12v2.5a3.5 3.5 0 0 1-3.500 3.500H4M6.700 20.700 4 18l2.700-2.700'


def cirkel(x, y, r):
    return f'M{x - r} {y}a{r} {r} 0 1 0 {2 * r} 0a{r} {r} 0 1 0 {-2 * r} 0z'


def icoon(naam, *paden, spiegel=False):
    p = ''
    for d, dik in paden:
        p += f'<path android:pathData="{d}" ' + (
            f'android:strokeColor="#FFFFFFFF" android:strokeWidth="{dik}" android:strokeLineCap="round" '
            'android:strokeLineJoin="round"/>' if dik else 'android:fillColor="#FFFFFFFF"/>') + '\n'
    if spiegel:
        p = f'<group android:scaleX="-1" android:pivotX="12">{p}</group>'
    schrijf(f'drawable/{naam}.xml', f'<vector {NS} android:width="24dp" android:height="24dp" android:viewportWidth="24" '
            f'android:viewportHeight="24">\n{p}</vector>')


icoon('w_speel', ('M7 4.5v15a1 1 0 0 0 1.5.9l12-7.5a1 1 0 0 0 0-1.8l-12-7.5A1 1 0 0 0 7 4.5z', 0))
icoon('w_pauze', ('M6.9 4h1.800a1.400 1.400 0 0 1 1.400 1.400v13.200a1.400 1.400 0 0 1-1.400 1.400H6.900a1.400 1.400 0 0 1-1.400-1.400V5.400'
                  'A1.400 1.400 0 0 1 6.900 4zM15.300 4h1.800a1.400 1.400 0 0 1 1.400 1.400v13.200a1.400 1.400 0 0 1-1.400 1.400h-1.800'
                  'a1.400 1.400 0 0 1-1.400-1.400V5.400A1.400 1.400 0 0 1 15.300 4z', 0))
icoon('w_volgende', (NA, 0))
icoon('w_vorige', (NA, 0), spiegel=True)
SHUFFLE = 'M3 7h3.5c2 0 3 1 4 2.5l3 5c1 1.5 2 2.5 4 2.5H21M3 17h3.5c1.5 0 2.5-.6 3.3-1.6M13.7 8.6' \
          'C14.5 7.6 15.5 7 17.5 7H21M18.5 4.3 21.2 7l-2.7 2.7M18.5 14.3l2.7 2.7-2.7 2.7'
icoon('w_shuffle', (SHUFFLE, 2.2))
icoon('w_herhaal', (HERHAAL, 2.2))
# Aan: met een stip eronder. Alleen een andere kleur zie je niet bij een grijze hoes.
STIP = (cirkel(12, 22.4, 1.5), 0)
icoon('w_shuffle_aan', (SHUFFLE, 2.2), STIP)
icoon('w_herhaal_aan', (HERHAAL, 2.2), STIP)
icoon('w_herhaal_een', (HERHAAL, 2.2), ('M11 10.700l1.500-1v5', 1.8), STIP)
icoon('w_min', ('M6 12h12', 2.6))
icoon('w_plus', ('M6 12h12M12 6v12', 2.6))
icoon('w_hart', (HART, 2.2))
icoon('w_hart_vol', (HART, 0), (HART, 2.2))
icoon('w_zone', ('M8.5 2.8h7a2.5 2.5 0 0 1 2.500 2.500v13.400a2.500 2.500 0 0 1-2.500 2.500h-7a2.500 2.500 0 0 1-2.500-2.500V5.300'
                 'a2.500 2.500 0 0 1 2.500-2.500z' + cirkel(12, 14.5, 3.2), 2), (cirkel(12, 7, 1.5), 0))
icoon('w_radio', (cirkel(12, 12, 2.3), 0), ('M8 16a5.6 5.6 0 0 1 0-8M16 8a5.6 5.6 0 0 1 0 8M5 19a10 10 0 0 1 0-14M19 5'
                                            'a10 10 0 0 1 0 14', 2.2))
icoon('w_open', ('M13.500 4.500H19.500V10.500M19.500 4.500 11.500 12.500M17.500 14v3.500a2 2 0 0 1-2 2h-9a2 2 0 0 1-2-2v-9'
                 'a2 2 0 0 1 2-2H10', 2.2))

# ── De vijf in de lijst met widgets ─────────────────────────────────────────
for letter, (b, h, minw, minh, tekst_) in dict(
        a=(4, 2, 110, 110, 'De cd schuift uit de hoes en draait mee'), b=(4, 2, 110, 110, 'Een losse draaiende cd op je achtergrond'),
        c=(4, 2, 110, 110, 'Een reuzegrote cd met de titel ervoor'), d=(4, 1, 250, 40, 'Een smalle balk die meeloopt met het nummer'),
        e=(4, 2, 250, 110, 'Een draagbare cd-speler uit de jaren 90')).items():
    schrijf(f'xml-v31/widget_{letter}.xml', f'''<appwidget-provider {NS} android:minWidth="250dp"
    android:minHeight="{40 if h == 1 else 110}dp" android:minResizeWidth="{minw}dp" android:minResizeHeight="{minh}dp"
    android:targetCellWidth="{b}" android:targetCellHeight="{h}" android:updatePeriodMillis="0"
    android:initialLayout="@layout/w_laden" android:previewImage="@drawable/w_voorbeeld_{letter}"
    android:description="@string/widget_{letter}_uitleg" android:resizeMode="horizontal|vertical"
    android:widgetCategory="home_screen"/>''')
    schrijf(f'xml/widget_{letter}.xml', f'''<appwidget-provider {NS} android:minWidth="250dp"
    android:minHeight="110dp" android:updatePeriodMillis="0" android:initialLayout="@layout/w_laden"
    android:widgetCategory="home_screen"/>''')
