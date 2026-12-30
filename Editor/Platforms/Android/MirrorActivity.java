package org.adaengine.player;

import android.app.NativeActivity;
import android.net.nsd.NsdManager;
import android.net.nsd.NsdServiceInfo;
import android.os.Build;
import android.util.Base64;
import android.graphics.Canvas;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.graphics.SurfaceTexture;
import android.view.Surface;
import android.view.SurfaceHolder;
import android.view.TextureView;
import android.view.WindowInsets;

import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.NetworkInterface;
import java.nio.charset.StandardCharsets;
import java.util.Collections;

import org.json.JSONObject;

/** Foreground-only companion. The engine registers deliver on the first JNI call. */
public final class MirrorActivity extends NativeActivity {
    private static native void deliver(long request, String payload);
    private boolean ready;
    private boolean foreground;
    // The engine issues its startup request once per process, even if Android
    // replaces the activity before its first focused frame.
    private static long startRequest;
    private NsdManager.RegistrationListener registration;

    @Override public void onWindowFocusChanged(boolean focused) {
        super.onWindowFocusChanged(focused);
        if (focused) startWhenFocused();
    }

    private void startWhenFocused() {
        if (startRequest == 0 || !foreground || !hasWindowFocus()) return;
        getWindow().getDecorView().post(() -> {
            if (startRequest == 0 || !foreground || !hasWindowFocus() || isDestroyed()) return;
            long request = startRequest;
            startRequest = 0;
            deliver(request, encode(new JSONObject()));
        });
    }

    @Override public void onCreate(android.os.Bundle state) {
        super.onCreate(state);
        // Keep the game's buffer separate from the window that Android rotates.
        getWindow().takeSurface(null);
        TextureView content = new TextureView(this);
        content.setSurfaceTextureListener(new MirrorSurface());
        setContentView(content);
        getWindow().getDecorView().setOnApplyWindowInsetsListener((view, insets) -> {
            if (ready) deliver(-4, encode(safeArea(insets)));
            return view.onApplyWindowInsets(insets);
        });
    }

    // TextureView consumes buffers in view coordinates, including when a new
    // game creates a swapchain while the device is already in landscape.
    private final class MirrorSurface implements TextureView.SurfaceTextureListener, SurfaceHolder {
        private Surface surface;
        private final Rect frame = new Rect();

        @Override public void onSurfaceTextureAvailable(SurfaceTexture texture, int width, int height) {
            surface = new Surface(texture);
            frame.set(0, 0, width, height);
            surfaceCreated(this);
            onSurfaceTextureSizeChanged(texture, width, height);
        }

        @Override public void onSurfaceTextureSizeChanged(SurfaceTexture texture, int width, int height) {
            texture.setDefaultBufferSize(width, height);
            frame.set(0, 0, width, height);
            surfaceChanged(this, PixelFormat.RGBA_8888, width, height);
        }

        @Override public boolean onSurfaceTextureDestroyed(SurfaceTexture texture) {
            if (!isDestroyed()) surfaceDestroyed(this);
            surface.release();
            surface = null;
            return true;
        }

        @Override public void onSurfaceTextureUpdated(SurfaceTexture texture) { }
        @Override public Surface getSurface() { return surface; }
        @Override public Rect getSurfaceFrame() { return frame; }
        @Override public boolean isCreating() { return false; }
        @Override public void setKeepScreenOn(boolean on) { getWindow().getDecorView().setKeepScreenOn(on); }

        // NativeActivity owns all drawing and receives the callbacks above.
        @Override public void addCallback(Callback callback) { }
        @Override public void removeCallback(Callback callback) { }
        @Override public void setType(int type) { }
        @Override public void setFixedSize(int width, int height) { }
        @Override public void setSizeFromLayout() { }
        @Override public void setFormat(int format) { }
        @Override public Canvas lockCanvas() { throw new UnsupportedOperationException(); }
        @Override public Canvas lockCanvas(Rect dirty) { throw new UnsupportedOperationException(); }
        @Override public void unlockCanvasAndPost(Canvas canvas) { throw new UnsupportedOperationException(); }
    }

