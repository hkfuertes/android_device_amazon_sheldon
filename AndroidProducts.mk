#
# Copyright (C) 2025 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

PRODUCT_MAKEFILES := \
    $(LOCAL_DIR)/lineage_sheldon.mk \
    $(LOCAL_DIR)/lineage_sheldon_tab.mk \
    $(LOCAL_DIR)/lineage_sheldon_car.mk \
    $(LOCAL_DIR)/lineage_sheldon_phone.mk

COMMON_LUNCH_CHOICES := \
    lineage_sheldon-user \
    lineage_sheldon-userdebug \
    lineage_sheldon-eng \
    lineage_sheldon_tab-userdebug \
    lineage_sheldon_car-userdebug \
    lineage_sheldon_phone-userdebug
