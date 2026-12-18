package com.debridmusic.app

import android.Manifest
import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognitionService
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Inspreken bij "Zeg wat je wil horen" (Saber, 16-12-2026): de spraakherkenning van het toestel zelf, dus gratis. Dart
 * regelt de rest (lib/inspraak.dart): de stilte, de melding en de muziek die zachter gaat.
 *
 * Alles op de hoofddraad: dat eist SpeechRecognizer, en de kanalen van Flutter komen daar ook op binnen.
 */
class Inspraak(private val activity: Activity, boodschapper: BinaryMessenger) {
    private var herkenner: SpeechRecognizer? = null
    private var oor: EventChannel.EventSink? = null
    private var naRecht: ((Boolean) -> Unit)? = null

    /** Welke beurt er loopt: een antwoord van een vorige telt niet meer. */
    private var beurt = 0

    private val kanaal = MethodChannel(boodschapper, "debridmusic/inspraak")

    init {
        EventChannel(boodschapper, "debridmusic/inspraak_hoort").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                oor = events
            }

            override fun onCancel(arguments: Any?) {
                oor = null
                weg()
            }
        })
        kanaal.setMethodCallHandler { call, result ->
            when (call.method) {
                // Kwam de app open via "Inspreken" op het icoon? Eén keer ja.
                "gevraagd" -> {
                    result.success(gevraagd)
                    gevraagd = false
                }
                "kan" -> result.success(SpeechRecognizer.isRecognitionAvailable(activity))
                "begin" -> {
                    val talen = call.argument<List<String>>("talen") ?: listOf("nl-NL")
                    val woorden = call.argument<List<String>>("woorden") ?: emptyList()
                    val stilte = call.argument<Int>("stilteMs") ?: 1500
                    metRecht { mag ->
                        if (mag) {
                            begin(talen, woorden, stilte)
                            result.success(null)
                        } else {
                            // Mag Android het nog eens vragen? Dan hoeft niemand naar de instellingen (Shield, 18-12-2026).
                            // Zonder antwoord (het venster ging weg) is dat ook zo: dan is er niets geweigerd.
                            val nogEens = zonderAntwoord ||
                                activity.shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO)
                            result.success(if (nogEens) "rechtnogeens" else "recht")
                        }
                    }
                }
                // Klaar met praten: geef wat je hebt.
                "stop" -> {
                    herkenner?.stopListening()
                    result.success(null)
                }
                "weg" -> {
                    weg()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Ging het venster van Android weg zonder ja of nee? Dan is de uitslag leeg. */
    private var zonderAntwoord = false

    private fun metRecht(dan: (Boolean) -> Unit) {
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            dan(true)
            return
        }
        naRecht?.invoke(false)
        naRecht = dan
        activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), KVRAAG)
    }

    /** Uit MainActivity.onRequestPermissionsResult. */
    fun rechtBeantwoord(code: Int, uitslag: IntArray) {
        if (code != KVRAAG) return
        val dan = naRecht ?: return
        naRecht = null
        zonderAntwoord = uitslag.isEmpty()
        dan(uitslag.isNotEmpty() && uitslag[0] == PackageManager.PERMISSION_GRANTED)
    }

    /** De app gaat uit beeld: niet blijven luisteren. */
    fun uitBeeld() {
        if (herkenner == null) return
        oor?.success(mapOf("soort" to "fout", "code" to "weg"))
        weg()
    }

    fun weg() {
        beurt++
        herkenner?.let {
            it.cancel()
            it.destroy()
        }
        herkenner = null
    }

    /**
     * De herkenning van Google als die er is: Samsungs eigen kent minder talen. Anders wat het toestel zelf kiest.
     */
    private fun dienst(): ComponentName? {
        val lijst = activity.packageManager.queryIntentServices(Intent(RecognitionService.SERVICE_INTERFACE), 0)
        return lijst.firstOrNull { it.serviceInfo.packageName == "com.google.android.googlequicksearchbox" }
            ?.let { ComponentName(it.serviceInfo.packageName, it.serviceInfo.name) }
    }

    private fun begin(talen: List<String>, woorden: List<String>, stilte: Int, opnieuw: Boolean = true) {
        weg()
        val mijn = beurt
        val taal = talen.first()
        val h = dienst().let {
            if (it == null) SpeechRecognizer.createSpeechRecognizer(activity)
            else SpeechRecognizer.createSpeechRecognizer(activity, it)
        }
        herkenner = h
        h.setRecognitionListener(object : RecognitionListener {
            private fun zeg(wat: Map<String, Any?>) {
                if (mijn == beurt) oor?.success(wat)
            }

            private fun gehoord(b: Bundle?, klaar: Boolean) {
                val l = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION) ?: arrayListOf()
                if (l.isEmpty() && !klaar) return
                zeg(mapOf("soort" to "woorden", "tekst" to (l.firstOrNull() ?: ""), "ook" to l.drop(1), "klaar" to klaar))
            }

            override fun onReadyForSpeech(params: Bundle?) = zeg(mapOf("soort" to "luistert"))
            override fun onBeginningOfSpeech() {}
            override fun onRmsChanged(rmsdB: Float) =
                zeg(mapOf("soort" to "niveau", "waarde" to ((rmsdB + 2f) / 12f).coerceIn(0f, 1f).toDouble()))

            override fun onBufferReceived(buffer: ByteArray?) {}
            override fun onEndOfSpeech() {}
            override fun onEvent(eventType: Int, params: Bundle?) {}
            override fun onPartialResults(partialResults: Bundle?) = gehoord(partialResults, false)
            override fun onResults(results: Bundle?) = gehoord(results, true)

            override fun onError(error: Int) {
                if (mijn != beurt) return
                // Vlaams niet op dit toestel: gewoon Nederlands. Bezig van een vorige keer: één keer opnieuw.
                val taalFout = Build.VERSION.SDK_INT >= 31 &&
                    (error == SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED || error == SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE)
                if (taalFout && talen.size > 1) return begin(talen.drop(1), woorden, stilte, opnieuw)
                if (error == SpeechRecognizer.ERROR_RECOGNIZER_BUSY && opnieuw) return begin(talen, woorden, stilte, false)
                zeg(mapOf("soort" to "fout", "code" to when (error) {
                    SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "niets"
                    // Wij mogen de microfoon (zie metRecht): dan is het de herkenner die niet mag.
                    SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "herkenner"
                    SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT, SpeechRecognizer.ERROR_SERVER -> "net"
                    SpeechRecognizer.ERROR_AUDIO -> "microfoon"
                    else -> if (taalFout) "taal" else "fout $error"
                }))
            }
        })
        h.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, taal)
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 4)
            putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, activity.packageName)
            putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, stilte.toLong())
            putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS, stilte.toLong())
            // Namen van je artiesten, lijsten en kamers: een hint, geen belofte.
            if (Build.VERSION.SDK_INT >= 33 && woorden.isNotEmpty()) {
                putStringArrayListExtra(RecognizerIntent.EXTRA_BIASING_STRINGS, ArrayList(woorden))
            }
        })
    }

    /** Je koos "Inspreken" op het icoon. Dart haalt het op met "gevraagd": nu, of zodra het scherm er staat. */
    fun vanBuiten() {
        gevraagd = true
        kanaal.invokeMethod("nu", null)
    }

    companion object {
        private const val KVRAAG = 7161
        const val ACTIE = "com.debridmusic.app.INSPREKEN"
        private var gevraagd = false

        /** "Inspreken" bij lang drukken op het icoon (Saber, 16-12-2026: ook "buiten de app"). */
        fun zetSnelkoppeling(context: Context) {
            if (Build.VERSION.SDK_INT < 25) return
            try {
                val beheer = context.getSystemService(ShortcutManager::class.java) ?: return
                if (!SpeechRecognizer.isRecognitionAvailable(context)) {
                    beheer.removeAllDynamicShortcuts()
                    return
                }
                beheer.dynamicShortcuts = listOf(
                    ShortcutInfo.Builder(context, "inspreken")
                        .setShortLabel("Inspreken")
                        .setLongLabel("Zeg wat je wil horen")
                        .setIcon(Icon.createWithResource(context, R.drawable.snel_microfoon))
                        .setIntent(Intent(context, MainActivity::class.java).setAction(ACTIE))
                        .build())
            } catch (_: Exception) {
                // Dan zonder: de microfoon in de app zelf blijft.
            }
        }
    }
}
