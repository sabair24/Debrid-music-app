package com.debridmusic.app.widget

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
import androidx.annotation.RequiresApi
import androidx.core.app.NotificationCompat
import com.debridmusic.app.R
import com.ryanheise.audioservice.AudioServicePlugin
import kotlin.math.min
import kotlin.math.roundToInt

/** Eén van de vijf in de lijst met widgets. Pas vanaf Android 12 aangezet (`bool/widget_kan`): daaronder schaalt niets. */
@RequiresApi(Build.VERSION_CODES.S)
sealed class MuziekWidget : AppWidgetProvider() {
    override fun onUpdate(c: Context, m: AppWidgetManager, ids: IntArray) {
        // Ook na een update van de app en na een herstart van de gsm: dan weet dit proces niet wat er getekend stond.
        ids.forEach { WidgetTekenaar.vergeet(it) }
        val klaar = goAsync()
        WidgetTekenaar.teken(c) {
            Handler(Looper.getMainLooper()).post { if (moetVragen(c)) vraagEnTeken(c, klaar) else klaar.finish() }
        }
        WidgetBrug.aantalGewijzigd(c)
    }

    override fun onAppWidgetOptionsChanged(c: Context, m: AppWidgetManager, id: Int, o: Bundle) {
        val klaar = goAsync()
        WidgetTekenaar.teken(c) { klaar.finish() }
        WidgetBrug.aantalGewijzigd(c)
    }

    override fun onDeleted(c: Context, ids: IntArray) {
        ids.forEach { WidgetTekenaar.vergeet(it) }
        WidgetBrug.aantalGewijzigd(c)
    }
}

@RequiresApi(Build.VERSION_CODES.S) class WidgetHoes : MuziekWidget()
@RequiresApi(Build.VERSION_CODES.S) class WidgetZwevend : MuziekWidget()
@RequiresApi(Build.VERSION_CODES.S) class WidgetOpkomst : MuziekWidget()
@RequiresApi(Build.VERSION_CODES.S) class WidgetBalk : MuziekWidget()
@RequiresApi(Build.VERSION_CODES.S) class WidgetDiscman : MuziekWidget()

/**
 * Toont de widget wat een speaker speelt, en hoort de app daar niets meer van? Op mobiele data niet uit zichzelf (Saber,
 * 02-11-2026: "Helemaal stil"); een tik vraagt het daar wel.
 */
@RequiresApi(Build.VERSION_CODES.S)
private fun moetVragen(c: Context) = WidgetOpslag.stand(c)?.waar != null && !WidgetBrug.volgt && opWifi(c)

/**
 * Is er wifi of een kabel die niet per MB telt? Uit de lijst van alle netwerken: van een app die net nog sliep, houdt
 * Android het actieve netwerk nog even achter, en dan leek mobiel "onbekend" (emulator, 28-12-2026).
 */
private fun opWifi(c: Context): Boolean {
    val cm = c.getSystemService(ConnectivityManager::class.java) ?: return false
    @Suppress("DEPRECATION")
    return cm.allNetworks.any { n ->
        val k = cm.getNetworkCapabilities(n) ?: return@any false
        k.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) &&
            (k.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) || k.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET))
    }
}

@RequiresApi(Build.VERSION_CODES.S)
private fun vraagEnTeken(c: Context, klaar: BroadcastReceiver.PendingResult) =
    WidgetBrug.ververs(c) { WidgetTekenaar.teken(c) { klaar.finish() } }

/**
 * Een tik op een widget. Eerst meteen tonen wat er hoort te gebeuren, dan pas de speler vragen: het antwoord van een
 * speaker aan de andere kant van het huis mag geen halve seconde stilte op je scherm zijn. De echte stand komt daarna.
 */
@RequiresApi(Build.VERSION_CODES.S)
class WidgetKnop : BroadcastReceiver() {
    companion object {
        const val ACTIE = "com.debridmusic.app.WIDGET"
        const val KNOP = "knop"

        /** Eén tik zet het hoogstens zoveel harder: een misser mag de speaker niet op 100 zetten (lib/widget_stand.dart). */
        private const val TIK = 20

        fun volumeNaTik(nu: Int, vakje: Int): Int = if (vakje <= 1 && nu <= 10) 0 else min(vakje * 10, nu + TIK).coerceIn(0, 100)
    }

    override fun onReceive(context: Context, intent: Intent) {
        val c = context.applicationContext
        val knop = intent.getStringExtra(KNOP) ?: return
        val st = WidgetOpslag.stand(c)
        val args = HashMap<String, Any?>()
        if (intent.hasExtra("plek")) args["plek"] = intent.getIntExtra("plek", -1)
        if (intent.hasExtra("vakje")) args["vakje"] = intent.getIntExtra("vakje", 0)
        for (k in arrayOf("titel", "sleutel")) intent.getStringExtra(k)?.let { args[k] = it }
        when (knop) {
            "kijk" -> return if (moetVragen(c)) vraagEnTeken(c, goAsync()) else teken(c)
            "omdraaien" -> { WidgetOpslag.draaiOm(c, !WidgetOpslag.omgedraaid(c)); return teken(c) }
            "volume", "harder", "zachter" -> if (st?.volume == null) { gsmVolume(c, knop, args["vakje"] as? Int); return teken(c) }
        }
        // De cd draaide nog, maar Android had de app al afgesloten: dan is er niets te pauzeren, en hoeft ze niet te starten.
        if (knop == "pauze" && st != null && st.waar == null && !WidgetBrug.leeft) {
            WidgetOpslag.bewaar(c, st.met(System.currentTimeMillis(), "speelt" to false))
            return teken(c)
        }
        vooruit(c, st, knop, args)
        // Staat de app stil op de achtergrond, dan houdt [WidgetDienst] haar wakker tot de knop zijn werk deed.
        if (WidgetBrug.wakker && WidgetBrug.stuur(c, knop, args)) return teken(c)
        if (!WidgetBrug.leeft) WidgetOpslag.melding = "Even starten…"
        teken(c)
        WidgetDienst.start(c, knop, args)
    }

