package com.limelight.matchdesk;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Bundle;
import android.util.Base64;
import android.util.Log;
import android.view.WindowManager;
import android.widget.TextView;

import com.limelight.Game;
import com.limelight.R;
import com.limelight.binding.PlatformBinding;
import com.limelight.nvstream.http.ComputerDetails;
import com.limelight.nvstream.http.NvApp;
import com.limelight.nvstream.http.NvHTTP;
import com.limelight.nvstream.http.PairingManager;
import com.limelight.preferences.PreferenceConfiguration;

import org.xmlpull.v1.XmlPullParserException;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.security.cert.CertificateException;
import java.security.cert.CertificateFactory;
import java.security.cert.X509Certificate;
import java.util.List;
import java.util.Locale;

public final class MatchDeskStreamActivity extends Activity {
    private static final String MOONLIGHT_CLIENT_ID = "0123456789ABCDEF";

    private TextView status;
    private StreamRequest request;
    private SharedPreferences pins;
    private String pinKey;
    private volatile NvHTTP connection;
    private volatile boolean destroyed;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        status = new TextView(this);
        int padding = Math.round(24 * getResources().getDisplayMetrics().density);
        status.setPadding(padding, padding, padding, padding);
        status.setTextSize(18);
        status.setAccessibilityLiveRegion(TextView.ACCESSIBILITY_LIVE_REGION_POLITE);
        setContentView(status);

        try {
            Intent intent = getIntent();
            request = new StreamRequest(intent.getStringExtra("address"),
                    intent.getIntExtra("width", 0), intent.getIntExtra("height", 0),
                    intent.getIntExtra("fps", 0), intent.getIntExtra("bitrateMbps", 0),
                    intent.getStringExtra("codec"));
        } catch (IllegalArgumentException invalidRequest) {
            showFailure(R.string.matchdesk_stream_invalid_request, false);
            return;
        }

