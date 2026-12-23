import android.app.ActivityManager;
import android.app.ActivityThread;
import android.app.AppOpsManager;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.ApplicationInfo;
import android.net.wifi.SoftApConfiguration;
import android.net.wifi.WifiManager;
import android.os.Looper;
import android.os.SystemProperties;
import android.os.UserHandle;
import android.system.Os;
import android.util.Log;

import java.io.File;

/** Owner-only first-run migration for the bundled, unmodified CarLink 1.0.18. */
public final class CarLinkDefaults {
    private static final String PKG = "com.carlink.app";

    public static void main(String[] args) {
        try {
            Looper.prepareMainLooper();
            seed(ActivityThread.systemMain().getSystemContext());
        } catch (Exception e) {
            // Never print configuration, exception messages or credentials.
            Log.w("CarLinkDefaults", "Retry next boot: " + e.getClass().getSimpleName());
            System.exit(1);
        }
        System.exit(0);
    }

    private static void seed(Context system) throws Exception {
        // No CONTEXT_INCLUDE_CODE: never load app code in this process.
        Context app = system.createPackageContext(PKG, Context.CONTEXT_RESTRICTED);
        ApplicationInfo info = app.getApplicationInfo();
        int uid = info.uid;
        if (!info.isSystemApp() || !UserHandle.isApp(uid) || UserHandle.getUserId(uid) != 0) return;

        // Never reapply hotspot settings or app-ops during a Direct-only upgrade.
        File hotspot = new File(info.dataDir, "no_backup/sheldon-hotspot-v1");
        WifiManager wifi = system.getSystemService(WifiManager.class);
        SoftApConfiguration ap = hotspot.exists() ? null : readHotspot(wifi);

        // The boot receiver caches preferences. Never interrupt an active connection.
        ActivityManager am = system.getSystemService(ActivityManager.class);
        for (int i = 0; i < 20; i++) {
            int importance = am.getUidImportance(uid);
            if (importance == ActivityManager.RunningAppProcessInfo.IMPORTANCE_GONE) break;
            if (importance == ActivityManager.RunningAppProcessInfo.IMPORTANCE_CACHED) {
                am.killBackgroundProcesses(PKG);
            }
            Thread.sleep(250);
        }
        if (am.getUidImportance(uid) != ActivityManager.RunningAppProcessInfo.IMPORTANCE_GONE) return;

        if (ap != null && !prepareHotspot(system, uid, wifi, ap)) ap = null;

        // From here on only access CarLink's private files, as CarLink itself.
        Os.setgid(uid);
        Os.setuid(uid);
        File direct = new File(app.getNoBackupFilesDir(), "sheldon-direct-v1");
        if (!direct.exists() && configureDirect(app.getSharedPreferences(
                "xcertplay_airplay", Context.MODE_PRIVATE))) direct.createNewFile();

        if (ap == null || hotspot.exists()) return;
        SharedPreferences unified = app.getSharedPreferences("carlink_unified", Context.MODE_PRIVATE);
        SharedPreferences general = app.getSharedPreferences("carlink", Context.MODE_PRIVATE);
        if (configure(unified, general, ap.getSsid(), ap.getPassphrase())) hotspot.createNewFile();
    }

    private static SoftApConfiguration readHotspot(WifiManager wifi) throws InterruptedException {
        SoftApConfiguration ap = wifi.getSoftApConfiguration();
        // DeviceName replaces AndroidAP_XXXX during the same first boot.
        for (int i = 0; i < 20 && ap.getSsid() != null && ap.getSsid().matches("AndroidAP_[0-9]{4}"); i++) {
            Thread.sleep(500);
            ap = wifi.getSoftApConfiguration();
        }
        String ssid = ap.getSsid();
        if (ssid == null || ssid.matches("AndroidAP_[0-9]{4}") || ap.getPassphrase() == null) return null;
        return ap;
    }

    private static boolean prepareHotspot(Context system, int uid, WifiManager wifi,
            SoftApConfiguration ap) {
        String host = SystemProperties.get("net.hostname");
        if (host.matches("sheldon-[a-z0-9]{6}") && ap.getSsid().equalsIgnoreCase(host)
                && ap.getChannels().size() == 1 && ap.getChannel() == 0) {
            if (!wifi.setSoftApConfiguration(new SoftApConfiguration.Builder(ap)
                    .setChannel(36, SoftApConfiguration.BAND_5GHZ).build())) return false;
        }
        AppOpsManager ops = system.getSystemService(AppOpsManager.class);
        String op = AppOpsManager.OPSTR_WRITE_SETTINGS;
        if (ops.unsafeCheckOpRawNoThrow(op, uid, PKG) == AppOpsManager.MODE_DEFAULT) {
            ops.setMode(op, uid, PKG, AppOpsManager.MODE_ALLOWED);
        }

        return true;
    }

    static boolean configureDirect(SharedPreferences airplay) {
        // DiPlay AUTO_5_GHZ, not a fixed channel. An explicit Automatic (0) is a choice too.
        String key = "wifi_p2p_preferred_channel";
        return airplay.contains(key) || airplay.edit().putInt(key, -5).commit();
    }

    static boolean configure(SharedPreferences unified, SharedPreferences general,
            String ssid, String password) {
        SharedPreferences.Editor edit = unified.edit();
        if (!unified.contains("call_audio_as_media")) edit.putBoolean("call_audio_as_media", true);
        String method = unified.getString("connection_method", "AUTOMATIC");
        boolean hotspot = method.equals("AUTOMATIC") || method.equals("CAR_HOTSPOT");
        String saved = unified.getString("car_hotspot_ssid", "");
        String key = unified.getString("car_hotspot_password", "");
        if (hotspot && ((saved.isEmpty() && key.isEmpty())
                || (saved.equals(ssid) && key.equals(password)))) {
            edit.putString("connection_method", "CAR_HOTSPOT")
                    .putString("car_hotspot_ssid", ssid).putString("car_hotspot_password", password);
        } else {
            hotspot = false;
        }
        if (!edit.commit()) return false;
        return !hotspot || general.contains("auto_car_hotspot")
                || general.edit().putBoolean("auto_car_hotspot", true).commit();
    }
}
