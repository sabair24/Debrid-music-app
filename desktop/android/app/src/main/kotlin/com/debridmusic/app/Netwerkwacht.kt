package com.debridmusic.app

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

/**
 * Elke netwerkwissel naar Dart (lib/netwerkwissel.dart), zodat de app meteen een ander adres van de pc kiest.
 *
 * **Waarom.** Stap 4 van "verbinden zoals Roon ARC" (14-10-2026). Saber: "als ik het huis verlaat … heb ik ineens geen
 * internet meer". De app merkte een wissel pas als een verzoek vastliep — een poll per vijftien seconden, met dertig
 * seconden geduld per verzoek. Nu zegt Android het zelf.
 *
 * **Niet in MainActivity.** De app draait ook zonder scherm: op de Shield start [OntvangerDienst] de engine. Daarom sluit
 * wie de engine in handen heeft het kanaal aan ([sluitAan]), met alleen de applicatiecontext. Een gsm die via Android
 * Auto of een mediaknop begint, krijgt zijn engine van audio_service; daar is MainActivity de eerste die het kan, en
 * vraagt Dart het opnieuw zodra de app in beeld komt.
 */
object Netwerkwacht {
    private val hoofd = Handler(Looper.getMainLooper())

    /** Waar de wissels heen gaan, of null zolang Dart niet luistert. Alleen op de hoofddraad. */
    private var oor: EventChannel.EventSink? = null
    private var geregistreerd = false

    /** Per netwerk de laatst gemelde stand, zodat alleen een ECHTE wissel een melding wordt. */
    private val laatste = HashMap<String, String>()

    /** Wat er nu is, voor wie begint te luisteren ([watErNuIs]). Alleen op de hoofddraad. */
    private var standaardNu: Map<String, Any>? = null
    private val fysiekNu = LinkedHashMap<String, Map<String, Any>>()

    /**
     * Het kanaal op deze engine. Nog eens op dezelfde engine (een nieuwe Activity, of het scherm dat er na
     * [OntvangerDienst] bij komt) is onschuldig: Dart luistert al, en zijn [oor] blijft gelden.
     */
    fun sluitAan(context: Context, boodschapper: BinaryMessenger) {
        val app = context.applicationContext
        EventChannel(boodschapper, "debridmusic/netwerk").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                oor = events
                // Bij de eerste luisteraar is dit leeg en meldt Android het zelf, na het registreren. Daarna (een nieuwe
                // engine in hetzelfde proces) niet meer: Dart nam dan de eerste echte wissel voor de beginstand.
                watErNuIs().forEach { events?.success(it) }
                registreer(app)
            }

            override fun onCancel(arguments: Any?) {
                oor = null
            }
        })
    }

    private fun watErNuIs(): List<Map<String, Any>> = listOfNotNull(standaardNu) + fysiekNu.values

    /** Een verdwenen fysiek netwerk blijft alleen staan als er geen enkel over is: dat is dan wat er te melden valt. */
    private fun onthoud(bericht: Map<String, Any>) {
        val soort = bericht["soort"] as String
        if (!soort.startsWith("fysiek")) {
            standaardNu = bericht
            return
        }
        val netwerk = bericht["netwerk"] as String
        fysiekNu.remove(netwerk)
        fysiekNu.values.removeAll { it["soort"] == "fysiek-weg" }
        if (soort != "fysiek-weg" || fysiekNu.isEmpty()) fysiekNu[netwerk] = bericht
    }

    private fun meld(soort: String, netwerk: Network?, caps: NetworkCapabilities?, lp: LinkProperties?) {
        val transport = when {
            caps == null -> "onbekend"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> "vpn"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "mobiel"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "kabel"
            else -> "anders"
        }
        val gevalideerd = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) ?: false
        val adressen = lp?.linkAddresses?.joinToString(",") { it.address.hostAddress ?: "" } ?: ""
        val sleutel = soort.substringBefore('-') + "|" + (netwerk?.toString() ?: "")
        val stand = "$soort|$transport|$gevalideerd|$adressen"
        synchronized(laatste) {
            if (laatste[sleutel] == stand) return
            laatste[sleutel] = stand
        }
        val bericht = mapOf(
            "soort" to soort,
            "netwerk" to (netwerk?.toString() ?: ""),
            "transport" to transport,
            "gevalideerd" to gevalideerd,
        )
        hoofd.post {
            onthoud(bericht)
            oor?.success(bericht)
        }
    }

    /**
     * **Eén keer per proces**, met de applicatiecontext: [sluitAan] draait bij elke nieuwe Activity, en Android weigert
     * boven de honderd callbacks per app. Twee callbacks: het standaardnetwerk (met Tailscale aan is dat de VPN) en elk
     * fysiek netwerk met internet (wifi of mobiel eronder).
     *
     * **Alleen echte wissels.** onCapabilitiesChanged vuurt ook bij elke verandering in signaalsterkte; daarom wordt per
     * netwerk alleen soort + gevalideerd + adressen vergeleken.
     */
    private fun registreer(app: Context) {
        if (geregistreerd) return
        val cm = app.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return

        val standaard = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) =
                meld("standaard-beschikbaar", network, cm.getNetworkCapabilities(network), cm.getLinkProperties(network))
            override fun onLost(network: Network) = meld("standaard-weg", network, null, null)
            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) =
                meld("standaard-eigenschappen", network, caps, cm.getLinkProperties(network))
            override fun onLinkPropertiesChanged(network: Network, lp: LinkProperties) =
                meld("standaard-eigenschappen", network, cm.getNetworkCapabilities(network), lp)
        }
        val fysiek = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) =
                meld("fysiek-beschikbaar", network, cm.getNetworkCapabilities(network), cm.getLinkProperties(network))
            override fun onLost(network: Network) = meld("fysiek-weg", network, null, null)
        }
        try {
            // Is er nog niets (een Shield die na een stroomonderbreking sneller start dan de wifi), dan zwijgt Android tot
            // het eerste netwerk er is. Dat is een echte wissel; zonder deze regel nam Dart hem voor de beginstand.
            if (cm.activeNetwork == null) meld("standaard-weg", null, null, null)
            cm.registerDefaultNetworkCallback(standaard)
            // Zonder VPN: een NetworkRequest sluit VPN standaard uit, dus dit volgt wifi en mobiel.
            cm.registerNetworkCallback(
                NetworkRequest.Builder().addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET).build(),
                fysiek,
            )
            geregistreerd = true
        } catch (e: Exception) {
            // Zonder seintjes valt de app terug op wat er was: de poll van vijftien seconden.
        }
    }
}
