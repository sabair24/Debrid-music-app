package com.debridmusic.app.widget

import android.app.Activity
import android.app.ActivityManager
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.util.Log
import androidx.annotation.RequiresApi
import androidx.core.app.AppComponentFactory
import androidx.core.content.ContextCompat
import com.debridmusic.app.Netwerkwacht
import com.debridmusic.app.OntvangerDienst
import com.debridmusic.app.registreerToestelZonderScherm
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/**
 * Tussen de speler (lib/widget_brug.dart) en de widgets. Alles hier op de hoofddraad.
 *
 * Draait de app niet, dan blijft een knop hier wachten tot Dart zich meldt (`klaar`).
 */
object WidgetBrug {
    private const val LOG = "MuziekWidget"
    private const val SCHERM = "scherm"
    private const val VERVERS = "ververs"

    /** Zo lang wacht [ververs] hoogstens: Android geeft wat de widget wakker maakt soms maar tien seconden. */
    private const val VERVERS_MS = 8_000L

    private class Opdracht(val knop: String, val args: Map<String, Any?>, val klaar: () -> Unit)

    private val hoofd = Handler(Looper.getMainLooper())
    private var kanaal: MethodChannel? = null
    private var motor: FlutterEngine? = null
    private var dartKlaar = false
    private val wachtend = ArrayDeque<Opdracht>()
    private var wacht: Wacht? = null

    /** Draait de speler, en zegt die dus zelf of er muziek is? */
    @Volatile internal var leeft = false
        private set

    /**
     * Staat de app op de voorgrond, met een scherm of met muziek? Anders bevriest Android haar en sluit het haar het
     * internet af ("Operation not permitted"): dan vindt een knop je pc niet, en merkt ze niet wat een speaker doet.
     */
    internal val wakker: Boolean get() {
        val p = ActivityManager.RunningAppProcessInfo()
        ActivityManager.getMyMemoryState(p)
        return p.importance <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND_SERVICE
    }

    /** Zegt de speler het zelf zodra er iets verandert? */
    internal val volgt get() = leeft && wakker

    private fun kan(c: Context) = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !OntvangerDienst.isTv(c)

    /** Het kanaal op [engine]. Nog eens op dezelfde (het scherm dat er later bij komt) is onschuldig. */
    fun sluitAan(context: Context, engine: FlutterEngine) {
        val c = context.applicationContext
        if (!kan(c) || engine === motor) return
        motor = engine
        dartKlaar = false
        leeft = false
        val k = MethodChannel(engine.dartExecutor.binaryMessenger, "debridmusic/widget")
        kanaal = k
        k.setMethodCallHandler { call, result -> vanDart(c, call, result) }
        engine.addEngineLifecycleListener(object : FlutterEngine.EngineLifecycleListener {
            override fun onPreEngineRestart() { dartKlaar = false }
            override fun onEngineWillDestroy() {
                if (motor !== engine) return
                motor = null; kanaal = null; dartKlaar = false; leeft = false
                wacht?.stop(c); wacht = null
                // De speler is weg: speelde er iets op dit toestel, dan nu niet meer.
                WidgetOpslag.stand(c)?.let { s ->
                    if (s.speelt && s.waar == null) WidgetOpslag.bewaar(c, s.met(System.currentTimeMillis(), "speelt" to false))
                }
                teken(c)
            }
        })
        // Was Dart er al eerder dan dit kanaal, dan is zijn `klaar` in het niets verdwenen.
        k.invokeMethod("aantal", aantallen(c), object : MethodChannel.Result {
            override fun success(r: Any?) = isKlaar(c)
            override fun error(a: String, b: String?, d: Any?) {}
            override fun notImplemented() {}
        })
    }

    /** Een engine die zonder scherm begon (de widget, Android Auto, een mediaknop). */
    internal fun sluitAanZonderScherm(context: Context) {
        val c = context.applicationContext
        if (OntvangerDienst.isTv(c)) return
        val e = FlutterEngineCache.getInstance().get(AudioServicePlugin.getFlutterEngineId()) ?: return
        if (e === motor) return
        // Zonder deze twee weet de speler niet of hij op mobiele data zit, en haalt hij de muziek toch van de pc
        // (Saber, 02-11-2026: "Buiten alleen gsm"). Komt het scherm later, dan zet MainActivity zijn versie erover.
        registreerToestelZonderScherm(c, e.dartExecutor.binaryMessenger)
        Netwerkwacht.sluitAan(c, e.dartExecutor.binaryMessenger)
        sluitAan(c, e)
    }

