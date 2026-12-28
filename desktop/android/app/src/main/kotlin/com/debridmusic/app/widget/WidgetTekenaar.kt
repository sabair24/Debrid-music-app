package com.debridmusic.app.widget

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.media.AudioManager
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import android.os.SystemClock
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.util.Log
import android.util.TypedValue
import android.view.ContextThemeWrapper
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.RemoteViews
import android.widget.TextView
import androidx.annotation.RequiresApi
import com.debridmusic.app.MainActivity
import com.debridmusic.app.R
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** De vijf widgets die Saber koos (28-12-2026). */
internal enum class Soort(val ontvanger: Class<*>) {
    HOES(WidgetHoes::class.java), ZWEVEND(WidgetZwevend::class.java), OPKOMST(WidgetOpkomst::class.java),
    BALK(WidgetBalk::class.java), DISCMAN(WidgetDiscman::class.java)
}

/**
 * Tekent de widgets uit de laatste stand.
 *
 * **De cd draait zonder deze app.** De draai is een `layoutAnimation` in de layout: de launcher draait één laag, en alleen
 * zolang je naar je startscherm kijkt. Gemeten op de S26 (28-12-2026): 0 beelden met een andere app open of het scherm uit.
 *
 * **Twee soorten bijwerken.** Een ander nummer, pauze of een andere maat tekent alles opnieuw ([alles]); de schijf begint
 * dan op de hoek waar hij was. Al het andere (volume, hartje, tijd) raakt de schijf niet aan ([lichte]), anders zou hij
 * bij elke tik verspringen.
 *
 * **De maten staan alleen in de layouts**, op de maat van de voorbeelden. Hier worden ze uitgelezen en geschaald.
 */
@RequiresApi(Build.VERSION_CODES.S)
internal object WidgetTekenaar {
    private const val LOG = "MuziekWidget"
    private const val RONDJE_MS = 9000f

    /** De plek van de schijf is ruimer dan de schijf: daar valt zijn schaduw (`cd()` in widget_lagen.py). */
    private const val RAND = .08f / 1.16f

    /**
     * Hoe lang de widget hoogstens wacht voor hij de pc vraagt wat een speaker speelt, en als er al lang niets speelt.
     * Android mag er driekwart bij doen: uit 35 seconden wordt hoogstens een minuut.
     */
    private const val VRAAG = 35_000L
    private const val VRAAG_LEEG = 5 * 60_000L


    private val werk: ExecutorService = Executors.newSingleThreadExecutor { Thread(it, "muziekwidget") }
    private val gevraagd = AtomicBoolean(false)

    /** Wat er op elke widget staat, zolang dit proces leeft. Onbekend: alles opnieuw. */
    internal class Getekend(val sleutel: List<Any?>, val nummer: String, val draait: Boolean, val om: Boolean, val hoek: Float,
        val sinds: Long)
    private val getekend = HashMap<Int, Getekend>()

    fun ids(c: Context, s: Soort): IntArray =
        AppWidgetManager.getInstance(c)?.getAppWidgetIds(ComponentName(c, s.ontvanger)) ?: IntArray(0)

    fun aantal(c: Context): Int = Soort.entries.sumOf { ids(c, it).size }

    /** Toont er een wat er straks komt? Alleen dan vraagt de app de wachtrij op. */
    fun straks(c: Context): Boolean = ids(c, Soort.BALK).any { vorm(c, Soort.BALK, it).layout == R.layout.w_d_44 }

    fun teken(context: Context, daarna: (() -> Unit)? = null) {
        val c = context.applicationContext
        if (daarna == null && !gevraagd.compareAndSet(false, true)) return
        werk.execute {
            gevraagd.set(false)
            try {
                tekenNu(c)
            } catch (e: Throwable) {
                Log.w(LOG, "tekenen: $e")
            }
            daarna?.invoke()
        }
    }

    /** Alleen de balk en de ring: de tijd in cijfers loopt vanzelf. */
    fun tijd(context: Context) {
        val c = context.applicationContext
        werk.execute {
            try {
                val st = WidgetOpslag.stand(c) ?: return@execute
                val m = AppWidgetManager.getInstance(c) ?: return@execute
                val nu = System.currentTimeMillis()
                for (s in Soort.entries) for (id in ids(c, s)) {
                    if (getekend[id]?.nummer != st.sleutel) continue
                    val v = vorm(c, s, id)
                    val rv = RemoteViews(c.packageName, v.layout)
                    if (voortgang(rv, v, st, nu)) m.partiallyUpdateAppWidget(id, rv)
                }
            } catch (e: Throwable) {
                Log.w(LOG, "tijd: $e")
            }
        }
    }

    fun vergeet(id: Int) = werk.execute { getekend.remove(id) }

