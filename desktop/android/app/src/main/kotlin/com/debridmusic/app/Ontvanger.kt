package com.debridmusic.app

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentCallbacks2
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationCompat
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * De Shield vindbaar houden terwijl hij slaapt, en hem wekken als er muziek naartoe gaat.
 *
 * **Waarom (Saber, 31-10-2026).** *"kunnen we ervoor zorgen dat de app de shield vindt ook al slaapt hij, zoals sonos
 * kan dit, en dan wekt hij de shield als ik er naar wil streamen"* — en: *"dat hij de app start en na het wekken muziek
 * begint te spelen"*.
 *
 * **Gemeten op de Shield, 31-10-2026** (13 uur in slaap, Doze diep, Android 11). Het netwerk van de Shield zelf blijft
 * aan: Cast, adb en Debrid Media (8123) antwoordden. Debrid Music (8124) niet: `dumpsys netpolicy` gaf voor deze app
 * `REJECT_ALL`, want hij stond als CACHED; Debrid Media stond op `fg svc` en kreeg `ALLOW_ALL`. Een voorgronddienst
 * houdt het netwerk van de app dus open in de slaap. Dat is wat deze dienst doet, en verder niets: de ontvanger zelf
 * blijft in Dart (lib/lan/cast_receiver.dart), net als de lijn naar de pc.
 *
 * Alleen op een televisie. Een gsm die altijd luistert, start muziek zodra iemand in huis een speaker kiest.
 *
 * **Terugkomen na een stop die niemand vroeg (Saber, 22-11-2026).** *"Ik zie tv in woonkamer niet meer? Vroeger zag ik
 * hem zelf als hij slaapt"*. Gemeten op de Shield (logcat): om 17:27:58 sloot de geheugenbewaker (lmkd) tijdens een
 * installatie een hele reeks processen tegelijk, ook deze app met zijn voorgronddienst ("prcp FGS"). Android plande de
 * herstart van de dienst (START_STICKY) en voerde die om 17:28:24 uit — maar stopte hem in dezelfde milliseconde weer:
 * "Stopping service due to app idle". Een herstarte dienst is eerst een gewone dienst, geen voorgronddienst, en die
 * mag een app die al uren op de achtergrond staat niet hebben. Om 17:30:33 ruimde Android het lege proces op, en de
 * Shield stond niet meer in de zones tot iemand de app opende.
 *
 * Daarom twee vangnetten. [onDestroy] plant een herstart met een wekker die ook in de slaap mag afgaan
 * (setAndAllowWhileIdle): Android geeft de app dan een paar seconden vrijstelling, en de dienst start als
 * voorgronddienst, zoals bij [start]. De wekker wekt alleen de processor, nooit het scherm. Stopt hij telkens meteen
 * weer, dan wacht hij langer ([herstartNa]). En [OntvangerWacht] kijkt elk kwartier of de dienst er nog is, voor een
 * stop waarbij Android [onDestroy] niet eens aanroept.
 */
class OntvangerDienst : Service() {

    companion object {
        private const val KANAAL = "ontvanger"
        private const val MELDING = 4712
        private const val WACHTER = 4713
        private const val HERSTART = 4714
        private const val VOORKEUR = "ontvanger"
        private const val SNEL_GESTOPT = "snelGestopt"
        private const val LOG = "DebridOntvanger"

        /** Hoe lang hij moet draaien om als "gewoon" te gelden; korter telt als een stop die meteen volgde. */
        private const val GEWOON_NA_MS = 10 * 60_000L

        /** Wachttijd voor de herstart, na zoveel stops op rij die kort na de start kwamen. */
        private val kHerstartNa = longArrayOf(5_000L, 30_000L, 5 * 60_000L, 15 * 60_000L)

        fun herstartNa(snelGestopt: Int): Long = kHerstartNa[snelGestopt.coerceIn(0, kHerstartNa.size - 1)]

        /** Is dit een televisie? Dezelfde vraag als in MainActivity ("isTv"). */
        fun isTv(context: Context): Boolean {
            val pm = context.packageManager
            return pm.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
                pm.hasSystemFeature("android.hardware.type.television")
        }

        /** Start de dienst, op een televisie. Nooit een fout: zonder dienst is de Shield alleen wakker te vinden. */
        fun start(context: Context) {
            if (!isTv(context)) return
            try {
                val i = Intent(context, OntvangerDienst::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(i)
                else context.startService(i)
            } catch (e: Exception) {
                // Bijvoorbeeld een start vanaf de achtergrond die Android weigert; bij de volgende start van de app opnieuw.
                Log.w(LOG, "starten geweigerd: ${e.javaClass.simpleName}")
            }
        }

        /** De wekker voor de herstart: dezelfde start als [start], als voorgronddienst. */
        private fun herstartWekker(context: Context): PendingIntent {
            val i = Intent(context, OntvangerDienst::class.java)
            val vlag = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                PendingIntent.getForegroundService(context, HERSTART, i, vlag)
            } else {
                PendingIntent.getService(context, HERSTART, i, vlag)
            }
        }

        /** Elk kwartier nakijken of de dienst er nog is ([OntvangerWacht]). Eén keer gepland is genoeg. */
        fun zetWachter(context: Context) {
            try {
                val js = context.getSystemService(JobScheduler::class.java) ?: return
                if (js.allPendingJobs.any { it.id == WACHTER }) return
                js.schedule(
                    JobInfo.Builder(WACHTER, ComponentName(context, OntvangerWacht::class.java))
                        .setPeriodic(15 * 60_000L)
                        .build()
                )
            } catch (e: Exception) {
                Log.w(LOG, "wachter niet gepland: ${e.javaClass.simpleName}")
            }
        }
    }