    @RequiresApi(Build.VERSION_CODES.S)
    private fun aantallenNu(c: Context): Map<String, Any> = mapOf(
        "map" to WidgetOpslag.map(c).path, "aantal" to WidgetTekenaar.aantal(c), "straks" to WidgetTekenaar.straks(c))

    private fun aantallen(c: Context): Map<String, Any> = if (kan(c)) aantallenNu(c) else mapOf("aantal" to 0)

    private fun teken(c: Context) {
        if (kan(c)) WidgetTekenaar.teken(c)
    }

    private fun vanDart(c: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "klaar" -> {
                result.success(aantallen(c))
                hoofd.post { isKlaar(c) }
            }
            "stand" -> {
                try {
                    WidgetOpslag.bewaar(c, Stand(JSONObject(call.arguments as Map<*, *>)))
                    leeft = true
                    teken(c)
                    wacht?.klok(c)
                } catch (e: Exception) {
                    Log.w(LOG, "stand: $e")
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun isKlaar(c: Context) {
        dartKlaar = true
        volg(c)
        while (true) stuurNu(c, wachtend.removeFirstOrNull() ?: break)
    }

    /** Er kwam een widget bij, er ging er een weg, of een kreeg een andere maat. */
    internal fun aantalGewijzigd(c: Context) = hoofd.post {
        if (dartKlaar) kanaal?.invokeMethod("aantal", aantallen(c))
        volg(c)
    }

    private fun volg(c: Context) {
        if (!kan(c)) return
        val nodig = dartKlaar && WidgetTekenaar.aantal(c) > 0
        if (nodig && wacht == null) wacht = Wacht().also { it.start(c) }
        if (!nodig) { wacht?.stop(c); wacht = null }
    }

    /**
     * Een knop naar de speler. False: er draait er geen, dan moet [WidgetDienst] hem eerst starten.
     * [klaar] als het antwoord er is.
     */
    internal fun stuur(context: Context, knop: String, args: Map<String, Any?>, klaar: () -> Unit = {}): Boolean {
        val c = context.applicationContext
        if (motor == null) sluitAanZonderScherm(c)
        if (motor == null) return false
        val o = Opdracht(knop, args, klaar)
        if (dartKlaar) stuurNu(c, o) else wachtend.add(o)
        return true
    }

    private val vragers = ArrayList<() -> Unit>()

    /**
     * Vraag de pc wat de gekozen speaker nu speelt, en start daarvoor de app als ze niet draait. [klaar] zodra de stand
     * er is: tot dan houdt de wekker van de widget haar wakker en op het netwerk, daarna bevriest Android haar weer.
     */
    internal fun ververs(context: Context, klaar: () -> Unit) {
        val c = context.applicationContext
        vragers.add(klaar)
        if (vragers.size > 1) return
        var gedaan = false
        val af = {
            if (!gedaan) {
                gedaan = true
                val l = vragers.toList()
                vragers.clear()
                l.forEach { it() }
            }
        }
        hoofd.postDelayed({ af() }, VERVERS_MS)
        try {
            if (motor == null) AudioServicePlugin.getFlutterEngine(c)
            if (!stuur(c, VERVERS, emptyMap()) { af() }) af()
        } catch (e: Throwable) {
            Log.w(LOG, "ververs: $e")
            af()
        }
    }

    private fun stuurNu(c: Context, o: Opdracht) {
        val k = kanaal ?: return o.klaar()
        k.invokeMethod("knop", o.args + ("knop" to o.knop), object : MethodChannel.Result {
            override fun success(r: Any?) {
                if (o.knop == VERVERS) return o.klaar()
                val reden = r as? String
                if (reden == SCHERM) {
                    zeg(c, null)
                    try {
                        c.startActivity(WidgetTekenaar.appIntent(c, o.knop))
                    } catch (e: Exception) {
                        zeg(c, "Open de app hiervoor", 5000)
                    }
                } else zeg(c, reden, 5000)
                o.klaar()
            }
            override fun error(a: String, b: String?, d: Any?) {
                if (o.knop != VERVERS) zeg(c, "Dat lukte niet", 5000)
                o.klaar()
            }
            override fun notImplemented() { o.klaar() }
        })
    }

    private val weg = Runnable { WidgetOpslag.melding = null }

    /** Een zin op de widget, op de plek van de artiest. */
    internal fun zeg(c: Context, zin: String?, hoeLang: Long = 0) {
        hoofd.removeCallbacksAndMessages(MELDING)
        if (WidgetOpslag.melding == zin) return
        WidgetOpslag.melding = zin
        teken(c)
        if (zin != null && hoeLang > 0) {
            hoofd.postAtTime({ weg.run(); teken(c) }, MELDING, android.os.SystemClock.uptimeMillis() + hoeLang)
        }
    }

    private val MELDING = Any()

    /** De app werd geopend door een knop van de widget die een scherm nodig heeft ("zones", "radio"). */
    fun vanScherm(activity: Activity, intent: Intent?) {
        if (intent?.action != WidgetKnop.ACTIE) return
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        val knop = intent.getStringExtra(WidgetKnop.KNOP) ?: return
        if (knop != "zones" && knop != "radio") return
        stuur(activity, knop, mapOf("open" to true))
    }

    /** Wat de widget moet weten zolang de speler draait: lader en batterij, scherm aan, volumeknoppen. */
    @RequiresApi(Build.VERSION_CODES.S)
    private class Wacht : BroadcastReceiver() {
        private var zuinig: Boolean? = null
        private var volume = -1

        fun start(c: Context) {
            ContextCompat.registerReceiver(c, this, IntentFilter().apply {
                addAction(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)
                addAction(Intent.ACTION_BATTERY_CHANGED)
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_SCREEN_OFF)
                addAction("android.media.VOLUME_CHANGED_ACTION")
            }, ContextCompat.RECEIVER_NOT_EXPORTED)
            klok(c)
        }

        fun stop(c: Context) {
            hoofd.removeCallbacksAndMessages(this)
            try { c.unregisterReceiver(this) } catch (e: Exception) {}
        }

        override fun onReceive(c: Context, i: Intent) {
            when (i.action) {
                Intent.ACTION_SCREEN_ON -> { WidgetTekenaar.tijd(c); klok(c) }
                Intent.ACTION_SCREEN_OFF -> hoofd.removeCallbacksAndMessages(this)
                "android.media.VOLUME_CHANGED_ACTION" -> {
                    val nu = WidgetTekenaar.gsmVolume(c)
                    if (nu != volume) { volume = nu; if (WidgetOpslag.stand(c)?.waar == null) teken(c) }
                }
                else -> WidgetTekenaar.zuinig(c).let { if (it != zuinig) { val eerst = zuinig == null; zuinig = it; if (!eerst) teken(c) } }
            }
        }

        /** Om de 15 seconden de balk, alleen met het scherm aan en muziek die speelt. */
        fun klok(c: Context) {
            hoofd.removeCallbacksAndMessages(this)
            if (WidgetOpslag.stand(c)?.speelt != true) return
            if (c.getSystemService(PowerManager::class.java)?.isInteractive != true) return
            hoofd.postAtTime({ WidgetTekenaar.tijd(c); klok(c) }, this, android.os.SystemClock.uptimeMillis() + 15_000)
        }
    }
}

/**
 * Android maakt hier elk onderdeel van de app aan. Start de muziekdienst zonder scherm (Android Auto, een mediaknop), dan
 * maakt die de Flutter-engine zelf; dit is de enige plek waar we het dan nog merken.
 */
@RequiresApi(Build.VERSION_CODES.P)
class MuziekOnderdelen : AppComponentFactory() {
    override fun instantiateServiceCompat(cl: ClassLoader, className: String, intent: Intent?): Service {
        val dienst = super.instantiateServiceCompat(cl, className, intent)
        if (className == "com.ryanheise.audioservice.AudioService") {
            // Na `onCreate`, dat de engine maakt, en voor het eerste bericht uit Dart: dat komt ook op deze draad binnen.
            Handler(Looper.getMainLooper()).post { WidgetBrug.sluitAanZonderScherm(dienst) }
        }
        return dienst
    }
}
