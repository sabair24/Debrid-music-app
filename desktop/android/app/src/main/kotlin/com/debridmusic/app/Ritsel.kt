package com.debridmusic.app

import android.content.Context
import android.media.AudioAttributes
import android.media.SoundPool
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Het papiergeluid bij het bladeren in een boekje (lib/boekje/ritsel.dart).
 *
 * Een SoundPool vraagt geen audiofocus: de muziek speelt gewoon door. Als bediengeluid volgt het de stille stand van de gsm.
 */
object Ritsel {
    private var pool: SoundPool? = null
    private val nummers = HashMap<String, Int>()

    fun sluitAan(context: Context, boodschapper: BinaryMessenger) {
        MethodChannel(boodschapper, "debridmusic/ritsel").setMethodCallHandler { call, result ->
            when (call.method) {
                "laad" -> {
                    val p = pool ?: SoundPool.Builder()
                        .setMaxStreams(3)
                        .setAudioAttributes(
                            AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                                .build()
                        )
                        .build().also { pool = it }
                    for (pad in call.arguments<List<String>>().orEmpty()) {
                        if (pad !in nummers) nummers[pad] = p.load(pad, 1)
                    }
                    result.success(null)
                }
                "speel" -> {
                    nummers[call.arguments<String>()]?.let { pool?.play(it, 1f, 1f, 1, 0, 1f) }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
