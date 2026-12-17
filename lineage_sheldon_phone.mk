#
# Copyright (C) 2025 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

# Inherit from those products. Most specific first.
$(call inherit-product, $(SRC_TARGET_DIR)/product/full_base.mk)

# Inherit from device makefile.
$(call inherit-product, device/amazon/sheldon/device.mk)

# No camera hardware on the stick: LOS knob drops the Aperture camera app.
# Must be set before inheriting the common config below.
PRODUCT_NO_CAMERA := true

# Phone flavour of LineageOS without telephony: common_full_phone.mk minus telephony.mk
# (tablet_wifionly would add window_extensions + tablet characteristics, which misbehaved on the car screen).
$(call inherit-product, vendor/lineage/config/common_full.mk)
$(call inherit-product, vendor/lineage/config/wifionly.mk)
PRODUCT_PACKAGES += LatinIME SheldonProvision
PRODUCT_PACKAGE_OVERLAYS += vendor/lineage/overlay/dictionaries
PRODUCT_ENFORCE_RRO_EXCLUDED_OVERLAYS += vendor/lineage/overlay/dictionaries

PRODUCT_NAME := lineage_sheldon_phone
include device/amazon/sheldon/carplay/common.mk

PRODUCT_PACKAGES += BtMouseAutoPair
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/btmouse/btmousepair:$(TARGET_COPY_OUT_SYSTEM)/bin/btmousepair \
    $(LOCAL_PATH)/btmouse/default-permissions.xml:$(TARGET_COPY_OUT_SYSTEM)/etc/default-permissions/btmouse.xml \
    $(LOCAL_PATH)/btmouse/privapp-permissions.xml:$(TARGET_COPY_OUT_SYSTEM)/etc/permissions/privapp-permissions-com.amazon.sheldon.btmouse.xml

# Diagnostic build: HDMI restore, persistent traces and audio test track.
PRODUCT_SYSTEM_PROPERTIES += persist.logd.logpersistd=logcatd
PRODUCT_VENDOR_PROPERTIES += persist.vendor.carplay.enable=0
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/carplay/init.phone.rc:$(TARGET_COPY_OUT_SYSTEM)/etc/init/carplay-phone.rc \
    $(LOCAL_PATH)/carplay/log-recovery.sh:$(TARGET_COPY_OUT_SYSTEM)/etc/carplay/log-recovery.sh \
    $(LOCAL_PATH)/carplay/media/jazz_in_paris.mp3:$(TARGET_COPY_OUT_SYSTEM)/media/carplay/jazz_in_paris.mp3