    private val hoofd = Handler(Looper.getMainLooper())
    @Volatile private var draait = false
    private var gestartOm = 0L

    override fun onCreate() {
        super.onCreate()
        val melding = maakMelding()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(MELDING, melding, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        } else {
            startForeground(MELDING, melding)
        }
        draait = true
        gestartOm = SystemClock.elapsedRealtime()
        Log.i(LOG, "dienst gestart")
        try {
            getSystemService(AlarmManager::class.java)?.cancel(herstartWekker(this))
        } catch (e: Exception) {
        }
        zetWachter(applicationContext)
        zorgVoorEngine()
    }

    /**
     * De Flutter-engine moet draaien, anders luistert er niemand op 8124.
     *
     * Na een herstart van de Shield of een update van de app is er geen scherm en dus geen engine. Dan start deze
     * dienst hem zelf, zonder scherm — dezelfde weg die audio_service neemt als Android Auto de app opent. Opent
     * iemand daarna de app, dan neemt MainActivity (een AudioServiceActivity) precies die engine over.
     *
     * Gooit audio_service de engine weg (zijn dienst stopt terwijl er geen scherm is), dan na drie seconden een nieuwe:
     * zolang deze dienst draait, moet de Shield te vinden zijn.
     */
    private fun zorgVoorEngine() {
        try {
            val nieuw = FlutterEngineCache.getInstance().get(AudioServicePlugin.getFlutterEngineId()) == null
            val engine = AudioServicePlugin.getFlutterEngine(applicationContext)
            val boodschapper = engine.dartExecutor.binaryMessenger
            registreerWekker(applicationContext, boodschapper)
            // Ook zonder scherm: valt de wifi weg of komt hij terug, dan kiest de app meteen opnieuw een adres van de pc.
            Netwerkwacht.sluitAan(applicationContext, boodschapper)
            // Zonder scherm registreert MainActivity niets, en dan antwoordt "isTv" niet: Dart zou denken dat dit
            // een gsm is en de ontvanger niet starten (lib/tv.dart). Komt het scherm later, dan zet MainActivity
            // zijn eigen, volledige versie van dit kanaal eroverheen.
            if (nieuw) registreerToestelZonderScherm(applicationContext, boodschapper)
            engine.addEngineLifecycleListener(object : FlutterEngine.EngineLifecycleListener {
                override fun onPreEngineRestart() {}
                override fun onEngineWillDestroy() {
                    hoofd.postDelayed({ if (draait) zorgVoorEngine() }, 3000)
                }
            })
        } catch (e: Exception) {
            // Geen engine: dan is de Shield pas te vinden als iemand de app opent, zoals vroeger.
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int = START_STICKY

    override fun onDestroy() {
        draait = false
        plantHerstart()
        super.onDestroy()
    }

    /**
     * Niemand stopt deze dienst met opzet: er is geen knop voor, en hij stopt zichzelf nooit. Een onDestroy komt dus van Android, en dan moet hij
     * terug (zie de uitleg bij de klasse). Na een gewone looptijd over vijf seconden; stopt hij telkens kort na de
     * start, dan langer, tot een kwartier, zodat een fout nooit een eindeloze reeks herstarts wordt.
     */
    private fun plantHerstart() {
        try {
            val vk = getSharedPreferences(VOORKEUR, Context.MODE_PRIVATE)
            val leefde = SystemClock.elapsedRealtime() - gestartOm
            val snel = if (leefde >= GEWOON_NA_MS) 0 else vk.getInt(SNEL_GESTOPT, 0)
            val wacht = herstartNa(snel)
            vk.edit().putInt(SNEL_GESTOPT, if (leefde >= GEWOON_NA_MS) 0 else snel + 1).apply()
            val wekker = getSystemService(AlarmManager::class.java) ?: return
            val wanneer = SystemClock.elapsedRealtime() + wacht
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                wekker.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, wanneer, herstartWekker(this))
            } else {
                wekker.set(AlarmManager.ELAPSED_REALTIME_WAKEUP, wanneer, herstartWekker(this))
            }
            Log.i(LOG, "dienst gestopt na ${leefde / 1000} s; herstart over ${wacht / 1000} s")
        } catch (e: Exception) {
            Log.w(LOG, "herstart niet gepland: ${e.javaClass.simpleName}")
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    /**
     * Het toestel heeft geheugen nodig: geef het door aan Dart, dat zijn caches loslaat (main.dart, `_Geheugendruk`).
     *
     * FlutterActivity doet dit ook, maar alleen als er een scherm is. Zonder scherm kreeg de app het nooit te horen, en
     * was afsluiten het enige wat Android overbleef: negen keer in een uur op 17-12-2026.
     */
    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        // Het scherm ging weg: dat meldt Flutter zelf al.
        if (level < ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW || level == ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN) return
        try {
            FlutterEngineCache.getInstance().get(AudioServicePlugin.getFlutterEngineId())
                ?.systemChannel?.sendMemoryPressureWarning()
        } catch (e: Exception) {
            Log.w(LOG, "geheugendruk niet doorgegeven: ${e.javaClass.simpleName}")
        }
    }

    private fun maakMelding(): Notification {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            if (nm != null && nm.getNotificationChannel(KANAAL) == null) {
                nm.createNotificationChannel(
                    NotificationChannel(KANAAL, "Muziek ontvangen", NotificationManager.IMPORTANCE_LOW).apply {
                        setShowBadge(false)
                    }
                )
            }
        }
        return NotificationCompat.Builder(this, KANAAL)
            .setContentTitle("DebridMusic")
            .setContentText("Klaar om muziek te ontvangen, ook als de Shield slaapt")
            .setSmallIcon(R.drawable.ic_launcher_monochrome)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setOngoing(true)
            .build()
    }
}

