package com.debridmusic.app.widget

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Wat er speelt, zoals Dart het stuurde (`WidgetStand.toMap` in lib/widget_stand.dart). Staat op schijf: de widget moet
 * ook te tekenen zijn als de app niet draait.
 */
internal class Stand(private val j: JSONObject) {
    class Regel(val plek: Int, val titel: String, val artiest: String, val hoes: String?)
    class Plaat(val sleutel: String, val titel: String, val hoes: String?)

    val sleutel: String = j.optString("sleutel")
    val titel: String = j.optString("titel")
    val artiest: String = j.optString("artiest")
    val album: String = j.optString("album")
    val speelt = j.optBoolean("speelt")
    val positieMs = j.optLong("positieMs")
    val duurMs = j.optLong("duurMs")
    val op = j.optLong("op")
    val shuffle = j.optBoolean("shuffle")
    val herhaal: String = j.optString("herhaal", "off")
    val volume: Int? = if (j.isNull("volume")) null else j.optInt("volume")
    val hart: Boolean? = if (j.isNull("hart")) null else j.optBoolean("hart")
    val waar = tekst(j, "waar")
    val fout = tekst(j, "fout")
    val radio = j.optBoolean("radio")
    val vinyl = j.optBoolean("vinyl")
    val hoes = tekst(j, "hoes")
    val schijf = tekst(j, "schijf")
    val achter = tekst(j, "achter")
    val straks = lijst("straks") { Regel(it.optInt("plek"), it.optString("titel"), it.optString("artiest"), tekst(it, "hoes")) }
    val platen = lijst("platen") { Plaat(it.optString("sleutel"), it.optString("titel"), tekst(it, "hoes")) }

    private fun tekst(o: JSONObject, k: String): String? = if (o.isNull(k)) null else o.optString(k).ifEmpty { null }

    private fun <T> lijst(k: String, maak: (JSONObject) -> T): List<T> {
        val a: JSONArray = j.optJSONArray(k) ?: return emptyList()
        return (0 until a.length()).mapNotNull { a.optJSONObject(it) }.map(maak)
    }

    /**
     * Speelt het nu nog? Zolang de app wakker is, zegt zij het. Is ze dat niet meer en is het nummer al voorbij, dan niet:
     * anders draait de cd door nadat Android de app afsloot of bevroor. En op de gsm zelf speelt er niets zonder de speler.
     */
    fun speeltNu(nu: Long): Boolean = speelt && (WidgetBrug.volgt ||
        nu >= op - 60_000 && nu < eindeMs() && (waar != null || WidgetBrug.leeft))

    /** Tot wanneer deze stand kan kloppen, met wat speling voor een trage wissel. */
    fun eindeMs(): Long = op + SPELING + if (duurMs > 0) (duurMs - positieMs).coerceAtLeast(0) else ZONDER_LENGTE

    fun plek(nu: Long): Long {
        val p = positieMs + if (speeltNu(nu)) (nu - op).coerceAtLeast(0) else 0
        return if (duurMs > 0) p.coerceIn(0, duurMs) else p.coerceAtLeast(0)
    }

    /** Niets te tonen: er is geen nummer, of het staat al een half uur stil. */
    fun leeg(nu: Long): Boolean = sleutel.isEmpty() || (!speeltNu(nu) && nu - op > LEEG_NA)

    /** Zoals het straks waarschijnlijk is, vast getoond voor Dart antwoordt. */
    fun met(nu: Long, vararg anders: Pair<String, Any>): Stand {
        val n = JSONObject(j.toString())
        n.put("positieMs", plek(nu)).put("op", nu)
        anders.forEach { (k, v) -> n.put(k, v) }
        return Stand(n)
    }

    override fun toString() = j.toString()

    companion object {
        const val SPELING = 30_000L
        const val ZONDER_LENGTE = 15 * 60_000L
        const val LEEG_NA = 30 * 60_000L
    }
}

internal object WidgetOpslag {
    private const val STAND = "stand"
    private const val OM = "omgedraaid"

    private fun vk(c: Context): SharedPreferences = c.getSharedPreferences("muziekwidget", Context.MODE_PRIVATE)

    fun map(c: Context): File = File(c.filesDir, "widgetbeelden").apply { mkdirs() }

    @Volatile private var laatst: Stand? = null

    fun stand(c: Context): Stand? = laatst ?: try {
        vk(c).getString(STAND, null)?.let { Stand(JSONObject(it)) }?.also { laatst = it }
    } catch (e: Exception) {
        null
    }

    fun bewaar(c: Context, s: Stand) {
        // Een ander nummer begint weer met de cd, niet met zijn achterkant.
        if (s.sleutel != stand(c)?.sleutel && omgedraaid(c)) draaiOm(c, false)
        laatst = s
        vk(c).edit().putString(STAND, s.toString()).apply()
    }

    fun omgedraaid(c: Context) = vk(c).getBoolean(OM, false)
    fun draaiOm(c: Context, om: Boolean) = vk(c).edit().putBoolean(OM, om).apply()

    /** Een korte zin op de plek van de artiest: "Even starten…", of waarom iets niet kon. */
    @Volatile var melding: String? = null

    /** Wat er op de plek van de artiest komt in plaats van de artiest, of null. */
    fun zin(st: Stand): String? = melding ?: st.fout
}
