import android.app.ActivityThread;
import android.content.Context;
import android.content.pm.ApplicationInfo;
import android.os.Looper;
import android.os.ServiceManager;
import android.os.UserHandle;
import android.os.storage.IStorageManager;
import android.system.Os;
import android.util.Log;

import java.io.IOException;
import java.nio.file.FileAlreadyExistsException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;

/** Seed Obtainium's external app_data once for the owner, never as root. */
public final class ObtainiumDefaults {
    private static final String PKG = "dev.imranr.obtainium";

    public static void main(String[] args) {
        try {
            Looper.prepareMainLooper();
            Context system = ActivityThread.systemMain().getSystemContext();
            ApplicationInfo app = system.getPackageManager().getApplicationInfo(PKG, 0);
            if (!app.isSystemApp() || !UserHandle.isApp(app.uid) || UserHandle.getUserId(app.uid) != 0)
                throw new SecurityException();
            // StorageManager's Binder service is "mount", not Context.STORAGE_SERVICE.
            IStorageManager storage = IStorageManager.Stub.asInterface(
                    ServiceManager.getServiceOrThrow("mount"));
            // /storage requires the owner's shared group, normally provided by Zygote.
            Os.setgid(UserHandle.getUserGid(0));
            Os.setuid(app.uid);
            Path dir = Paths.get("/storage/emulated/0/Android/data", PKG, "files/app_data");
            storage.mkdirs(PKG, dir.toString());
            seed(Paths.get("/system/etc/obtainium"), dir, Paths.get(app.dataDir, "no_backup"));
        } catch (Exception e) {
            Log.w("ObtainiumDefaults", "Retry next boot", e);
            System.exit(1);
        }
        System.exit(0);
    }

    static void seed(Path sources, Path dir, Path state) throws IOException {
        Path done = state.resolve("sheldon-sources-v1");
        if (Files.exists(done)) return;
        for (String file : new String[]{"org.cromite.cromite.json", "com.looker.droidify.json"}) {
            try {
                Files.copy(sources.resolve(file), dir.resolve(file));
            } catch (FileAlreadyExistsException ignored) {
                // Keep user-edited records, including disabled tracking.
            }
        }
        Files.createDirectories(state);
        Files.createFile(done);
    }
}
