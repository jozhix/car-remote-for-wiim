package dev.wiimauto.player

import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.IOException
import java.net.ConnectException
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketTimeoutException
import javax.net.ssl.SSLHandshakeException

class ConnectionFailureTest {

    @Test
    fun readsRefusedFromTheCause() {
        val cause = ConnectException("failed to connect: connect failed: ECONNREFUSED (Connection refused)")
        val error = ConnectException("Failed to connect to /10.0.0.2:443").apply { initCause(cause) }
        assertEquals(FAILURE_REFUSED, connectionFailureLabel(error))
    }

    @Test
    fun recognisesARealClosedPort() {
        val loopback = InetAddress.getLoopbackAddress()
        val closedPort = ServerSocket(0, 1, loopback).use { it.localPort }
        val error = runCatching {
            Socket().use { it.connect(InetSocketAddress(loopback, closedPort), 1000) }
        }.exceptionOrNull()!!
        assertEquals(FAILURE_REFUSED, connectionFailureLabel(error))
    }

    @Test
    fun recognisesMissingDevice() =
        assertEquals("no route to device", connectionFailureLabel(IOException("connect failed: EHOSTUNREACH")))

    @Test
    fun recognisesTimeout() =
        assertEquals("timeout", connectionFailureLabel(SocketTimeoutException("failed to connect")))

    @Test
    fun recognisesTlsFailure() =
        assertEquals("TLS failed", connectionFailureLabel(SSLHandshakeException("bad certificate")))
}
