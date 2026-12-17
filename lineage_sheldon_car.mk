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

$(call inherit-product, $(SRC_TARGET_DIR)/product/full_base.mk)
$(call inherit-product, device/amazon/sheldon/device.mk)
$(call inherit-product, vendor/lineage/config/common_mini_tablet_wifionly.mk)

PRODUCT_NAME := lineage_sheldon_car
include device/amazon/sheldon/carplay/common.mk

PRODUCT_PACKAGES += SheldonCarProvision AudioFX Eleven CarLink SheldonMagisk carplay-video

PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/carplay/okcarlink/init.rc:$(TARGET_COPY_OUT_SYSTEM)/etc/init/carplay-okcarlink.rc \
    $(LOCAL_PATH)/carplay/okcarlink/usb.sh:$(TARGET_COPY_OUT_SYSTEM)/etc/carplay/okcarlink.sh \
    $(LOCAL_PATH)/carplay/okcarlink/LICENSE:$(TARGET_COPY_OUT_SYSTEM)/etc/carplay/okcarlink.LICENSE \
    $(LOCAL_PATH)/carplay/okcarlink/out/okcar-link.dex:$(TARGET_COPY_OUT_SYSTEM)/etc/carplay/okcar-link.dex \
    $(LOCAL_PATH)/carplay/okcarlink/out/okcar-ffs-usbmux:$(TARGET_COPY_OUT_SYSTEM)/bin/okcar-ffs-usbmux \
    $(LOCAL_PATH)/carplay/okcarlink/out/okcar-uinputd:$(TARGET_COPY_OUT_SYSTEM)/bin/okcar-uinputd \
    $(LOCAL_PATH)/carplay/okcarlink/out/okcar-uinput-touch.idc:$(TARGET_COPY_OUT_SYSTEM)/usr/idc/okcar-uinput-touch.idc
PRODUCT_PACKAGE_OVERLAYS += $(LOCAL_PATH)/carplay/overlay
PRODUCT_VENDOR_PROPERTIES += persist.vendor.carplay.enable=1 persist.vendor.carplay.screen_off=1
# The native encoder captures the original Lineage bootanimation layer.
PRODUCT_SYSTEM_PROPERTIES += ro.config.wallpaper=/system/media/carplay/black.png

PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/carplay/carlink/default-permissions.xml:$(TARGET_COPY_OUT_SYSTEM)/etc/default-permissions/carlink.xml \
    $(LOCAL_PATH)/carplay/black.png:$(TARGET_COPY_OUT_SYSTEM)/media/carplay/black.png \
    $(LOCAL_PATH)/permissions/car.xml:$(TARGET_COPY_OUT_SYSTEM)/etc/permissions/sheldon_car.xml
