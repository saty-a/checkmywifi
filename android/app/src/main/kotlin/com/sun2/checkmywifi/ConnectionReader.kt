package com.sun2.checkmywifi

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.ProxyInfo
import android.net.Uri
import android.net.wifi.SupplicantState
import android.net.wifi.WifiInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

/**
 * Answers `readConnection` on the `com.sun2.checkmywifi/connection` channel:
 * what this device negotiated with the access point it is joined to, and what
 * Android itself concluded about that network.
 *
 * No Flutter plugin exposes any of this. The scan plugin reports what access
 * points advertise, which is a guess about the current link that depends on a
 * throttled scan cache; `WifiInfo.getCurrentSecurityType()` (API 31+) is the
 * security this connection actually uses.
 *
 * The Dart contract is `ConnectionSnapshot.fromMap`. Every key is optional: a
 * value Android will not give is left out, never filled with a default, and
 * each section is read on its own so one failure costs only its own keys.
 * Failures are listed under `errors`, one short line each.
 */
class ConnectionReader(context: Context) {

    private val appContext = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())

    /**
     * Reads on a worker thread (the Android 12+ path waits briefly for a
     * network callback) and replies on the main thread, as the channel
     * requires. The reply is always a map: an unexpected failure becomes an
     * `errors` entry rather than a platform exception.
     */
    fun read(result: MethodChannel.Result) {
        Thread({
            val map: Map<String, Any?> = try {
                readNow()
            } catch (t: Throwable) {
                hashMapOf(
                    "platform" to "android",
                    "sdkInt" to Build.VERSION.SDK_INT,
                    "errors" to listOf("read failed: ${describe(t)}"),
                )
            }
            mainHandler.post { result.success(map) }
        }, "spotsafe-connection-reader").start()
    }

    // allNetworks and WifiManager.connectionInfo are deprecated from API 31
    // but remain the only one-shot reads; the Android 12+ path prefers the
    // callback below and uses them only as fallbacks.
    @Suppress("DEPRECATION")
    private fun readNow(): Map<String, Any?> {
        val out = HashMap<String, Any?>()
        val errors = ArrayList<String>()
        out["platform"] = "android"
        out["sdkInt"] = Build.VERSION.SDK_INT

        val cm = appContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        val wm = appContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        if (cm == null) errors += "ConnectivityManager unavailable"

        // ── Which network is Wi-Fi, and what carries this app's traffic ─────
        var networksRead = false
        var wifiNetwork: Network? = null
        var wifiCaps: NetworkCapabilities? = null
        var defaultIsVpn = false
        if (cm != null) {
            try {
                val active = cm.activeNetwork
                val wifiCandidates = ArrayList<Pair<Network, NetworkCapabilities>>()
                var vpnSeen = false
                for (network in cm.allNetworks) {
                    val caps = cm.getNetworkCapabilities(network) ?: continue
                    when {
                        caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> vpnSeen = true
                        caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ->
                            wifiCandidates += network to caps
                    }
                }
                networksRead = true

                // The Wi-Fi network the default route uses first, then one that
                // is meant to reach the internet, then one Android validated.
                val chosen = wifiCandidates.maxByOrNull { (network, caps) ->
                    rankOf(network, caps, active)
                }
                wifiNetwork = chosen?.first
                wifiCaps = chosen?.second
                out["onWifi"] = chosen != null

                // Only the default network says whether *this app's* traffic
                // is tunnelled. Every VPN on the device is listed above,
                // including a work-profile or per-app VPN that carries none of
                // it, so a VPN merely being listed is not reported as active.
                val activeCaps = active?.let { cm.getNetworkCapabilities(it) }
                if (activeCaps != null) {
                    out["defaultRoute"] = routeOf(activeCaps)
                    val tunnelled = activeCaps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
                    defaultIsVpn = tunnelled
                    out["vpnActive"] = tunnelled
                    out["vpnEvidence"] = when {
                        tunnelled ->
                            "Android routes this app's traffic through a VPN " +
                                "(its default network has TRANSPORT_VPN)."
                        vpnSeen ->
                            "Android's default network for this app is not a VPN. " +
                                "A VPN is connected on this device but does not " +
                                "carry this app's traffic, for example a " +
                                "work-profile or per-app VPN."
                        else -> "Android's default network for this app is not a VPN."
                    }
                }
            } catch (e: Exception) {
                errors += "networks: ${describe(e)}"
            }
        }

        // ── Android's own verdicts on the Wi-Fi network ──────────────────────
        wifiCaps?.let { caps ->
            out["validated"] = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
            out["captivePortal"] =
                caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_CAPTIVE_PORTAL)
        }

        var wifiLinks: LinkProperties? = null
        if (cm != null && wifiNetwork != null) {
            try {
                wifiLinks = cm.getLinkProperties(wifiNetwork)
                wifiLinks?.let { lp ->
                    if (Build.VERSION.SDK_INT >= 28) {
                        out["privateDnsActive"] = lp.isPrivateDnsActive
                        lp.privateDnsServerName?.takeIf { it.isNotBlank() }
                            ?.let { out["privateDnsServer"] = it }
                    }
                    out["dnsServers"] = lp.dnsServers.mapNotNull { it.hostAddress }
                }
            } catch (e: Exception) {
                errors += "link properties: ${describe(e)}"
            }
        }

        // ── Proxy ────────────────────────────────────────────────────────────
        // The Wi-Fi network's own setting first: that is the network being
        // judged. getDefaultProxy() adds a device-wide (global) proxy, but
        // while a VPN is the default network it reports the VPN's proxy,
        // which says nothing about this Wi-Fi, so it is not used then.
        if (cm != null) {
            try {
                val proxy: ProxyInfo? = wifiLinks?.httpProxy
                    ?: if (defaultIsVpn) null else cm.defaultProxy
                out["proxyKnown"] = true
                if (proxy != null) {
                    val pac = proxy.pacFileUrl
                    val hasPac = pac != null && pac != Uri.EMPTY && pac.toString().isNotBlank()
                    if (hasPac) out["pacUrl"] = pac.toString()
                    // With a PAC file Android runs a local resolver proxy and
                    // reports it as localhost:<port>; that is plumbing, not a
                    // proxy someone else runs.
                    val host = proxy.host
                    val localPacShim = hasPac && (host == "localhost" || host == "127.0.0.1")
                    if (!host.isNullOrBlank() && proxy.port > 0 && !localPacShim) {
                        out["httpProxy"] = "$host:${proxy.port}"
                    }
                }
            } catch (e: Exception) {
                errors += "proxy: ${describe(e)}"
            }
        }

        // ── This device's own link: identity, radio, negotiated security ─────
        // Skipped when Android listed the networks and none was Wi-Fi: the
        // legacy WifiInfo can then still describe a link that is gone.
        if (!networksRead || wifiNetwork != null) {
            val info = readWifiInfo(cm, wm, wifiNetwork, wifiCaps, errors)
            if (info != null) {
                putWifiInfo(info, out)
                if (!networksRead && info.supplicantState == SupplicantState.COMPLETED) {
                    out["onWifi"] = true
                }
            }
        }

        readOweTransitions(wm, errors)?.let { out["oweTransitions"] = it }

        if (errors.isNotEmpty()) out["errors"] = errors
        return out
    }

    /**
     * For each access point in the cached scan list that carries an OWE
     * Transition Mode element, the BSSID the element names as the other half
     * of its Enhanced Open network.
     *
     * The element is vendor-specific (ID 221) with the Wi-Fi Alliance OUI
     * 50:6F:9A and type 0x1C, followed by the partner's BSSID, then its SSID.
     * Information elements are readable from API 30. Without fine location
     * the scan list is empty or the read throws; both leave this out, and the
     * evil-twin check then works from manufacturer prefixes alone.
     *
     * NOT YET VERIFIED ON A DEVICE (issue #16).
     */
    @Suppress("DEPRECATION")
    private fun readOweTransitions(
        wm: WifiManager?,
        errors: MutableList<String>,
    ): List<Map<String, String>>? {
        if (Build.VERSION.SDK_INT < 30 || wm == null) return null
        return try {
            val found = ArrayList<Map<String, String>>()
            for (result in wm.scanResults ?: emptyList()) {
                val own = result.BSSID?.lowercase() ?: continue
                for (element in result.informationElements ?: emptyList()) {
                    if (element.id != VENDOR_SPECIFIC_ELEMENT) continue
                    // The buffer is shared and read-only: read from a copy.
                    val buffer = element.bytes?.duplicate() ?: continue
                    if (buffer.remaining() < OWE_TRANSITION_HEADER.size + 6) continue
                    val body = ByteArray(OWE_TRANSITION_HEADER.size + 6)
                    buffer.get(body)
                    if (!OWE_TRANSITION_HEADER.indices.all { body[it] == OWE_TRANSITION_HEADER[it] }) {
                        continue
                    }
                    val partner = body.drop(OWE_TRANSITION_HEADER.size)
                        .joinToString(":") { "%02x".format(it.toInt() and 0xFF) }
                    found += mapOf("bssid" to own, "partner" to partner)
                }
            }
            found
        } catch (e: Exception) {
            errors += "owe transition elements: ${describe(e)}"
            null
        }
    }

    /**
     * On Android 12+ the location-sensitive fields (SSID, BSSID) are released
     * only through a network callback registered with
     * FLAG_INCLUDE_LOCATION_INFO, and only to an app holding fine location;
     * otherwise they come back redacted. The security type is not
     * location-sensitive, so any copy carries it. Older releases have only
     * the deprecated WifiManager read, which has no security type at all.
     */
    @Suppress("DEPRECATION")
    private fun readWifiInfo(
        cm: ConnectivityManager?,
        wm: WifiManager?,
        wifiNetwork: Network?,
        wifiCaps: NetworkCapabilities?,
        errors: MutableList<String>,
    ): WifiInfo? {
        if (Build.VERSION.SDK_INT >= 31) {
            if (cm != null && wifiNetwork != null) {
                readWifiInfoWithLocation(cm, wifiNetwork, errors)?.let { return it }
            }
            (wifiCaps?.transportInfo as? WifiInfo)?.let { return it }
        }
        return try {
            wm?.connectionInfo
        } catch (e: Exception) {
            errors += "connection info: ${describe(e)}"
            null
        }
    }

    @RequiresApi(31)
    private fun readWifiInfoWithLocation(
        cm: ConnectivityManager,
        target: Network,
        errors: MutableList<String>,
    ): WifiInfo? {
        val found = AtomicReference<WifiInfo?>()
        val latch = CountDownLatch(1)
        val callback = object : ConnectivityManager.NetworkCallback(
            ConnectivityManager.NetworkCallback.FLAG_INCLUDE_LOCATION_INFO
        ) {
            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
                if (network != target) return
                val info = caps.transportInfo as? WifiInfo ?: return
                found.set(info)
                latch.countDown()
            }
        }
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .build()
        try {
            cm.registerNetworkCallback(request, callback)
        } catch (e: Exception) {
            errors += "wifi callback: ${describe(e)}"
            return null
        }
        try {
            // Android delivers the current state right after registration;
            // the wait only matters when the system is busy.
            latch.await(CALLBACK_WAIT_MS, TimeUnit.MILLISECONDS)
        } catch (e: InterruptedException) {
            Thread.currentThread().interrupt()
        } finally {
            try {
                cm.unregisterNetworkCallback(callback)
            } catch (_: Exception) {
                // Already gone; nothing is leaked.
            }
        }
        return found.get()
    }

    private fun putWifiInfo(info: WifiInfo, out: MutableMap<String, Any?>) {
        info.ssid?.takeIf { it.isNotBlank() && it != UNKNOWN_SSID }?.let { out["ssid"] = it }
        info.bssid?.takeIf { it.isNotBlank() && it != REDACTED_BSSID }?.let { out["bssid"] = it }
        info.rssi.takeIf { it in (INVALID_RSSI + 1)..-1 }?.let { out["rssi"] = it }
        info.frequency.takeIf { it > 0 }?.let { out["frequencyMhz"] = it }
        info.linkSpeed.takeIf { it > 0 }?.let { out["linkSpeedMbps"] = it }
        if (Build.VERSION.SDK_INT >= 30) {
            info.wifiStandard.takeIf { it > 0 }?.let { out["wifiStandardCode"] = it }
        }
        if (Build.VERSION.SDK_INT >= 31) {
            // Sent raw, -1 (SECURITY_TYPE_UNKNOWN) included: Dart maps the
            // codes and treats unknown as "not reported".
            out["securityTypeCode"] = info.currentSecurityType
        }
    }

    /**
     * Sends this process's new sockets and DNS lookups over the Wi-Fi network
     * until [release] is called, so the network probes measure the Wi-Fi even
     * when Android prefers mobile data, which it does while the Wi-Fi has a
     * captive portal or no validated internet. Without this every probe would
     * describe the mobile network and call the Wi-Fi clean.
     *
     * A VPN that does not allow bypassing refuses the binding; the probes then
     * run through the VPN and the reply says so.
     */
    @Suppress("DEPRECATION")
    fun bindToWifi(result: MethodChannel.Result) {
        val out = HashMap<String, Any?>()
        val cm = appContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        if (cm == null) {
            out["error"] = "ConnectivityManager unavailable"
            result.success(out)
            return
        }
        try {
            val active = cm.activeNetwork
            val activeCaps = active?.let { cm.getNetworkCapabilities(it) }
            activeCaps?.let { out["defaultRoute"] = routeOf(it) }
            var best: Network? = null
            var bestRank = -1
            for (network in cm.allNetworks) {
                val caps = cm.getNetworkCapabilities(network) ?: continue
                if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) continue
                if (!caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) continue
                val rank = rankOf(network, caps, active)
                if (rank > bestRank) {
                    best = network
                    bestRank = rank
                }
            }
            out["wifiFound"] = best != null
            // With no Wi-Fi, clear any binding an abandoned scan left behind:
            // a process bound to a network that is gone cannot reach anything.
            out["bound"] = if (best != null) cm.bindProcessToNetwork(best)
                           else { cm.bindProcessToNetwork(null); false }
        } catch (e: Exception) {
            out["error"] = describe(e)
        }
        result.success(out)
    }

    /** Undoes [bindToWifi]: the process follows the system default again. */
    fun release(result: MethodChannel.Result) {
        val cm = appContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        val released = try {
            cm?.bindProcessToNetwork(null) ?: false
        } catch (e: Exception) {
            false
        }
        result.success(released)
    }

    /** What carries this app's traffic by default, in the Dart contract's words. */
    private fun routeOf(caps: NetworkCapabilities): String = when {
        caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> "vpn"
        caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
        caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
        caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
        else -> "other"
    }

    private fun rankOf(network: Network, caps: NetworkCapabilities, active: Network?): Int {
        var rank = 0
        if (network == active) rank += 4
        if (caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) rank += 2
        if (caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)) rank += 1
        return rank
    }

    private fun describe(t: Throwable): String =
        "${t.javaClass.simpleName}${t.message?.let { ": $it" } ?: ""}"

    private companion object {
        const val CALLBACK_WAIT_MS = 1500L

        /** What WifiInfo reports instead of a name it will not disclose. */
        const val UNKNOWN_SSID = "<unknown ssid>"

        /** What WifiInfo reports instead of a BSSID it will not disclose. */
        const val REDACTED_BSSID = "02:00:00:00:00:00"

        /** WifiInfo.INVALID_RSSI: no reading. */
        const val INVALID_RSSI = -127

        /** Element ID of a vendor-specific information element. */
        const val VENDOR_SPECIFIC_ELEMENT = 221

        /** Wi-Fi Alliance OUI 50:6F:9A, then OUI type 0x1C: OWE Transition Mode. */
        val OWE_TRANSITION_HEADER =
            byteArrayOf(0x50, 0x6F, 0x9A.toByte(), 0x1C)
    }
}
