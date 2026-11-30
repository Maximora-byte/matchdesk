package com.limelight.matchdesk;

import java.net.URI;

final class StreamRequest {
    private static final int GAMESTREAM_HTTP_PORT = 47989;

    final String host;
    final int port;
    final int width;
    final int height;
    final int fps;
    final int bitrateKbps;
    final String codec;

    StreamRequest(String address, int width, int height, int fps, int bitrateMbps, String codec) {
        if (address == null || address.trim().isEmpty()) {
            throw new IllegalArgumentException("Enter a Sunshine address.");
        }
        String authority = address.trim();
        if (!authority.startsWith("[") && authority.indexOf(':') != authority.lastIndexOf(':')) {
            authority = '[' + authority + ']';
        }
        URI endpoint = URI.create("http://" + authority);
        if (endpoint.getHost() == null || endpoint.getRawUserInfo() != null ||
                !endpoint.getRawPath().isEmpty() || endpoint.getRawQuery() != null ||
                endpoint.getRawFragment() != null || authority.endsWith(":") ||
                endpoint.getPort() == 0 || endpoint.getPort() > 65535) {
            throw new IllegalArgumentException("Enter a Sunshine host and optional port.");
        }
        if ((width != 0 || height != 0) && (width < 320 || height < 240 || width > 7680 || height > 4320)) {
            throw new IllegalArgumentException("Unsupported stream dimensions.");
        }
        if (fps < 0 || fps > 240 || bitrateMbps < 0 || bitrateMbps > 150) {
            throw new IllegalArgumentException("Unsupported frame rate or bitrate.");
        }
        if (codec != null && !"auto".equals(codec) && !"h264".equals(codec) &&
                !"hevc".equals(codec) && !"av1".equals(codec)) {
            throw new IllegalArgumentException("Unsupported video codec.");
        }
        String parsedHost = endpoint.getHost();
        this.host = parsedHost.startsWith("[") ? parsedHost.substring(1, parsedHost.length() - 1) : parsedHost;
        this.port = endpoint.getPort() == -1 ? GAMESTREAM_HTTP_PORT : endpoint.getPort();
        this.width = width;
        this.height = height;
        this.fps = fps;
        this.bitrateKbps = bitrateMbps * 1000;
        this.codec = codec;
    }
}
