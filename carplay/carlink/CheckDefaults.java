// After m CarLinkDefaults, run from the Android tree:
// i=out/soong/.intermediates; tmp=$(mktemp -d)
// cp=prebuilts/sdk/33/public/android.jar:$i/device/amazon/sheldon/carplay/carlink/CarLinkDefaults/android_common/javac/CarLinkDefaults.jar
// javac -cp "$cp" -d "$tmp" device/amazon/sheldon/carplay/carlink/CheckDefaults.java
// java -ea -cp "$tmp:$cp:$i/frameworks/base/framework-minus-apex/android_common/combined/framework-minus-apex.jar" CheckDefaults
import android.content.SharedPreferences;
import java.lang.reflect.Proxy;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.HashMap;
import java.util.Map;

class CheckDefaults {
    static SharedPreferences prefs(Map<String, Object> values) {
        return (SharedPreferences) Proxy.newProxyInstance(CheckDefaults.class.getClassLoader(),
                new Class<?>[]{SharedPreferences.class, SharedPreferences.Editor.class}, (p, method, a) -> {
                    switch (method.getName()) {
                        case "edit": return p;
                        case "contains": return values.containsKey(a[0]);
                        case "getString": return values.getOrDefault(a[0], a[1]);
                        case "putInt": case "putString": case "putBoolean": values.put((String) a[0], a[1]); return p;
                        case "commit": return true;
                        default: throw new AssertionError(method);
                    }
                });
    }

    public static void main(String[] args) throws Exception {
        var airplay = new HashMap<String, Object>();
        String channel = "wifi_p2p_preferred_channel";
        assert CarLinkDefaults.configureDirect(prefs(airplay));
        assert airplay.equals(Map.of(channel, -5));
        for (int saved : new int[]{0, -2, -5, 1, 6, 11, 36, 149}) {
            airplay.put(channel, saved);
            assert CarLinkDefaults.configureDirect(prefs(airplay));
            assert airplay.equals(Map.of(channel, saved));
        }

        var u = new HashMap<String, Object>();
        var g = new HashMap<String, Object>();
        assert CarLinkDefaults.configure(prefs(u), prefs(g), "A & B", "<test-only>");
        assert u.equals(Map.of("connection_method", "CAR_HOTSPOT", "car_hotspot_ssid", "A & B",
                "car_hotspot_password", "<test-only>", "call_audio_as_media", true));
        assert g.equals(Map.of("auto_car_hotspot", true));
        u.put("call_audio_as_media", false);
        g.put("auto_car_hotspot", false);
        var saved = Map.copyOf(u);
        assert CarLinkDefaults.configure(prefs(u), prefs(g), "other", "changed");
        assert u.equals(saved) && g.equals(Map.of("auto_car_hotspot", false));
        u.clear(); g.clear();
        u.put("connection_method", "AUTOMATIC");
        u.put("car_hotspot_ssid", "another");
        u.put("car_hotspot_password", "preserved");
        assert CarLinkDefaults.configure(prefs(u), prefs(g), "test", "<test-only>");
        assert u.get("car_hotspot_password").equals("preserved") && g.isEmpty();
        for (String mode : new String[]{"WIFI_DIRECT", "SAME_WIFI", "HEADUNIT_SERVER"}) {
            u.clear(); g.clear(); u.put("connection_method", mode);
            assert CarLinkDefaults.configure(prefs(u), prefs(g), "test", "<test-only>");
            assert u.equals(Map.of("connection_method", mode, "call_audio_as_media", true)) && g.isEmpty();
        }
        System.out.println("CARLINK_PREFERENCES_OK");

        var sources = Paths.get("device/amazon/sheldon/arm64/obtainium");
        var dir = Files.createTempDirectory("obtainium");
        var state = dir.resolve("no_backup");
        var cromite = dir.resolve("org.cromite.cromite.json");
        var droidify = dir.resolve("com.looker.droidify.json");
        Files.writeString(droidify, "edited");
        ObtainiumDefaults.seed(sources, dir, state);
        assert Files.readString(cromite).contains("uazo/cromite");
        assert Files.readString(droidify).equals("edited");
        Files.delete(cromite);
        ObtainiumDefaults.seed(sources, dir, state);
        assert !Files.exists(cromite);
        Files.delete(droidify);
        Files.delete(state.resolve("sheldon-sources-v1"));
        Files.delete(state);
        Files.delete(dir);
        System.out.println("OBTAINIUM_DEFAULTS_OK");
    }
}
