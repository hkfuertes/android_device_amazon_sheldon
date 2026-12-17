# Touch UI and USB role-switch payload for lineage_sheldon_car.
PRODUCT_DEVICE := sheldon
PRODUCT_MANUFACTURER := Amzn
PRODUCT_BRAND := Fire
PRODUCT_MODEL := Fire TV Stick

# Override device.mk's TV defaults for the touch UI.
PRODUCT_CHARACTERISTICS := default
PRODUCT_AAPT_PREF_CONFIG := xhdpi

PRODUCT_PACKAGES += FrameworksResOverlaySheldonCar SettingsOverlaySheldonTab
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/permissions/tablet_core_hardware.xml:$(TARGET_COPY_OUT_SYSTEM)/etc/permissions/tablet_core_hardware.xml

# Normal Codec2 ranks expose the AOSP Opus encoder without preferring software AVC over MTK.
# MTK ION multimedia heap (1 << 10); the default mask selects the non-mappable secure heap.
PRODUCT_SYSTEM_PROPERTIES += ro.com.android.media.swcodec.ion.heapmask=1024
PRODUCT_VENDOR_PROPERTIES += debug.stagefright.ccodec=4
PRODUCT_PACKAGES += CarplayMic CarPlaySettings libcarplay_gpu
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/carplay/prebuilt/catplay_android:$(TARGET_COPY_OUT_SYSTEM)/bin/catplay_android \
    $(LOCAL_PATH)/carplay/prebuilt/scrcpy-sheldon.jar:$(TARGET_COPY_OUT_SYSTEM)/etc/carplay/scrcpy-server.jar \
    $(LOCAL_PATH)/carplay/defaults.sh:$(TARGET_COPY_OUT_SYSTEM)/etc/carplay/defaults.sh \
    $(LOCAL_PATH)/carplay/init.carplay.rc:$(TARGET_COPY_OUT_SYSTEM)/etc/init/carplay.rc \
    $(LOCAL_PATH)/carplay/Vendor_1209_Product_ca7a.idc:$(TARGET_COPY_OUT_VENDOR)/usr/idc/Vendor_1209_Product_ca7a.idc

BUILD_FINGERPRINT := google/adt2/adt2:9/PTT5.190307.001/5360859:user/dev-keys