/**
 * Elk kwartier: draait [OntvangerDienst] nog? Zo niet, dan start hij opnieuw. Draait hij al, dan is [OntvangerDienst.start]
 * onschuldig (Android roept alleen onStartCommand aan) — dezelfde start die MainActivity bij elke opening doet.
 *
 * Het tweede vangnet naast de wekker uit onDestroy: voor een stop waarbij Android de dienst opruimt zonder onDestroy.
 * In de diepe slaap draait een taak pas in een onderhoudsvenster, dus dit kan langer duren dan een kwartier.
 */
class OntvangerWacht : JobService() {
    override fun onStartJob(params: JobParameters?): Boolean {
        OntvangerDienst.start(applicationContext)
        return false
    }

    override fun onStopJob(params: JobParameters?): Boolean = false
}

/**
 * Start [OntvangerDienst] na een herstart van de Shield, en na een update van de app (die sluit het proces af).
 * Zonder dit is de Shield na een stroomonderbreking pas weer te vinden als iemand de app opent.
 */
class OntvangerStart : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        when (intent?.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> OntvangerDienst.start(context)
        }
    }
}

/**
 * Het scherm aanzetten en de app vooraan, voor muziek die binnenkomt terwijl de Shield slaapt.
 *
 * **Het scherm.** Een wekslot met ACQUIRE_CAUSES_WAKEUP: op Android 11 (de Shield) zet dat het toestel aan zoals de
 * aan-knop van de afstandsbediening, en de Shield zet daarna zelf via HDMI-CEC de tv aan. Verouderd, maar de opvolger
 * (`setTurnScreenOn` op een activiteit) kan pas als die activiteit al mag starten — en dat is het tweede punt.
 *
 * **De app vooraan.** Android laat een app op de achtergrond geen scherm openen, tenzij hij "weergeven over andere
 * apps" mag. Debrid Media op dezelfde Shield doet het zo sinds juli (via adb gegeven); hier hetzelfde. Zonder die
 * toestemming speelt de muziek wel, maar blijft het startscherm van de Shield staan.
 *
 * Met de startopdracht van de launcher en NEW_TASK: is de app er al, dan komt zijn taak naar voren in plaats van een
 * tweede venster op dezelfde engine.
 */
