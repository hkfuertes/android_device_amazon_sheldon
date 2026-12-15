package com.amazon.sheldon.carplay.settings;

import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.media.AudioDeviceAttributes;
import android.media.AudioDeviceVolumeManager;
import android.media.AudioManager;
import android.media.AudioSystem;
import android.media.VolumeInfo;

/** Seed the shared scrcpy/CarPlay music route once, never the active HDMI output. */
public final class CaptureVolume extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        AudioDeviceVolumeManager audio = context.getSystemService(AudioDeviceVolumeManager.class);
        AudioDeviceAttributes mix = new AudioDeviceAttributes(
                AudioSystem.DEVICE_OUT_REMOTE_SUBMIX, AudioSystem.LEGACY_REMOTE_SUBMIX_ADDRESS);
        VolumeInfo music = new VolumeInfo.Builder(AudioManager.STREAM_MUSIC).setVolumeIndex(10).build();
        if (audio.getDeviceVolume(music, mix).getVolumeIndex() == 5) {
            audio.setDeviceVolume(music, mix);
            // AudioService ignores this request if capture is already active. Retry next boot.
            if (audio.getDeviceVolume(music, mix).getVolumeIndex() != 10) return;
        }
        context.getPackageManager().setComponentEnabledSetting(
                new ComponentName(context, CaptureVolume.class),
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP);
    }
}