    private fun teken(c: Context) {
        val klaar = goAsync()
        WidgetTekenaar.teken(c) { klaar.finish() }
    }

    private fun gsmVolume(c: Context, knop: String, vakje: Int?) {
        val a = c.getSystemService(AudioManager::class.java) ?: return
        try {
            if (vakje == null) {
                a.adjustStreamVolume(AudioManager.STREAM_MUSIC,
                    if (knop == "harder") AudioManager.ADJUST_RAISE else AudioManager.ADJUST_LOWER, 0)
            } else {
                val max = a.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                a.setStreamVolume(AudioManager.STREAM_MUSIC,
                    (volumeNaTik(WidgetTekenaar.gsmVolume(c), vakje) * max / 100f).roundToInt(), 0)
            }
        } catch (e: SecurityException) {
            // Niet storen kan dit weigeren; dan blijft het zoals het was.
        }
    }

    /** Alvast tonen wat er hoort te gebeuren. */
    private fun vooruit(c: Context, st: Stand?, knop: String, args: Map<String, Any?>) {
        if (st == null) return
        val nu = System.currentTimeMillis()
        val nieuw = when (knop) {
            // Een speler die nog moet starten, speelt nog niet: dan geen draaiende cd zonder geluid.
            "speel" -> if (WidgetBrug.leeft) st.met(nu, "speelt" to true) else null
            "pauze" -> st.met(nu, "speelt" to false)
            "shuffle" -> st.met(nu, "shuffle" to !st.shuffle)
            "herhaal" -> st.met(nu, "herhaal" to when (st.herhaal) { "off" -> "all"; "all" -> "one"; else -> "off" })
            "hart" -> st.hart?.let { st.met(nu, "hart" to !it) }
            "harder" -> st.volume?.let { st.met(nu, "volume" to min(100, it + 5)) }
            "zachter" -> st.volume?.let { st.met(nu, "volume" to (it - 5).coerceAtLeast(0)) }
            "volume" -> st.volume?.let { st.met(nu, "volume" to volumeNaTik(it, args["vakje"] as? Int ?: 0)) }
            else -> null
        }
        if (nieuw != null) WidgetOpslag.bewaar(c, nieuw)
    }
}

/**
 * De speler starten zonder scherm, door een tik op de widget terwijl de app niet draait; of haar wakker houden als ze op de
 * achtergrond stilstond.
 *
 * Een voorgronddienst, en meteen: Android bevriest een app op de achtergrond na een paar seconden, en de muziek begint pas
 * als de wachtrij terug is. Zodra de speler zelf op de voorgrond staat (audio_service), is deze niet meer nodig.
 */
@RequiresApi(Build.VERSION_CODES.S)
class WidgetDienst : Service() {
    companion object {
        private const val KANAAL = "widget"
        private const val MELDING = 4720
        private const val HOOGSTENS_MS = 25_000L
        private const val NAZORG_MS = 8_000L

        fun start(c: Context, knop: String, args: Map<String, Any?>) {
            val i = Intent(c, WidgetDienst::class.java).putExtra(WidgetKnop.KNOP, knop)
            args.forEach { (k, v) -> if (v is Int) i.putExtra(k, v) else i.putExtra(k, "$v") }
            try {
                c.startForegroundService(i)
            } catch (e: Exception) {
                Log.w("MuziekWidget", "dienst geweigerd: ${e.javaClass.simpleName}")
                if (!WidgetBrug.stuur(c, knop, args)) WidgetBrug.zeg(c, "Open de app om te beginnen", 6000)
            }
        }
    }

    private val hoofd = Handler(Looper.getMainLooper())

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startForeground(MELDING, melding(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        val knop = intent?.getStringExtra(WidgetKnop.KNOP)
        if (knop == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        val args = HashMap<String, Any?>()
        intent.extras?.keySet()?.forEach { k -> @Suppress("DEPRECATION") if (k != WidgetKnop.KNOP) args[k] = intent.extras?.get(k) }
        hoofd.removeCallbacksAndMessages(null)
        hoofd.postDelayed({ WidgetBrug.zeg(this, null); stopSelf() }, HOOGSTENS_MS)
        try {
            AudioServicePlugin.getFlutterEngine(applicationContext)
            WidgetBrug.stuur(this, knop, args) {
                hoofd.removeCallbacksAndMessages(null)
                hoofd.postDelayed({ stopSelf() }, NAZORG_MS)
            }
        } catch (e: Throwable) {
            Log.w("MuziekWidget", "starten: $e")
            WidgetBrug.zeg(this, "Open de app om te beginnen", 6000)
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        hoofd.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    private fun melding(): Notification {
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(KANAAL, "Starten vanaf de widget", NotificationManager.IMPORTANCE_MIN))
        return NotificationCompat.Builder(this, KANAAL).setSmallIcon(R.drawable.ic_launcher_monochrome)
            .setContentTitle("Muziek starten…").setPriority(NotificationCompat.PRIORITY_MIN).setSilent(true).build()
    }
}
