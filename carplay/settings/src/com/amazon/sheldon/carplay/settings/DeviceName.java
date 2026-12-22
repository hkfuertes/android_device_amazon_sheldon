package com.amazon.sheldon.carplay.settings;

import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothManager;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.wifi.SoftApConfiguration;
import android.net.wifi.WifiManager;
import android.os.SystemProperties;
import android.provider.Settings;

import java.util.Locale;

/** Seed once on install or upgrade. Bluetooth may first be switched on much later. */
public final class DeviceName extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (!Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction())
                && !(BluetoothAdapter.ACTION_STATE_CHANGED.equals(intent.getAction())
                && intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, -1) == BluetoothAdapter.STATE_ON)) {
            return;
        }
        String host = SystemProperties.get("net.hostname");
        if (!host.matches("sheldon-[a-z0-9]{6}")) return;
        String name = "Sheldon-" + host.substring(8).toUpperCase(Locale.ROOT);
        var prefs = context.getSharedPreferences("naming", Context.MODE_PRIVATE);
        if (!prefs.getBoolean("configured", false)) {
            WifiManager wifi = context.getSystemService(WifiManager.class);
            SoftApConfiguration ap = wifi.getSoftApConfiguration();
            if (ap.getSsid() == null) return;
            if (ap.getSsid().matches("AndroidAP_[0-9]{4}")
                    && !wifi.setSoftApConfiguration(new SoftApConfiguration.Builder(ap)
                            .setSsid(name).build())) return;
            if (!Settings.Global.putString(context.getContentResolver(),
                    Settings.Global.DEVICE_NAME, name)) return;
            prefs.edit().putBoolean("configured", true).apply();
        }
        if (context.checkSelfPermission(android.Manifest.permission.BLUETOOTH_CONNECT)
                != PackageManager.PERMISSION_GRANTED) return;
        BluetoothAdapter bt = context.getSystemService(BluetoothManager.class).getAdapter();
        if (bt != null && bt.isEnabled() && bt.setName(name)) {
            context.getPackageManager().setComponentEnabledSetting(
                    new ComponentName(context, DeviceName.class),
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP);
        }
    }
}