object Wekker {
    fun slaapt(context: Context): Boolean {
        val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return false
        return !pm.isInteractive
    }

    fun magVoorgrond(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(context)

    @Suppress("DEPRECATION")
    fun wek(context: Context): Map<String, Any> {
        val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val sliep = pm != null && !pm.isInteractive
        if (sliep) {
            try {
                pm!!.newWakeLock(
                    PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP or
                        PowerManager.ON_AFTER_RELEASE,
                    "debridmusic:wekken"
                ).acquire(5_000)
            } catch (e: Exception) {
                // Niet kunnen wekken: dan speelt hij toch, en zet je de tv zelf aan.
            }
        }
        var vooraan = false
        try {
            val pkg = context.packageManager
            val start = pkg.getLeanbackLaunchIntentForPackage(context.packageName)
                ?: pkg.getLaunchIntentForPackage(context.packageName)
            if (start != null) {
                start.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
                context.startActivity(start)
                vooraan = true
            }
        } catch (e: Exception) {
            // Zie hierboven: de muziek gaat door, alleen het scherm blijft waar het was.
        }
        return mapOf(
            "sliep" to sliep,
            "wakker" to (pm?.isInteractive ?: true),
            "vooraan" to vooraan,
            "magVoorgrond" to magVoorgrond(context),
        )
    }
}

/** Het kanaal voor lib/wekker.dart. Zowel vanuit MainActivity als vanuit [OntvangerDienst] (zonder scherm). */
fun registreerWekker(context: Context, boodschapper: BinaryMessenger) {
    val app = context.applicationContext
    MethodChannel(boodschapper, "debridmusic/wekker").setMethodCallHandler { call, result ->
        when (call.method) {
            "slaapt" -> result.success(Wekker.slaapt(app))
            "magVoorgrond" -> result.success(Wekker.magVoorgrond(app))
            "wek" -> result.success(Wekker.wek(app))
            "ruimOp" -> {
                // Na het loslaten in Dart, en niet ervoor: alleen dan valt er iets op te ruimen.
                FlutterEngineCache.getInstance().get(AudioServicePlugin.getFlutterEngineId())
                    ?.dartExecutor?.notifyLowMemoryWarning()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }
}

/**
 * "debridmusic/device" voor een engine die zonder scherm startte ([OntvangerDienst], of de muziekwidget): alleen wat de app
 * dan vraagt (`isTv`, `deviceName`, `netsoort`). Dezelfde antwoorden als in MainActivity; die zet zijn eigen versie erover
 * zodra het scherm er is.
 */
internal fun registreerToestelZonderScherm(context: Context, boodschapper: BinaryMessenger) {
    val app = context.applicationContext
    MethodChannel(boodschapper, "debridmusic/device").setMethodCallHandler { call, result ->
        when (call.method) {
            "isTv" -> result.success(OntvangerDienst.isTv(app))
            "netsoort" -> result.success(netsoort(app))
            "deviceName" -> {
                // Zoals MainActivity.deviceName(): eerst de naam uit de instellingen ("Tv in woonkamer"), anders
                // merk en model. Een andere naam hier zou de zone na elke herstart van de Shield hernoemen.
                val gekozen = try {
                    Settings.Global.getString(app.contentResolver, Settings.Global.DEVICE_NAME)
                } catch (e: Exception) {
                    null
                }
                val model = Build.MODEL?.trim().orEmpty()
                val merk = Build.MANUFACTURER?.trim().orEmpty()
                result.success(
                    when {
                        !gekozen.isNullOrBlank() -> gekozen.trim()
                        model.isEmpty() -> merk.ifEmpty { "Android-toestel" }
                        merk.isEmpty() || model.startsWith(merk, ignoreCase = true) -> model
                        else -> "$merk $model"
                    }
                )
            }
            else -> result.notImplemented()
        }
    }
}
