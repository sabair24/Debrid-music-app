package com.debridmusic.app.widget

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.SweepGradient
import android.util.LruCache
import java.io.File
import java.text.Normalizer
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

/** Alles wat de widget aan beeld nodig heeft. Eén keer per nummer gemaakt; daarna draait alleen de schijf nog. */
internal object WidgetBeelden {
    /** [vlek]: vier kleuren uit de hoes. [vol]: één volle kleur waar wit op leesbaar is. [accent]: voor wat aanstaat. */
    class Kleuren(val vlek: IntArray, val vol: Int, val accent: Int)

    private val glad = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG or Paint.DITHER_FLAG)

    /** Hetzelfde beeld in twee widgets, of na een pauze: niet opnieuw. Ongeveer drie nummers. */
    private val bewaard = object : LruCache<String, Bitmap>(24 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Bitmap) = value.allocationByteCount
    }

    private fun eens(sleutel: String, maak: () -> Bitmap): Bitmap =
        bewaard.get(sleutel) ?: maak().also { bewaard.put(sleutel, it) }

    fun leeg() = bewaard.evictAll()

    fun laad(map: File, naam: String?, zijde: Int): Bitmap? {
        if (naam == null) return null
        val f = File(map, naam)
        if (!f.exists()) return null
        return try {
            eens("$naam@$zijde") {
                val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(f.path, o)
                var deel = 1
                while (min(o.outWidth, o.outHeight) / (deel * 2) >= zijde) deel *= 2
                val b = BitmapFactory.decodeFile(f.path, BitmapFactory.Options().apply { inSampleSize = deel })
                val k = zijde.toFloat() / min(b.width, b.height)
                if (k >= 1f) b
                else Bitmap.createScaledBitmap(b, max(1, (b.width * k).toInt()), max(1, (b.height * k).toInt()), true)
            }
        } catch (e: Throwable) {
            null
        }
    }

    /** Vierkant uit het midden, op [maat]. */
    private fun vierkant(b: Bitmap, maat: Int): Bitmap {
        val z = min(b.width, b.height)
        val uit = Bitmap.createBitmap(maat, maat, Bitmap.Config.ARGB_8888)
        val van = Rect((b.width - z) / 2, (b.height - z) / 2, (b.width + z) / 2, (b.height + z) / 2)
        Canvas(uit).drawBitmap(b, van, Rect(0, 0, maat, maat), glad)
        return uit
    }

    fun hoes(map: File, naam: String?, maat: Int, kl: Kleuren): Bitmap =
        eens("hoes|$naam|$maat|${kl.vol}") {
            laad(map, naam, maat)?.let { vierkant(it, maat) } ?: noot(maat, kl)
        }

    /** Geen hoes: de kleuren met een muzieknoot, nooit een leeg vak. */
    private fun noot(maat: Int, kl: Kleuren): Bitmap {
        val uit = verloop(kl, maat, maat, 0f)
        val m = maat / 24f
        val p = Paint(glad).apply { color = 0xB3FFFFFF.toInt() }
        Canvas(uit).apply {
            drawCircle(9.2f * m, 16f * m, 2.6f * m, p)
            drawRect(10.6f * m, 6.6f * m, 11.8f * m, 16f * m, p)
            drawPath(Path().apply {
                moveTo(10.6f * m, 6.6f * m); lineTo(16.4f * m, 5.2f * m); lineTo(16.4f * m, 8.4f * m)
                lineTo(10.6f * m, 9.8f * m); close()
            }, p)
        }
        return uit
    }

    // ── Kleuren ─────────────────────────────────────────────────────────────

    private class Emmer { var gewicht = 0.0; var r = 0.0; var g = 0.0; var b = 0.0; var n = 0
        val kleur get() = Color.rgb((r / n).toInt(), (g / n).toInt(), (b / n).toInt()) }

    private val kleurGeheugen = LruCache<String, Kleuren>(16)

    /**
     * De zwaarste kleuren van de hoes, met hetzelfde raster als `hoesVlekken` in lib/artwork.dart: bijna zwart, bijna wit
     * en grijs tellen niet, en twee die op elkaar lijken worden er één.
     */
    fun kleuren(map: File, naam: String?): Kleuren {
        naam?.let { kleurGeheugen.get(it) }?.let { return it }
        val b = laad(map, naam, 96) ?: return Kleuren(
            intArrayOf(0xFF3E5C9A.toInt(), 0xFF7A4FA0.toInt(), 0xFF2F6E86.toInt(), 0xFF39406E.toInt()),
            0xFF3A4C86.toInt(), 0xFFBFD2FF.toInt())
        val n = 48
        val k = Bitmap.createScaledBitmap(b, n, n, true)
        val px = IntArray(n * n)
        k.getPixels(px, 0, n, 0, 0, n, n)
        val emmers = HashMap<Int, Emmer>()
        var lr = 0L; var lg = 0L; var lb = 0L
        for (p in px) {
            val r = Color.red(p); val g = Color.green(p); val bl = Color.blue(p)
            lr += r; lg += g; lb += bl
            val hoog = max(r, max(g, bl)); val laag = min(r, min(g, bl))
            if (hoog < 40 || laag > 215) continue
            val verz = (hoog - laag).toDouble() / hoog
            if (verz < .22) continue
            emmers.getOrPut((r / 32 shl 6) or (g / 32 shl 3) or (bl / 32)) { Emmer() }.apply {
                gewicht += verz; this.r += r; this.g += g; this.b += bl; this.n++
            }
        }
        val gekozen = ArrayList<Int>()
        for (e in emmers.values.filter { it.n >= 8 }.sortedByDescending { it.gewicht }) {
            val c = e.kleur
            if (gekozen.any { afstand(it, c) < 48 * 48 }) continue
            gekozen.add(c)
            if (gekozen.size == 4) break
        }
        // Een zwart-witte hoes: haar eigen grijs, niet een kleur die er niet in zit.
        val midden = Color.rgb((lr / px.size).toInt(), (lg / px.size).toInt(), (lb / px.size).toInt())
        if (gekozen.isEmpty()) gekozen.add(tint(midden, helder = .42f))
        val eigen = gekozen.size
        while (gekozen.size < 4) gekozen.add(tint(gekozen[gekozen.size % eigen], helder = floatArrayOf(.3f, .55f, .22f)[gekozen.size - 1]))
        val fel = gekozen.take(eigen).maxByOrNull { verzadiging(it) * (.4f + helderheid(it)) }!!
        return Kleuren(gekozen.map { donkerTot(it, .30) }.toIntArray(), donkerTot(gekozen.first(), .165),
            lichtVanaf(fel, .52)).also { if (naam != null) kleurGeheugen.put(naam, it) }
    }

    private fun afstand(a: Int, b: Int): Int {
        val r = Color.red(a) - Color.red(b); val g = Color.green(a) - Color.green(b); val bl = Color.blue(a) - Color.blue(b)
        return r * r + g * g + bl * bl
    }

    private fun hsv(c: Int) = FloatArray(3).also { Color.colorToHSV(c, it) }
    private fun verzadiging(c: Int) = hsv(c)[1]
    private fun helderheid(c: Int) = hsv(c)[2]
    private fun tint(c: Int, helder: Float) = hsv(c).let { it[2] = helder; Color.HSVToColor(it) }

    private fun licht(c: Int): Double {
        fun k(v: Int) = (v / 255.0).let { if (it <= .03928) it / 12.92 else ((it + .055) / 1.055).pow(2.4) }
        return .2126 * k(Color.red(c)) + .7152 * k(Color.green(c)) + .0722 * k(Color.blue(c))
    }

    /** Zo donker dat wit erop leesbaar blijft. */
    fun donkerTot(c: Int, grens: Double): Int {
        var u = c
        while (licht(u) > grens) u = Color.rgb(Color.red(u) * 95 / 100, Color.green(u) * 95 / 100, Color.blue(u) * 95 / 100)
        return u
    }

    /** Zo licht dat het op een donker vlak als "aan" leest. */
    private fun lichtVanaf(c: Int, grens: Double): Int {
        var u = tint(c, 1f)
        while (licht(u) < grens) u = Color.rgb(Color.red(u) + (258 - Color.red(u)) / 12,
            Color.green(u) + (258 - Color.green(u)) / 12, Color.blue(u) + (258 - Color.blue(u)) / 12)
        return u
    }

    /** De vier kleuren als zachte vlekken, zoals in de voorbeelden. Klein gemaakt: het is een verloop, geen foto. */
    private fun verloop(k: Kleuren, w: Int, h: Int, donker: Float = .22f): Bitmap {
        val uit = Bitmap.createBitmap(max(1, w), max(1, h), Bitmap.Config.ARGB_8888)
        val c = Canvas(uit)
        c.drawColor(k.vlek[3])
        fun vlek(kleur: Int, x: Float, y: Float, rx: Float, ry: Float) {
            val s = RadialGradient(0f, 0f, 1f, kleur, kleur and 0xFFFFFF, Shader.TileMode.CLAMP)
            s.setLocalMatrix(Matrix().apply { setScale(rx * w, ry * h); postTranslate(x * w, y * h) })
            c.drawPaint(Paint(glad).apply { shader = s })
        }
        vlek(k.vlek[2], .72f, 1.08f, .8f, 1f)
        vlek(k.vlek[1], 1f, .12f, .7f, 1.2f)
        vlek(k.vlek[0], .08f, 0f, .75f, 1.1f)
        if (donker > 0) c.drawColor(Color.argb((donker * 255).toInt(), 10, 8, 12))
        return uit
    }

    fun achtergrond(k: Kleuren, breed: Int, hoog: Int): Bitmap {
        val w = 180; val h = (w.toFloat() * hoog / max(1, breed)).toInt().coerceIn(24, 260)
        return eens("bk|${k.vlek.joinToString()}|$h") { verloop(k, w, h) }
    }

    /** Het grijze kunststof van de cd-speler, met een zweem van de hoes. */
    fun kast(k: Kleuren): Bitmap = eens("kast|${k.vlek[0]}") {
        // Een zweem, geen verf: het blijft zilver, ook bij een donkere hoes.
        val zweem = tint(k.vlek[0], .92f)
        fun mengsel(c: Int): Int {
            fun m(a: Int, b: Int) = (a * (1 - .34f + .34f * b / 255f)).toInt()
            return Color.rgb(m(Color.red(c), Color.red(zweem)), m(Color.green(c), Color.green(zweem)),
                m(Color.blue(c), Color.blue(zweem)))
        }
        val uit = Bitmap.createBitmap(120, 120, Bitmap.Config.ARGB_8888)
        val v = LinearGradient(20f, 0f, 100f, 120f, intArrayOf(mengsel(0xFFE9EBEF.toInt()), mengsel(0xFFB9BEC8.toInt()),
            mengsel(0xFF8D939F.toInt())), floatArrayOf(0f, .46f, 1f), Shader.TileMode.CLAMP)
        Canvas(uit).drawPaint(Paint(glad).apply { shader = v })
        uit
    }

    // ── De schijf ───────────────────────────────────────────────────────────

    private const val ETIKET = .34f

    /** De scan van de cd, of dezelfde getekende cd of plaat als in de app (lib/ui/getekende_schijf.dart). */
    fun schijf(map: File, s: Stand, maat: Int, kl: Kleuren): Bitmap =
        eens("schijf|${s.schijf ?: "${s.hoes}${s.vinyl}${kl.vol}"}|$maat") {
            val scan = laad(map, s.schijf, maat)
            val uit = Bitmap.createBitmap(maat, maat, Bitmap.Config.ARGB_8888)
            val c = Canvas(uit); val r = maat / 2f
            val gat: Float
            if (scan != null) {
                rond(c, vierkant(scan, maat), r, r * .995f)
                gat = r * .127f
            } else {
                if (s.vinyl) zwartePlaat(c, r) else zilver(c, r)
                val e = (maat * ETIKET).toInt()
                c.save(); c.translate(r - e / 2f, r - e / 2f)
                rond(c, hoes(map, s.hoes, e, kl), e / 2f, e / 2f)
                c.restore()
                gat = r * if (s.vinyl) .025f else .06f
            }
            c.drawCircle(r, r, gat, Paint(glad).apply { xfermode = PorterDuffXfermode(PorterDuff.Mode.CLEAR) })
            // De rand draait mee zonder dat je het ziet: hij is overal gelijk. Hier dus, en niet in een extra laag.
            c.drawCircle(r, r, r * .985f, Paint(glad).apply {
                style = Paint.Style.STROKE; strokeWidth = r * .02f; color = 0x4DFFFFFF
            })
            uit
        }

    private fun rond(c: Canvas, b: Bitmap, m: Float, straal: Float) =
        c.drawCircle(m, m, straal, Paint(glad).apply { shader = BitmapShader(b, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP) })

    private fun zilver(c: Canvas, r: Float) {
        c.drawCircle(r, r, r, Paint(glad).apply {
            shader = RadialGradient(r, r, r, intArrayOf(0xFFE9ECF1.toInt(), 0xFFC9CED8.toInt(), 0xFFAEB4C0.toInt()),
                floatArrayOf(0f, .7f, 1f), Shader.TileMode.CLAMP)
        })
        val spoor = Paint(glad).apply { style = Paint.Style.STROKE; strokeWidth = max(.4f, r * .004f) }
        for (i in 0 until 14) {
            spoor.color = Color.argb(if (i % 2 == 0) 26 else 13, 255, 255, 255)
            c.drawCircle(r, r, r * (.38f + i * .043f), spoor)
        }
    }

    private fun zwartePlaat(c: Canvas, r: Float) {
        c.drawCircle(r, r, r, Paint(glad).apply {
            shader = RadialGradient(r, r, r, intArrayOf(0xFF2B2E36.toInt(), 0xFF111216.toInt(), 0xFF060607.toInt()),
                floatArrayOf(0f, .5f, 1f), Shader.TileMode.CLAMP)
        })
        val groef = Paint(glad).apply { style = Paint.Style.STROKE; strokeWidth = max(.4f, r * .006f) }
        for (i in 0 until 26) {
            groef.color = Color.argb(if (i % 3 == 0) 18 else 8, 255, 255, 255)
            c.drawCircle(r, r, r * (.36f + i * .024f), groef)
        }
    }

    /** Het licht op de schijf. Staat stil terwijl hij eronder draait, zoals op een echte cd. */
    fun glans(vinyl: Boolean): Bitmap = eens("glans|$vinyl") {
        val maat = 420; val r = maat / 2f
        val uit = Bitmap.createBitmap(maat, maat, Bitmap.Config.ARGB_8888)
        val c = Canvas(uit)
        val (kl, st) = if (vinyl) {
            intArrayOf(0xFFFFFF, 0x24FFFFFF, 0xFFFFFF, 0xFFFFFF, 0x18FFFFFF, 0xFFFFFF, 0xFFFFFF) to
                floatArrayOf(0f, .06f, .12f, .5f, .56f, .62f, 1f)
        } else {
            intArrayOf(0xFFFFFF, 0xFFFFFF, 0x1FFF9AD0, 0x59FFFFFF, 0x269BE7FF, 0xFFFFFF, 0xFFFFFF, 0x1CA6FFCB, 0x40FFFFFF,
                0x22C7A6FF, 0xFFFFFF, 0xFFFFFF) to
                floatArrayOf(0f, .04f, .07f, .11f, .15f, .19f, .54f, .57f, .61f, .65f, .69f, 1f)
        }
        c.save()
        // Van 300 graden met de klok mee vanaf boven; op een plaat vanaf linksboven.
        c.rotate(if (vinyl) -45f else 210f, r, r)
        c.drawCircle(r, r, r * .99f, Paint(glad).apply { shader = SweepGradient(r, r, kl, st) })
        c.restore()
        c.drawCircle(r, r, r * .127f, Paint(glad).apply { xfermode = PorterDuffXfermode(PorterDuff.Mode.CLEAR) })
        uit
    }

    /** De achterkant van de hoes. Is er geen, dan een kaartje met de plaat erop. */
    fun achterkant(map: File, s: Stand, maat: Int, kl: Kleuren): Bitmap =
        eens("achter|${s.achter ?: "${s.album}|${s.artiest}|${kl.vol}"}|$maat") {
            // Een achterkant is breder dan hoog: in zijn geheel laten zien, met zijn eigen kleur eromheen.
            val b = laad(map, s.achter, maat)
            val uit = Bitmap.createBitmap(maat, maat, Bitmap.Config.ARGB_8888)
            val c = Canvas(uit)
            if (b != null) {
                val k = maat.toFloat() / max(b.width, b.height)
                val w = b.width * k; val h = b.height * k
                if (min(w, h) / maat > .84f) c.drawBitmap(vierkant(b, maat), 0f, 0f, glad)
                else {
                    c.drawBitmap(Bitmap.createScaledBitmap(waas(b), maat, maat, true), 0f, 0f, glad)
                    c.drawColor(0x66000000)
                    c.drawBitmap(b, null, RectF((maat - w) / 2, (maat - h) / 2, (maat + w) / 2, (maat + h) / 2), glad)
                }
            } else {
                // De hoes zelf, helemaal vervaagd en donker: zo hoort het kaartje bij de plaat en niet bij de achtergrond.
                c.drawBitmap(Bitmap.createScaledBitmap(waas(hoes(map, s.hoes, 96, kl)), maat, maat, true), 0f, 0f, glad)
                c.drawColor(0x8C000000.toInt())
                streepjes(c, maat, s.album + s.artiest)
                val p = Paint(glad).apply { color = Color.WHITE; isFakeBoldText = true; textSize = maat * .1f }
                var y = maat * .16f
                for (r in regels(s.album.ifEmpty { s.titel }, p, maat * .86f, 3)) { c.drawText(r, maat * .07f, y, p); y += maat * .115f }
                p.isFakeBoldText = false; p.textSize = maat * .075f; p.color = 0xD4FFFFFF.toInt()
                for (r in regels(s.artiest, p, maat * .86f, 2)) { c.drawText(r, maat * .07f, y, p); y += maat * .09f }
            }
            uit
        }

    /** Helemaal vervaagd, zonder blokken: klein maken, drie keer uitsmeren in beide richtingen. */
    private fun waas(b: Bitmap): Bitmap {
        val n = 40; val straal = 5
        val k = Bitmap.createScaledBitmap(b, n, n, true).copy(Bitmap.Config.ARGB_8888, true)
        var px = IntArray(n * n)
        k.getPixels(px, 0, n, 0, 0, n, n)
        repeat(6) { ronde ->
            val uit = IntArray(n * n)
            for (y in 0 until n) for (x in 0 until n) {
                var r = 0; var g = 0; var bl = 0
                for (d in -straal..straal) {
                    val p = if (ronde % 2 == 0) px[y * n + (x + d).coerceIn(0, n - 1)] else px[(y + d).coerceIn(0, n - 1) * n + x]
                    r += Color.red(p); g += Color.green(p); bl += Color.blue(p)
                }
                val m = 2 * straal + 1
                uit[y * n + x] = Color.rgb(r / m, g / m, bl / m)
            }
            px = uit
        }
        k.setPixels(px, 0, n, 0, 0, n, n)
        return k
    }

    /** Een streepjescode, zoals op elke cd uit die tijd. Voor elke plaat een andere. */
    private fun streepjes(c: Canvas, maat: Int, wat: String) {
        val m = maat / 100f
        val p = Paint().apply { color = 0xFFF4F2EC.toInt() }
        c.drawRect(7 * m, 80 * m, 37 * m, 94 * m, p)
        p.color = 0xFF14121A.toInt()
        var x = 10f; var zaad = wat.hashCode()
        while (x < 33) {
            val dik = .5f + (zaad and 3) * .35f
            c.drawRect(x * m, 82 * m, (x + dik) * m, 92 * m, p)
            zaad = zaad * 1103515245 + 12345
            x += dik + .6f + (zaad ushr 16 and 1) * .5f
        }
    }

    private fun regels(t: String, p: Paint, breed: Float, hoeveel: Int): List<String> {
        val uit = ArrayList<String>(); var rest = t.trim()
        while (rest.isNotEmpty() && uit.size < hoeveel) {
            var n = p.breakText(rest, true, breed, null)
            if (n < rest.length) {
                if (uit.size == hoeveel - 1) { uit.add(rest.take(max(1, n - 1)).trimEnd() + "…"); return uit }
                val spatie = rest.lastIndexOf(' ', n)
                if (spatie > 0) n = spatie
            }
            uit.add(rest.take(max(1, n)).trim()); rest = rest.drop(max(1, n)).trim()
        }
        return uit
    }

    // ── Het schermpje van de cd-speler ──────────────────────────────────────

    /** Letters van vijf bij zeven puntjes, zoals op een lcd-schermpje: per letter vijf kolommen, onderste bit boven. */
    private const val PUNTEN = "0000000000 00005F0000 0007000700 147F147F14 242A7F2A12 2313086462 3649562050 0008070300 001C224100 " +
        "0041221C00 2A1C7F1C2A 08083E0808 0080703000 0808080808 0000606000 2010080402 3E5149453E 00427F4000 7249494946 " +
        "2141494D33 1814127F10 2745454539 3C4A494931 4121110907 3649494936 464949291E 0036360000 0040340000 0008142241 " +
        "1414141414 0041221408 0201590906 3E415D594E 7C1211127C 7F49494936 3E41414122 7F4141413E 7F49494941 7F09090901 " +
        "3E41415173 7F0808087F 00417F4100 2040413F01 7F08142241 7F40404040 7F021C027F 7F0408107F 3E4141413E 7F09090906 " +
        "3E4151215E 7F09192946 2649494932 03017F0103 3F4040403F 1F2040201F 3F4038403F 6314081463 0304780403 6159494D43 " +
        "007F414100 0204081020 0041417F00 0402010204 4040404040 0003070800 2054547840 7F28444438 3844444428 384444287F " +
        "3854545418 00087E0902 18A4A49C78 7F08040478 00447D4000 2040403D00 7F10284400 00417F4000 7C04780478 7C08040478 " +
        "3844444438 FC18242418 18242418FC 7C08040408 4854545424 04043F4424 3C4040207C 1C2040201C 3C4030403C 4428102844 " +
        "4C9090907C 4464544C44 0008364100 0000770000 0041360800 0201020402"
    private val letters: List<IntArray> by lazy {
        PUNTEN.split(' ').map { h -> IntArray(5) { h.substring(it * 2, it * 2 + 2).toInt(16) } }
    }

    /** Tekst als puntjes. Null als er letters in zitten die zo'n schermpje niet kent (dan gewone letters). */
    fun lcd(t: String, breed: Int, hoog: Int, inkt: Int): Bitmap = eens("lcd|$t|$breed|$hoog") {
        val uit = Bitmap.createBitmap(max(1, breed), max(1, hoog), Bitmap.Config.ARGB_8888)
        val c = Canvas(uit); val p = Paint(glad).apply { color = inkt }
        val kaal = Normalizer.normalize(t, Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "")
            .replace('’', '\'').replace('‘', '\'').replace('“', '"').replace('”', '"').replace('–', '-').replace('·', '-')
            .replace("ß", "ss").replace("ø", "o").replace("Ø", "O").replace("æ", "ae").replace("Æ", "Ae").replace("…", "...")
        if (kaal.any { it.code < 32 || it.code > 126 }) {
            p.textSize = hoog * .92f; p.isFakeBoldText = true
            c.drawText(regels(t, p, breed.toFloat(), 1).firstOrNull() ?: "", 0f, hoog * .8f, p)
            return@eens uit
        }
        fun kolommen(s: String): List<Int> = s.flatMap { ch ->
            val k = letters[ch.code - 32].toList()
            val smal = if (ch == ' ') listOf(0, 0) else k.dropWhile { it == 0 }.dropLastWhile { it == 0 }
            smal + 0
        }
        // Acht rijen: zeven voor de letter, één voor de staart van een g of een y. Een lange naam eerst iets kleiner.
        val stap = (breed / kolommen(kaal).size.coerceAtLeast(1).toFloat()).coerceIn(hoog / 8f * .66f, hoog / 8f)
        val op = (hoog - 8 * stap) / 2
        val past = (breed / stap).toInt()
        var tekst = kaal
        if (kolommen(tekst).size > past) {
            while (tekst.isNotEmpty() && kolommen("$tekst..").size > past) tekst = tekst.dropLast(1)
            tekst = tekst.trimEnd() + ".."
        }
        kolommen(tekst).forEachIndexed { x, bits ->
            for (y in 0 until 8) if (bits shr y and 1 == 1) c.drawCircle((x + .5f) * stap, op + (y + .5f) * stap, stap * .46f, p)
        }
        uit
    }
}