    private static JSONObject safeArea(WindowInsets insets) {
        JSONObject reply = new JSONObject();
        if (insets == null) return reply;
        org.json.JSONArray values = new org.json.JSONArray();
        if (Build.VERSION.SDK_INT >= 30) {
            android.graphics.Insets safe = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
            values.put(safe.top).put(safe.left).put(safe.bottom).put(safe.right);
        } else {
            values.put(insets.getStableInsetTop()).put(insets.getStableInsetLeft());
            values.put(insets.getStableInsetBottom()).put(insets.getStableInsetRight());
        }
        try { reply.put("insets", values); } catch (org.json.JSONException ignored) { }
        return reply;
    }

    @Override public void onResume() {
        foreground = true;
        super.onResume();
        startWhenFocused();
    }

    @Override public void onPause() {
        foreground = false;
        unpublish();
        if (ready && !isChangingConfigurations()) deliver(-5, encode(new JSONObject()));
        super.onPause();
    }

    private void unpublish() {
        if (registration == null) return;
        try {
            getSystemService(NsdManager.class).unregisterService(registration);
        } catch (IllegalArgumentException ignored) {
            // Registration may already have failed asynchronously.
        }
        registration = null;
    }

    private void publish(int port) {
        unpublish();
        NsdServiceInfo info = new NsdServiceInfo();
        info.setServiceType("_adaplayer._tcp.");
        info.setServiceName(Build.MODEL);
        info.setPort(port);
        registration = new NsdManager.RegistrationListener() {
            public void onRegistrationFailed(NsdServiceInfo service, int code) {
                runOnUiThread(() -> { if (registration == this) registration = null; });
            }
            public void onServiceRegistered(NsdServiceInfo service) { }
            public void onServiceUnregistered(NsdServiceInfo service) { }
            public void onUnregistrationFailed(NsdServiceInfo service, int code) { }
        };
        getSystemService(NsdManager.class).registerService(info, NsdManager.PROTOCOL_DNS_SD, registration);
    }

    private static String localAddress() throws java.net.SocketException {
        for (NetworkInterface network : Collections.list(NetworkInterface.getNetworkInterfaces())) {
            if (!network.isUp() || network.isLoopback()) continue;
            String name = network.getName();
            if (!name.startsWith("wlan") && !name.startsWith("eth")) continue;
            for (InetAddress address : Collections.list(network.getInetAddresses())) {
                if (address instanceof Inet4Address && !address.isLinkLocalAddress()) {
                    return address.getHostAddress();
                }
            }
        }
        return "";
    }

    private static String encode(JSONObject reply) {
        return Base64.encodeToString(reply.toString().getBytes(StandardCharsets.UTF_8), Base64.NO_WRAP);
    }

    public String call(String action, String payload, long request) {
        ready = true;
        JSONObject reply = new JSONObject();
        try {
            switch (action) {
                case "mirror.start":
                    startRequest = request;
                    startWhenFocused();
                    break;
                case "accessibility.font-scale":
                    reply.put("text", Float.toString(getResources().getConfiguration().fontScale));
                    break;
                case "foreground":
                    reply.put("flag", foreground);
                    reply.put("text", Build.MODEL);
                    reply.put("language", getResources().getConfiguration().getLocales().get(0).getLanguage());
                    break;
                case "mirror.publish":
                    if (foreground) {
                        JSONObject args = new JSONObject(new String(Base64.decode(payload, Base64.DEFAULT), StandardCharsets.UTF_8));
                        publish(Integer.parseInt(args.getString("text")));
                    }
                    break;
                case "mirror.address":
                    reply.put("text", localAddress());
                    break;
                case "mirror.stop":
                    unpublish();
                    break;
                case "insets":
                    return encode(safeArea(getWindow().getDecorView().getRootWindowInsets()));
                default:
                    reply.put("error", "Unsupported Mirror action");
            }
        } catch (Exception error) {
            try { reply.put("error", error.toString()); } catch (org.json.JSONException ignored) { }
        }
        return encode(reply);
    }
}
