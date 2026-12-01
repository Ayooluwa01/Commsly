package com.ostevon.commsly

import android.content.Context
import java.net.Inet4Address
import java.net.NetworkInterface
import org.webrtc.NetworkChangeDetector
import org.webrtc.NetworkChangeDetector.ConnectionType
import org.webrtc.NetworkChangeDetector.IPAddress
import org.webrtc.NetworkChangeDetector.NetworkInformation
import org.webrtc.NetworkChangeDetector.NetworkSlice
import org.webrtc.NetworkMonitorAutoDetect

/**
 * WebRTC's Android network list, plus local interfaces Android doesn't
 * report as networks, most importantly this phone's own Wi-Fi hotspot.
 *
 * WebRTC only uses networks it learns about from ConnectivityManager, and
 * binds every socket to that network's handle. A hotspot isn't one of
 * them, so on the phone running the hotspot WebRTC can't open any socket
 * on it ("UDP socket creation failed"), offers only loopback addresses,
 * and calls with phones on that hotspot never connect.
 *
 * Extra interfaces are reported with handle 0 ("unspecified"), the same
 * way WebRTC reports Wi-Fi Direct groups: sockets then open on the
 * interface normally instead of failing to bind.
 */
class HotspotAwareNetworkDetector(
    observer: NetworkChangeDetector.Observer,
    context: Context,
) : NetworkChangeDetector {

    private val delegate = NetworkMonitorAutoDetect(observer, context)

    override fun getCurrentConnectionType(): ConnectionType =
        delegate.currentConnectionType

    override fun supportNetworkCallback(): Boolean = delegate.supportNetworkCallback()

    override fun getActiveNetworkList(): List<NetworkInformation>? {
        val listed = delegate.activeNetworkList ?: return null
        val known = listed.map { it.name }.toSet()
        return listed + unlistedLocalInterfaces(known)
    }

    override fun destroy() = delegate.destroy()

    companion object {
        /** NETWORK_UNSPECIFIED: open sockets without binding to a Network. */
        private const val UNSPECIFIED_HANDLE = 0L

        /**
         * Up, non-loopback interfaces with a private IPv4 address (hotspot,
         * USB/Bluetooth tethering) that Android didn't report.
         */
        fun unlistedLocalInterfaces(known: Set<String>): List<NetworkInformation> {
            val interfaces = try {
                NetworkInterface.getNetworkInterfaces()?.toList().orEmpty()
            } catch (e: Exception) {
                emptyList()
            }
            return interfaces
                .filter { it.isUp && !it.isLoopback && it.name !in known }
                .mapNotNull { nif ->
                    val ips = nif.inetAddresses.toList()
                        .filter { it is Inet4Address && it.isSiteLocalAddress }
                        .map { IPAddress(it.address) }
                    if (ips.isEmpty()) {
                        null
                    } else {
                        NetworkInformation(
                            nif.name,
                            ConnectionType.CONNECTION_WIFI,
                            ConnectionType.CONNECTION_NONE,
                            UNSPECIFIED_HANDLE,
                            ips.toTypedArray(),
                            NetworkSlice.NO_SLICE,
                        )
                    }
                }
        }
    }
}