    private fun tekenNu(c: Context) {
        val m = AppWidgetManager.getInstance(c) ?: return
        val nu = System.currentTimeMillis()
        val st = WidgetOpslag.stand(c)
        var iets = false
        for (s in Soort.entries) for (id in ids(c, s)) {
            iets = true
            if (st == null || st.leeg(nu) && WidgetOpslag.melding == null) tekenLeeg(c, m, id, st)
            else tekenEen(c, m, s, id, st, nu)
        }
        if (iets) wekker(c, st, nu)
    }

    /**
     * Nog eens kijken als het nummer voorbij hoort te zijn, of als het een half uur stilstaat. Zonder het toestel te
     * wekken (`RTC`, niet `RTC_WAKEUP`): met het scherm uit ziet niemand de widget, en een wekker die intussen verliep,
     * gaat af zodra je het aanzet.
     *
     * Speelt het op een speaker, dan vaker: Android bevriest deze app als ze niet open staat, en dan zegt niemand haar dat
     * er een ander nummer speelt. [WidgetKnop] vraagt het dan aan de pc.
     */
    private fun wekker(c: Context, st: Stand?, nu: Long) {
        val a = c.getSystemService(AlarmManager::class.java) ?: return
        val p = tik(c, "kijk")
        when {
            st?.waar != null -> a.set(AlarmManager.RTC, nu + when {
                st.speeltNu(nu) -> (st.eindeMs() - Stand.SPELING + 3_000 - nu).coerceIn(15_000, VRAAG)
                st.leeg(nu) -> VRAAG_LEEG
                else -> VRAAG
            }, p)
            st == null || st.leeg(nu) -> a.cancel(p)
            st.speeltNu(nu) -> a.set(AlarmManager.RTC, max(st.eindeMs(), nu + 60_000), p)
            else -> a.set(AlarmManager.RTC, st.op + Stand.LEEG_NA + 1000, p)
        }
    }

    // ── Maat en vorm ────────────────────────────────────────────────────────

    private class Element(val id: Int, val w: Int, val h: Int, val l: Int, val t: Int, val r: Int, val b: Int, val tekst: Float,
        val vulling: IntArray?, val breed: Int, val verf: TextPaint?, val regels: Int, val samen: Int, val tussen: Float)
    private class Vorm(val layout: Int, val breed: Int, val hoog: Int, val k: Float, val maatBreed: Float,
        val elementen: Map<Int, Element>) {
        fun heeft(id: Int) = elementen.containsKey(id)
        /** Echte breedte van een vak dat links en rechts vastzit. */
        fun rest(id: Int) = elementen[id]?.let { breed - ((it.l + it.r) * k).roundToInt() } ?: 0
        /** Hoeveel breedte er is voor de tekst in [e]: een rekbaar vak krijgt alles wat de widget breder is dan zijn maat. */
        fun tekstBreed(e: Element) = (if (e.w > 0) e.breed * k else breed - (maatBreed - e.breed) * k).toInt() - 2
    }

    private val gelezen = HashMap<Int, Pair<Pair<Int, Int>, Map<Int, Element>>>()

    private fun layoutVoor(s: Soort, w: Int, h: Int): Int = when (s) {
        Soort.HOES -> if (w < 250) R.layout.w_a_22 else if (h < 270) R.layout.w_a_42 else R.layout.w_a_44
        Soort.ZWEVEND -> if (w < 250) R.layout.w_b_22 else if (h < 270) R.layout.w_b_42 else R.layout.w_b_44
        Soort.OPKOMST -> if (w < 250) R.layout.w_c_22 else if (h < 270) R.layout.w_c_42 else R.layout.w_c_44
        Soort.BALK -> if (h < 120) R.layout.w_d_41 else if (h < 270) R.layout.w_d_42 else R.layout.w_d_44
        Soort.DISCMAN -> if (h < 270) R.layout.w_e_42 else R.layout.w_e_44
    }

    /** De maat in dp, rechtop: zo staat het startscherm van een gsm. */
    private fun maat(c: Context, id: Int): Pair<Int, Int> {
        val o = AppWidgetManager.getInstance(c).getAppWidgetOptions(id)
        val w = o.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
        val h = o.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
        return (if (w > 0) w else 344) to (if (h > 0) h else 176)
    }

    private fun vorm(c: Context, s: Soort, id: Int): Vorm = maat(c, id).let { (w, h) -> vorm(c, layoutVoor(s, w, h), w, h) }

    private fun vorm(c: Context, layout: Int, w: Int, h: Int): Vorm {
        val d = c.resources.displayMetrics.density
        val (ref, el) = synchronized(gelezen) { gelezen.getOrPut(layout) { lees(c, layout) } }
        return Vorm(layout, (w * d).roundToInt(), (h * d).roundToInt(), min(w.toFloat() / ref.first, h.toFloat() / ref.second), ref.first * d, el)
    }

