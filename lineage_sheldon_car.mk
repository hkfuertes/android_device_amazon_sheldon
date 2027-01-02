#
# Copyright (C) 2025 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

# Lab build only: all ADB clients (including TCP 5555) get root without RSA.
ifeq ($(TARGET_PRODUCT)-$(TARGET_BUILD_VARIANT),lineage_sheldon_car-userdebug)
WITH_ADB_INSECURE := true
PRODUCT_SYSTEM_PROPERTIES += service.adb.root=1
PRODUCT_COPY_FILES += device/amazon/sheldon/carplay/init.wifi-seed.rc:$(TARGET_COPY_OUT_SYSTEM)/etc/init/sheldon-wifi-seed.rc
endif

$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/full_base.mk)
$(call inherit-product, device/amazon/sheldon/device.mk)
$(call inherit-product, vendor/lineage/config/common_mini_tablet_wifionly.mk)

PRODUCT_NAME := lineage_sheldon_car
include device/amazon/sheldon/carplay/common.mk

PRODUCT_PACKAGES += SheldonCarProvision AudioFX Eleven CarLink SheldonMagisk Obtainium
PRODUCT_COPY_FILES += $(call find-copy-subdir-files,*.json,$(LOCAL_PATH)/arm64/obtainium,$(TARGET_COPY_OUT_SYSTEM)/etc/obtainium)
PRODUCT_COPY_FILES += $(LOCAL_PATH)/carplay/carlink/default-permissions.xml:$(TARGET_COPY_OUT_SYSTEM)/etc/default-permissions/carlink.xml
PRODUCT_COPY_FILES += $(call find-copy-subdir-files,*.ko,$(LOCAL_PATH)/arm64/prebuilt/modules,$(TARGET_COPY_OUT_VENDOR)/lib/modules)
PRODUCT_PACKAGE_OVERLAYS += $(LOCAL_PATH)/carplay/overlay
PRODUCT_VENDOR_PROPERTIES += persist.vendor.carplay.screen_off=1
# LK truncates the kernel command line. Supply the Wi-Fi default from system instead.
PRODUCT_SYSTEM_PROPERTIES += ro.boot.wificountrycode=ES
# Send pre-encoded dots while Android boots; no local bootanimation to render.
PRODUCT_SYSTEM_PROPERTIES += ro.config.wallpaper=/system/media/carplay/black.png debug.sf.nobootanimation=1

PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/carplay/settings/default-permissions.xml:$(TARGET_COPY_OUT_SYSTEM)/etc/default-permissions/sheldon-name.xml \
    $(LOCAL_PATH)/carplay/black.png:$(TARGET_COPY_OUT_SYSTEM)/media/carplay/black.png \
    $(LOCAL_PATH)/permissions/car.xml:$(TARGET_COPY_OUT_SYSTEM)/etc/permissions/sheldon_car.xml
