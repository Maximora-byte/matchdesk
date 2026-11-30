package com.limelight.matchdesk;

import org.junit.Test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertThrows;

public class StreamRequestTest {
    @Test
    public void acceptsHostAddressesAndGameStreamPort() {
        assertEquals(47989, request("sunshine.example", 0, 0, 0, 0).port);
        assertEquals("192.168.1.2", request("192.168.1.2:48000", 0, 0, 0, 0).host);
        assertEquals(48000, request("192.168.1.2:48000", 0, 0, 0, 0).port);
        assertEquals("2001:db8::1", request("2001:db8::1", 0, 0, 0, 0).host);
        assertEquals(48000, request("[2001:db8::1]:48000", 0, 0, 0, 0).port);
    }

    @Test
    public void appliesOnlyTheCurrentRequestsOverrides() {
        StreamRequest configured = request("host", 1920, 1080, 60, 20);
        assertEquals(1920, configured.width);
        assertEquals(1080, configured.height);
        assertEquals(60, configured.fps);
        assertEquals(20_000, configured.bitrateKbps);
        assertNull(configured.codec);
        assertEquals(0, request("host", 0, 0, 0, 0).bitrateKbps);
    }

    @Test
    public void rejectsInvalidAddressesAndProfiles() {
        assertThrows(IllegalArgumentException.class, () -> request("host:", 0, 0, 0, 0));
        assertThrows(IllegalArgumentException.class, () -> request("host:0", 0, 0, 0, 0));
        assertThrows(IllegalArgumentException.class, () -> request("host:65536", 0, 0, 0, 0));
        assertThrows(IllegalArgumentException.class, () -> request("name@host", 0, 0, 0, 0));
        assertThrows(IllegalArgumentException.class, () -> request("host/game", 0, 0, 0, 0));
        assertThrows(IllegalArgumentException.class, () -> request("host", 1920, 0, 0, 0));
        assertThrows(IllegalArgumentException.class, () -> request("host", 0, 0, 241, 0));
        assertThrows(IllegalArgumentException.class, () -> request("host", 0, 0, 0, Integer.MAX_VALUE));
    }

    private static StreamRequest request(String address, int width, int height, int fps, int bitrate) {
        return new StreamRequest(address, width, height, fps, bitrate, null);
    }
}