    private fun lees(c: Context, layout: Int): Pair<Pair<Int, Int>, Map<Int, Element>> {
        val wortel = LayoutInflater.from(ContextThemeWrapper(c, android.R.style.Theme_DeviceDefault))
            .inflate(layout, FrameLayout(c), false)
        val (w, h) = (wortel.tag as String).split('x').map { it.toInt() }
        // Ook echt uitmeten: dan is bekend hoe breed een titel mag zijn.
        val d = c.resources.displayMetrics.density
        val bw = (w * d).roundToInt(); val bh = (h * d).roundToInt()
        wortel.measure(View.MeasureSpec.makeMeasureSpec(bw, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(bh, View.MeasureSpec.EXACTLY))
        wortel.layout(0, 0, bw, bh)
        val uit = LinkedHashMap<Int, Element>()
        fun loop(v: View) {
            val p = v.layoutParams as? ViewGroup.MarginLayoutParams
            if (v !== wortel && v.id != View.NO_ID && p != null) {
                val pad = intArrayOf(v.paddingLeft, v.paddingTop, v.paddingRight, v.paddingBottom)
                val t = v as? TextView
                // Een tekst die zelf zo breed is als zijn woorden (de tijd) past altijd.
                val vak = if (p.width == ViewGroup.LayoutParams.WRAP_CONTENT) 0 else v.width - v.paddingLeft - v.paddingRight
                uit[v.id] = Element(v.id, p.width, p.height, p.leftMargin, p.topMargin, p.rightMargin, p.bottomMargin,
                    t?.textSize ?: 0f, pad.takeIf { it.any { x -> x != 0 } }, vak, t?.paint?.let { TextPaint(it) },
                    t?.maxLines ?: 1, (v.tag as? String)?.toIntOrNull() ?: 0, t?.lineSpacingMultiplier ?: 1f)
            }
            if (v is ViewGroup) for (i in 0 until v.childCount) loop(v.getChildAt(i))
        }
        loop(wortel)
        return (w to h) to uit
    }

    private fun schaal(rv: RemoteViews, v: Vorm) {
        val px = TypedValue.COMPLEX_UNIT_PX
        for (e in v.elementen.values) {
            if (e.w > 0) rv.setViewLayoutWidth(e.id, e.w * v.k, px)
            if (e.h > 0) rv.setViewLayoutHeight(e.id, e.h * v.k, px)
            if (e.l != 0) rv.setViewLayoutMargin(e.id, RemoteViews.MARGIN_LEFT, e.l * v.k, px)
            if (e.t != 0) rv.setViewLayoutMargin(e.id, RemoteViews.MARGIN_TOP, e.t * v.k, px)
            if (e.r != 0) rv.setViewLayoutMargin(e.id, RemoteViews.MARGIN_RIGHT, e.r * v.k, px)
            if (e.b != 0) rv.setViewLayoutMargin(e.id, RemoteViews.MARGIN_BOTTOM, e.b * v.k, px)
            if (e.tekst > 0) rv.setTextViewTextSize(e.id, px, e.tekst * v.k)
            e.vulling?.let { p ->
                rv.setViewPadding(e.id, (p[0] * v.k).toInt(), (p[1] * v.k).toInt(), (p[2] * v.k).toInt(), (p[3] * v.k).toInt())
            }
        }
    }

    // ── Titels die passen ───────────────────────────────────────────────────

    /** Hoeveel regels [tekst] nodig heeft op [k] keer zijn gewone grootte; 99 als er een woord middendoor moet. */
    private fun regels(v: Vorm, e: Element, tekst: String, k: Float): Int {
        val verf = TextPaint(e.verf ?: return 1).apply { textSize = e.tekst * v.k * k }
        val breed = v.tekstBreed(e)
        if (breed <= 0) return 1
        if (tekst.split(' ').any { verf.measureText(it) > breed }) return 99
        return StaticLayout.Builder.obtain(tekst, 0, tekst.length, verf, breed).setAlignment(Layout.Alignment.ALIGN_NORMAL)
            .setLineSpacing(0f, e.tussen).build().lineCount
    }

    /** De grootste letter waarop [tekst] in [hoogstens] regels past, tussen [klein] en 1. Past het nergens: [klein]. */
    private fun grootte(v: Vorm, e: Element, tekst: String, hoogstens: Int, klein: Float): Pair<Float, Boolean> {
        var k = 1f
        while (k > klein) { if (regels(v, e, tekst, k) <= hoogstens) return k to true; k -= .04f }
        return klein to (regels(v, e, tekst, klein) <= hoogstens)
    }

    private fun zet(rv: RemoteViews, v: Vorm, e: Element, tekst: String, k: Float, regels: Int) {
        rv.setTextViewText(e.id, tekst)
        rv.setTextViewTextSize(e.id, TypedValue.COMPLEX_UNIT_PX, e.tekst * v.k * k)
        if (e.samen > 0) rv.setInt(e.id, "setMaxLines", regels)
    }

    /**
     * Titel, artiest en waar het speelt. Eerst iets kleiner, dan pas een tweede regel, dan pas afbreken. Waar er samen drie
     * regels zijn, krijgt de titel er twee als hij ze nodig heeft; anders komt de speaker op zijn eigen regel.
     */
    private fun titels(rv: RemoteViews, v: Vorm, st: Stand) {
        val t = v.elementen[R.id.w_t] ?: return
        val a = v.elementen[R.id.w_a]
        val zin = WidgetOpslag.zin(st)
        // Een zin ("Pc niet bereikbaar") krijgt de plek en de ruimte van de titel, met het nummer eronder.
        val titel = zin ?: st.titel
        var (k, past) = grootte(v, t, titel, if (t.samen > 0) 1 else t.regels, if (t.samen > 0) .84f else if (t.regels > 1) .6f else .8f)
        var over = 1
        if (t.samen > 0) {
            if (!past) { k = grootte(v, t, titel, 2, .8f).first.coerceAtMost(.92f); over = t.samen - 2 } else over = t.samen - 1
        } else if (a != null && a.samen > 0 && regels(v, t, titel, k) <= 2) over = a.samen
        zet(rv, v, t, titel, k, if (past) 1 else 2)
        if (a == null) return
        val artiest = if (zin == null) st.artiest else st.titel
        val waar = if (zin == null) st.waar else null
        val samen = listOfNotNull(artiest.ifEmpty { null }, waar).joinToString(" · ")
        val (ks, eenRegel) = grootte(v, a, samen, 1, .88f)
        when {
            eenRegel || waar == null -> zet(rv, v, a, samen, ks, if (zin != null) over else 1)
            over > 1 -> zet(rv, v, a, "$artiest\n$waar", grootte(v, a, artiest, 1, .88f).first, 2)
            else -> zet(rv, v, a, artiest, grootte(v, a, artiest, 1, .88f).first, 1)
        }
    }

    // ── Eén widget ──────────────────────────────────────────────────────────

    private fun tekenEen(c: Context, m: AppWidgetManager, s: Soort, id: Int, st: Stand, nu: Long) {
        val (w, h) = maat(c, id)
        val vorig = getekend[id]
        val (rv, nieuw) = maak(c, s, w, h, st, nu, vorig)
        if (nieuw === vorig) m.partiallyUpdateAppWidget(id, rv) else m.updateAppWidget(id, rv)
        getekend[id] = nieuw
    }

    /** Het beeld voor een widget van [w] bij [h] dp waar nu [vorig] op staat. Zelfde [Getekend] terug: alleen het lichte. */
    internal fun maak(c: Context, s: Soort, w: Int, h: Int, st: Stand, nu: Long, vorig: Getekend?): Pair<RemoteViews, Getekend> {
        val v = vorm(c, layoutVoor(s, w, h), w, h)
        val map = WidgetOpslag.map(c)
        val speelt = st.speeltNu(nu)
        val draait = speelt && !zuinig(c)
        val om = WidgetOpslag.omgedraaid(c)
        val uren = st.duurMs >= 3_600_000
        val zin = WidgetOpslag.zin(st)
        val lcd = when {
            !v.heeft(R.id.w_lcd1) -> null
            // Drie regels. Een tijd met uren erbij laat naast zich geen plaats voor de speaker.
            v.heeft(R.id.w_lcd3) -> (if (zin != null) listOf(zin, st.titel) else listOf(st.titel, st.artiest)) +
                if (uren) "" else st.waar ?: ""
            zin != null -> listOf(zin, st.titel)
            else -> listOf(st.titel, tweede(st))
        }
        val sleutel = listOf(v.layout, v.breed, v.hoog, st.sleutel, st.hoes, st.schijf, st.achter, st.vinyl, speelt, draait, om,
            lcd, if (v.heeft(R.id.w_k1)) st.straks.map { it.hoes } else null)
        val rv = RemoteViews(c.packageName, v.layout)
        if (vorig != null && vorig.sleutel == sleutel) {
            lichte(c, rv, v, s, st, nu, speelt)
            return rv to vorig
        }
        val kl = WidgetBeelden.kleuren(map, st.hoes)
        schaal(rv, v)
        val klok = SystemClock.elapsedRealtime()
        // De hoek waar de schijf nu staat: het vervolg begint daar.
        var hoek = vorig?.let { (it.hoek + if (it.draait) (klok - it.sinds) * 360f / RONDJE_MS else 0f) % 360f } ?: 0f
        when (s) {
            Soort.OPKOMST -> rv.setInt(R.id.w_bk, "setBackgroundColor", kl.vol)
            Soort.DISCMAN -> rv.setImageViewBitmap(R.id.w_bk, WidgetBeelden.kast(kl))
            else -> rv.setImageViewBitmap(R.id.w_bk, WidgetBeelden.achtergrond(kl, v.breed, v.hoog))
        }
        val ander = vorig != null && vorig.nummer != st.sleutel
        val gekeerd = vorig != null && !ander && vorig.om != om
        val begint = vorig != null && !gekeerd && speelt && (ander || !vorig.draait)
        val stopt = vorig != null && !ander && vorig.draait && !speelt
        if (ander) hoek = 0f

        val vak = v.elementen.getValue(R.id.w_cd).w * v.k
        val maat = (vak / 1.16f).roundToInt().coerceIn(120, 760)
        fun schijf(): RemoteViews {
            val hoe = if (draait && !om) R.layout.w_schijf_draait else if (stopt) R.layout.w_schijf_uit else R.layout.w_schijf_stil
            return RemoteViews(c.packageName, hoe).apply {
                val rand = vak * RAND
                for (laag in intArrayOf(R.id.w_draai, R.id.w_glans))
                    for (kant in intArrayOf(RemoteViews.MARGIN_LEFT, RemoteViews.MARGIN_TOP, RemoteViews.MARGIN_RIGHT, RemoteViews.MARGIN_BOTTOM))
                        setViewLayoutMargin(laag, kant, rand, TypedValue.COMPLEX_UNIT_PX)
                setImageViewBitmap(R.id.w_schijf, WidgetBeelden.schijf(map, st, maat, kl))
                setImageViewBitmap(R.id.w_glans, WidgetBeelden.glans(st.vinyl && st.schijf == null))
                setFloat(R.id.w_draai, "setRotation", hoek)
                if (s == Soort.DISCMAN) setViewVisibility(R.id.w_schaduw, View.GONE)
            }
        }
        // Een vast nummer per tekening. Samsung stuurt ook bij een kleine wijziging ([lichte]) het hele beeld door; met
        // hetzelfde nummer laat Android de schijf dan staan, en zonder begint hij te draaien vanaf zijn beginstand (S26,
        // 28-12-2026). Een nieuwe tekening heeft een ander nummer: dan hoort hij wel opnieuw te beginnen.
        val nr = (klok shl 1 and 0x7FFFFFFE).toInt()
        fun laag(hoe: Int, wat: RemoteViews) = RemoteViews(c.packageName, hoe).apply {
            removeAllViews(R.id.w_in)
            addStableView(R.id.w_in, wat, nr)
        }
        val kaartMaat = (v.elementen.getValue(R.id.w_kaart).w * v.k).roundToInt().coerceIn(80, 620)
        fun kaart(b: Bitmap) = RemoteViews(c.packageName, R.layout.w_kaart_beeld).apply { setImageViewBitmap(R.id.w_beeld, b) }
        fun achter() = kaart(WidgetBeelden.achterkant(map, st, kaartMaat, kl))
        rv.removeAllViews(R.id.w_cd)
        rv.removeAllViews(R.id.w_kaart)
        if (s == Soort.HOES) {
            // De cd zit in de hoes tot er muziek speelt. Omdraaien doet hier de hoes zelf. Hoe ver hij schuift, hangt van het
            // formaat af: tot midden achter de hoes, anders steekt er een randje uit.
            val (uit, erin) = when (v.layout) {
                R.layout.w_a_22 -> R.layout.w_laag_schuif_uit_22 to R.layout.w_laag_schuif_in_22
                R.layout.w_a_44 -> R.layout.w_laag_schuif_uit_44 to R.layout.w_laag_schuif_in_44
                else -> R.layout.w_laag_schuif_uit_42 to R.layout.w_laag_schuif_in_42
            }
            if (speelt) rv.addStableView(R.id.w_cd, laag(if (begint) uit else R.layout.w_laag_stil, schijf()), nr)
            else if (stopt) rv.addStableView(R.id.w_cd, laag(erin, schijf()), nr)
            val voor = { kaart(WidgetBeelden.hoes(map, st.hoes, kaartMaat, kl)) }
            if (gekeerd) rv.addStableView(R.id.w_kaart, laag(R.layout.w_laag_krimp, if (om) voor() else achter()), nr + 1)
            rv.addStableView(R.id.w_kaart,
                laag(if (gekeerd) R.layout.w_laag_groei else R.layout.w_laag_stil, if (om) achter() else voor()), nr)
        } else {
            if (!om || gekeerd) rv.addStableView(R.id.w_cd, laag(when {
                gekeerd -> if (om) R.layout.w_laag_krimp else R.layout.w_laag_groei
                ander -> R.layout.w_laag_op
                else -> R.layout.w_laag_stil
            }, schijf()), nr)
            if (om || gekeerd) rv.addStableView(R.id.w_kaart, laag(when {
                gekeerd -> if (om) R.layout.w_laag_groei else R.layout.w_laag_krimp
                else -> R.layout.w_laag_stil
            }, achter()), nr)
        }
        if (lcd != null) {
            if (uren && v.layout == R.layout.w_e_44) rv.setTextViewTextSize(R.id.w_tijd, TypedValue.COMPLEX_UNIT_PX,
                v.elementen.getValue(R.id.w_tijd).tekst * v.k * .72f)
            // Het schermpje zelf zit ook vast tussen twee randen: die gaan er nog af.
            val scherm = if (v.layout == R.layout.w_e_42) 192 else 40
            val d = c.resources.displayMetrics.density * v.k
            for ((regel, plek) in lcd.zip(listOf(R.id.w_lcd1, R.id.w_lcd2, R.id.w_lcd3))) {
                val hoog = (v.elementen.getValue(plek).h * v.k).toInt()
                rv.setImageViewBitmap(plek, WidgetBeelden.lcd(regel, v.rest(plek) - (scherm * d).toInt(), hoog, INKT))
            }
        }
        if (v.heeft(R.id.w_k1)) {
            val px = (48 * v.k * c.resources.displayMetrics.density).roundToInt()
            STRAKS_HOES.forEachIndexed { i, plek ->
                st.straks.getOrNull(i)?.let { rv.setImageViewBitmap(plek, WidgetBeelden.hoes(map, it.hoes, px, kl)) }
            }
        }
        lichte(c, rv, v, s, st, nu, speelt)
        return rv to Getekend(sleutel, st.sleutel, draait && !om, om, hoek + if (stopt) 26f else 0f, klok)
    }

    private fun tweede(st: Stand) = listOfNotNull(st.artiest.ifEmpty { null }, st.waar).joinToString(" · ")

    /** Wat mag wijzigen zonder de schijf aan te raken. */
    private fun lichte(c: Context, rv: RemoteViews, v: Vorm, s: Soort, st: Stand, nu: Long, speelt: Boolean) {
        val kl = WidgetBeelden.kleuren(WidgetOpslag.map(c), st.hoes)
        val discman = s == Soort.DISCMAN
        titels(rv, v, st)
        rv.setImageViewResource(R.id.w_ppi, if (speelt) R.drawable.w_pauze else R.drawable.w_speel)
        rv.setOnClickPendingIntent(R.id.w_pp, tik(c, if (speelt) "pauze" else "speel"))
        rv.setContentDescription(R.id.w_pp, if (speelt) "Pauze" else "Afspelen")
        for ((id, knop) in KNOPPEN) if (v.heeft(id)) rv.setOnClickPendingIntent(id, tik(c, knop))
        if (v.heeft(R.id.w_op)) rv.setOnClickPendingIntent(R.id.w_op, openApp(c, null))
        if (v.heeft(R.id.w_zn)) rv.setOnClickPendingIntent(R.id.w_zn, openApp(c, "zones"))

        fun aan(id: Int, lamp: Int, aan: Boolean, beeld: Int? = null) {
            if (!v.heeft(id)) return
            if (discman) rv.setImageViewResource(lamp, if (aan) R.drawable.w_led_aan else R.drawable.w_led_uit)
            else {
                rv.setInt(id, "setColorFilter", if (aan) kl.accent else -1)
                rv.setInt(id, "setImageAlpha", if (aan) 255 else 165)
            }
            if (beeld != null) rv.setImageViewResource(if (discman) R.id.w_rpi else id, beeld)
        }
        aan(R.id.w_sh, R.id.w_led_sh, st.shuffle,
            if (discman) null else if (st.shuffle) R.drawable.w_shuffle_aan else R.drawable.w_shuffle)
        aan(R.id.w_rp, R.id.w_led_rp, st.herhaal != "off", when (st.herhaal) {
            "one" -> R.drawable.w_herhaal_een
            "all" -> if (discman) R.drawable.w_herhaal else R.drawable.w_herhaal_aan
            else -> R.drawable.w_herhaal
        })
        if (v.heeft(R.id.w_ra)) rv.setInt(R.id.w_ra, "setColorFilter", if (st.radio) kl.accent else -1)
        if (v.heeft(R.id.w_ht)) {
            val beeld = if (discman) R.id.w_hti else R.id.w_ht
            rv.setViewVisibility(R.id.w_ht, if (st.hart == null) View.INVISIBLE else View.VISIBLE)
            rv.setImageViewResource(beeld, if (st.hart == true) R.drawable.w_hart_vol else R.drawable.w_hart)
            rv.setInt(beeld, "setColorFilter", if (st.hart == true) 0xFFFF5A73.toInt() else if (discman) 0xFF22242A.toInt() else -1)
        }
        volume(c, rv, v, st)
        voortgang(rv, v, st, nu)
        if (v.heeft(R.id.w_tijd)) {
            rv.setChronometer(R.id.w_tijd, SystemClock.elapsedRealtime() - st.plek(nu), null, speelt)
            if (v.heeft(R.id.w_duur)) rv.setTextViewText(R.id.w_duur, if (st.duurMs > 0) " / " + mmss(st.duurMs) else "")
        }
        if (v.heeft(R.id.w_k1)) {
            STRAKS_RIJ.forEachIndexed { i, rij ->
                val r = st.straks.getOrNull(i)
                rv.setViewVisibility(rij, if (r == null) View.GONE else View.VISIBLE)
                if (r == null) return@forEachIndexed
                rv.setTextViewText(STRAKS_TITEL[i], r.titel)
                rv.setTextViewText(STRAKS_ARTIEST[i], r.artiest)
                rv.setOnClickPendingIntent(rij, tik(c, "straks", "plek" to r.plek, "titel" to r.titel))
            }
            rv.setViewVisibility(R.id.w_niets, if (st.straks.isEmpty()) View.VISIBLE else View.GONE)
        }
    }

    private fun volume(c: Context, rv: RemoteViews, v: Vorm, st: Stand) {
        if (!v.heeft(R.id.w_vp) && !v.heeft(R.id.w_vol)) return
        // Een speaker die zijn volume niet zegt: dan geen knoppen die iets anders zouden regelen dan je hoort.
        val vol = st.volume ?: if (st.waar == null) gsmVolume(c) else null
        val zien = if (vol == null) View.INVISIBLE else View.VISIBLE
        for (id in intArrayOf(R.id.w_vm, R.id.w_vp, R.id.w_vol, R.id.w_volp)) if (v.heeft(id)) rv.setViewVisibility(id, zien)
        if (vol == null || !v.heeft(R.id.w_vol)) return
        val aan = if (vol == 0) 0 else (vol / 10f).roundToInt().coerceAtLeast(1)
        VAKJES.forEachIndexed { i, (vak, streep) ->
            rv.setImageViewResource(streep, if (i < aan) R.drawable.w_vak_aan else R.drawable.w_vak_uit)
            rv.setOnClickPendingIntent(vak, tik(c, "volume", "vakje" to i + 1))
        }
    }

    private fun voortgang(rv: RemoteViews, v: Vorm, st: Stand, nu: Long): Boolean {
        val deel = if (st.duurMs > 0) st.plek(nu).toFloat() / st.duurMs else 0f
        return when {
            v.heeft(R.id.w_balk) -> { rv.setProgressBar(R.id.w_balk, 1000, (deel * 1000).roundToInt(), false); true }
            v.layout == R.layout.w_b_44 -> { rv.setProgressBar(R.id.w_ring, 3600, (deel * 1000).roundToInt(), false); true }
            v.heeft(R.id.w_ring) -> { rv.setProgressBar(R.id.w_ring, 1000, (deel * 1000).roundToInt(), false); true }
            v.heeft(R.id.w_vul) -> {
                // De balk begint onder de cd: het gevulde deel moet er meteen al naast uitkomen.
                val links = 16 * v.k * dichtheid
                val begin = (76 * v.k * dichtheid - links) / max(1f, v.breed - links)
                val vol = if (st.duurMs > 0) begin + (1 - begin) * deel else 0f
                rv.setProgressBar(R.id.w_vul, 1000, (vol * 1000).roundToInt(), false); true
            }
            else -> false
        }
    }

    private val dichtheid get() = android.content.res.Resources.getSystem().displayMetrics.density

    // ── Er speelt niets ─────────────────────────────────────────────────────

    private fun tekenLeeg(c: Context, m: AppWidgetManager, id: Int, st: Stand?) {
        val (w, h) = maat(c, id)
        val (rv, nieuw) = maakLeeg(c, w, h, st, getekend[id]) ?: return
        m.updateAppWidget(id, rv)
        getekend[id] = nieuw
    }

    /** Null als het er al zo staat. */
    internal fun maakLeeg(c: Context, w: Int, h: Int, st: Stand?, vorig: Getekend?): Pair<RemoteViews, Getekend>? {
        val v = vorm(c, if (w < 250) R.layout.w_leeg_22 else if (h < 120) R.layout.w_leeg_41 else if (h < 270) R.layout.w_leeg_42
            else R.layout.w_leeg_44, w, h)
        val platen = st?.platen ?: emptyList()
        val verder = st != null && st.sleutel.isNotEmpty()
        val sleutel = listOf(v.layout, v.breed, v.hoog, platen.map { "${it.sleutel}${it.hoes}" }, verder)
        if (vorig?.sleutel == sleutel) return null
        val map = WidgetOpslag.map(c)
        val eerste = platen.firstOrNull()?.hoes ?: st?.hoes
        val kl = WidgetBeelden.kleuren(map, eerste)
        val rv = RemoteViews(c.packageName, v.layout)
        schaal(rv, v)
        rv.setImageViewBitmap(R.id.w_bk, WidgetBeelden.achtergrond(kl, v.breed, v.hoog))
        PLATEN.forEachIndexed { i, (vak, beeld) ->
            val p = platen.getOrNull(i)
            rv.setViewVisibility(vak, if (p == null) View.INVISIBLE else View.VISIBLE)
            if (p == null) return@forEachIndexed
            val px = (v.elementen.getValue(beeld).w * v.k).roundToInt()
            rv.setImageViewBitmap(beeld, WidgetBeelden.hoes(map, p.hoes, px, WidgetBeelden.kleuren(map, p.hoes)))
            rv.setContentDescription(vak, "${p.titel} afspelen")
            rv.setOnClickPendingIntent(vak, tik(c, "plaat", "sleutel" to p.sleutel))
        }
        if (v.heeft(R.id.w_kop)) rv.setTextViewText(R.id.w_kop, if (platen.isEmpty()) "Debrid Music" else "Verder met")
        rv.setViewVisibility(R.id.w_vd, if (verder) View.VISIBLE else if (v.heeft(R.id.w_kop)) View.INVISIBLE else View.GONE)
        rv.setOnClickPendingIntent(R.id.w_vd, tik(c, "speel"))
        rv.setOnClickPendingIntent(R.id.w_ld, tik(c, "schud"))
        rv.setOnClickPendingIntent(R.id.w_op, openApp(c, null))
        return rv to Getekend(sleutel, "", false, false, 0f, 0)
    }

    // ── Knoppen en omgeving ─────────────────────────────────────────────────

    private const val VLAG = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT

    /** Eén tik. De gegevens zitten in het adres: zonder dat zou Android tien vakjes als dezelfde knop zien. */
    private fun tik(c: Context, knop: String, vararg extra: Pair<String, Any>): PendingIntent {
        val i = Intent(c, WidgetKnop::class.java).setAction(WidgetKnop.ACTIE).putExtra(WidgetKnop.KNOP, knop)
            .setData(Uri.parse("widget:$knop/" + extra.joinToString("/") { Uri.encode("${it.second}") }))
        extra.forEach { (k, w) -> if (w is Int) i.putExtra(k, w) else i.putExtra(k, "$w") }
        return PendingIntent.getBroadcast(c, 0, i, VLAG)
    }

    fun appIntent(c: Context, knop: String?): Intent = Intent(c, MainActivity::class.java)
        .setAction(if (knop == null) Intent.ACTION_MAIN else WidgetKnop.ACTIE)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        .apply { if (knop == null) addCategory(Intent.CATEGORY_LAUNCHER) else putExtra(WidgetKnop.KNOP, knop) }

    private fun openApp(c: Context, knop: String?): PendingIntent = PendingIntent.getActivity(c, 0, appIntent(c, knop), VLAG)

    fun gsmVolume(c: Context): Int {
        val a = c.getSystemService(AudioManager::class.java) ?: return 0
        val max = a.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
        return (a.getStreamVolume(AudioManager.STREAM_MUSIC) * 100f / max).roundToInt()
    }

    /** Batterijbesparing, of onder de 20 % en niet aan de lader: dan staat de cd stil (Saber, 28-12-2026). */
    fun zuinig(c: Context): Boolean {
        if (c.getSystemService(PowerManager::class.java)?.isPowerSaveMode == true) return true
        val b = c.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)) ?: return false
        val deel = b.getIntExtra(BatteryManager.EXTRA_LEVEL, 100) * 100 / b.getIntExtra(BatteryManager.EXTRA_SCALE, 100).coerceAtLeast(1)
        return deel < 20 && b.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) == 0
    }

    private fun mmss(ms: Long) = (ms / 1000).let { "%d:%02d".format(it / 60, it % 60) }

    private val INKT = 0xFF1D2A14.toInt()
    private val KNOPPEN = listOf(R.id.w_vo to "vorige", R.id.w_na to "volgende", R.id.w_sh to "shuffle", R.id.w_rp to "herhaal",
        R.id.w_vm to "zachter", R.id.w_vp to "harder", R.id.w_ht to "hart", R.id.w_ra to "radio", R.id.w_cd to "omdraaien",
        R.id.w_kaart to "omdraaien")
    private val VAKJES = listOf(R.id.w_v1 to R.id.w_s1, R.id.w_v2 to R.id.w_s2, R.id.w_v3 to R.id.w_s3, R.id.w_v4 to R.id.w_s4,
        R.id.w_v5 to R.id.w_s5, R.id.w_v6 to R.id.w_s6, R.id.w_v7 to R.id.w_s7, R.id.w_v8 to R.id.w_s8, R.id.w_v9 to R.id.w_s9,
        R.id.w_v10 to R.id.w_s10)
    private val STRAKS_RIJ = intArrayOf(R.id.w_k1, R.id.w_k2, R.id.w_k3)
    private val STRAKS_HOES = intArrayOf(R.id.w_kh1, R.id.w_kh2, R.id.w_kh3)
    private val STRAKS_TITEL = intArrayOf(R.id.w_kt1, R.id.w_kt2, R.id.w_kt3)
    private val STRAKS_ARTIEST = intArrayOf(R.id.w_ka1, R.id.w_ka2, R.id.w_ka3)
    private val PLATEN = listOf(R.id.w_pk1 to R.id.w_p1, R.id.w_pk2 to R.id.w_p2, R.id.w_pk3 to R.id.w_p3, R.id.w_pk4 to R.id.w_p4)
}