        pins = getSharedPreferences("matchdesk.sunshine.pins", MODE_PRIVATE);
        pinKey = request.host.toLowerCase(Locale.ROOT) + ":" + request.port;
        connect();
    }

    @Override
    protected void onDestroy() {
        destroyed = true;
        NvHTTP current = connection;
        if (current != null) {
            current.cancelMatchDeskRequests();
        }
        super.onDestroy();
    }

    private void connect() {
        status.setText(R.string.matchdesk_stream_connecting);
        new Thread(this::connectOnWorker, "MatchDesk Sunshine launch").start();
    }

    private void connectOnWorker() {
        String savedPin = pins.getString(pinKey, null);
        boolean hadPin = savedPin != null;
        NvHTTP http = null;
        try {
            X509Certificate certificate = savedPin == null ? null : readCertificate(savedPin);
            http = new NvHTTP(new ComputerDetails.AddressTuple(request.host, request.port), 0,
                    MOONLIGHT_CLIENT_ID, certificate, PlatformBinding.getCryptoProvider(getApplicationContext()));
            connection = http;
            if (destroyed) {
                return;
            }

            String serverInfo = http.getServerInfo(false);
            if (certificate == null) {
                String pin = PairingManager.generatePinString();
                onActiveUi(() -> status.setText(getString(R.string.matchdesk_stream_enter_pin, pin)));
                PairingManager pairing = http.getPairingManager();
                PairingManager.PairState state = pairing.pair(serverInfo, pin);
                if (state != PairingManager.PairState.PAIRED || pairing.getPairedCert() == null) {
                    onActiveUi(() -> showFailure(R.string.matchdesk_stream_pair_failed, false));
                    return;
                }
                certificate = pairing.getPairedCert();
                if (destroyed) {
                    return;
                }
                if (!pins.edit().putString(pinKey, Base64.encodeToString(certificate.getEncoded(), Base64.NO_WRAP)).commit()) {
                    onActiveUi(() -> showFailure(R.string.matchdesk_stream_save_failed, false));
                    return;
                }
                hadPin = true;
                serverInfo = http.getServerInfo(true);
            }

            ComputerDetails computer = http.getComputerDetails(serverInfo);
            List<NvApp> apps = http.getAppList();
            X509Certificate pinned = certificate;
            onActiveUi(() -> selectApp(computer, pinned, apps));
        } catch (IOException | XmlPullParserException | CertificateException | RuntimeException failure) {
            Log.w("MatchDesk", "Sunshine launch failed: " + failure.getClass().getSimpleName());
            boolean offerReset = hadPin;
            onActiveUi(() -> showFailure(offerReset ? R.string.matchdesk_stream_paired_failed :
                    R.string.matchdesk_stream_connection_failed, offerReset));
        } finally {
            if (connection == http) {
                connection = null;
            }
        }
    }

    private static X509Certificate readCertificate(String pin) throws CertificateException {
        byte[] bytes = Base64.decode(pin, Base64.DEFAULT);
        return (X509Certificate) CertificateFactory.getInstance("X.509")
                .generateCertificate(new ByteArrayInputStream(bytes));
    }

    private void selectApp(ComputerDetails computer, X509Certificate certificate, List<NvApp> apps) {
        if (apps.isEmpty()) {
            showFailure(R.string.matchdesk_stream_no_apps, false);
            return;
        }
        status.setText(R.string.matchdesk_stream_choose_app);
        String[] names = new String[apps.size()];
        for (int i = 0; i < apps.size(); i++) {
            names[i] = apps.get(i).getAppName();
        }
        new AlertDialog.Builder(this)
                .setTitle(R.string.matchdesk_stream_choose_app)
                .setItems(names, (dialog, index) -> startGame(computer, certificate, apps.get(index)))
                .setNegativeButton(android.R.string.cancel, (dialog, index) -> finish())
                .setOnCancelListener(dialog -> finish())
                .show();
    }

    private void startGame(ComputerDetails computer, X509Certificate certificate, NvApp app) {
        Intent stream = new Intent(this, Game.class);
        stream.putExtras(getIntent());
        stream.putExtra(Game.EXTRA_HOST, request.host);
        stream.putExtra(Game.EXTRA_PORT, request.port);
        stream.putExtra(Game.EXTRA_HTTPS_PORT, computer.httpsPort);
        stream.putExtra(Game.EXTRA_APP_ID, app.getAppId());
        stream.putExtra(Game.EXTRA_APP_NAME, app.getAppName());
        stream.putExtra(Game.EXTRA_APP_HDR, app.isHdrSupported());
        stream.putExtra(Game.EXTRA_PC_UUID, computer.uuid);
        stream.putExtra(Game.EXTRA_PC_NAME, computer.name);
        stream.putExtra(Game.EXTRA_UNIQUEID, MOONLIGHT_CLIENT_ID);
        try {
            stream.putExtra(Game.EXTRA_SERVER_CERT, certificate.getEncoded());
        } catch (CertificateException failure) {
            showFailure(R.string.matchdesk_stream_save_failed, false);
            return;
        }
        startActivity(stream);
        finish();
    }

    private void showFailure(int message, boolean offerReset) {
        status.setText(message);
        AlertDialog.Builder error = new AlertDialog.Builder(this)
                .setMessage(message)
                .setPositiveButton(android.R.string.ok, (dialog, index) -> finish())
                .setOnCancelListener(dialog -> finish());
        if (offerReset) {
            error.setNeutralButton(R.string.matchdesk_stream_forget_pin, (dialog, index) -> {
                pins.edit().remove(pinKey).apply();
                connect();
            });
        }
        error.show();
    }

    private void onActiveUi(Runnable action) {
        runOnUiThread(() -> {
            if (!isFinishing() && !destroyed) {
                action.run();
            }
        });
    }

    public static void applyProfile(Intent intent, PreferenceConfiguration config) {
        int width = intent.getIntExtra("width", 0);
        int fps = intent.getIntExtra("fps", 0);
        int bitrateMbps = intent.getIntExtra("bitrateMbps", 0);
        if (width != 0) {
            config.width = width;
            config.height = intent.getIntExtra("height", config.height);
        }
        if (fps != 0) {
            config.fps = fps;
        }
        if (bitrateMbps != 0) {
            config.bitrate = bitrateMbps * 1000;
        } else if (width != 0 || fps != 0) {
            config.bitrate = PreferenceConfiguration.getDefaultBitrate(config.width + "x" + config.height,
                    Integer.toString(config.fps));
        }
        String codec = intent.getStringExtra("codec");
        if (codec != null) {
            switch (codec) {
                case "h264": config.videoFormat = PreferenceConfiguration.FormatOption.FORCE_H264; break;
                case "hevc": config.videoFormat = PreferenceConfiguration.FormatOption.FORCE_HEVC; break;
                case "av1": config.videoFormat = PreferenceConfiguration.FormatOption.FORCE_AV1; break;
                default: config.videoFormat = PreferenceConfiguration.FormatOption.AUTO;
            }
        }
        config.touchscreenTrackpad = intent.getBooleanExtra("trackpad", config.touchscreenTrackpad);
        config.flipFaceButtons = intent.getBooleanExtra("swapButtons", config.flipFaceButtons);
    }
}
