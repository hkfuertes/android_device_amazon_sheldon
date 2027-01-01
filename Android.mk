#
# Copyright (C) 2025 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

LOCAL_PATH := $(call my-dir)

ifeq ($(TARGET_DEVICE),sheldon)
include $(call all-makefiles-under,$(LOCAL_PATH))

ifeq ($(TARGET_PRODUCT):$(TARGET_ARCH),lineage_sheldon_car:arm64)
# WSEGL and libhardware must share one gralloc instance and buffer registry.
sheldon_gralloc_dirs := $(TARGET_OUT_VENDOR)/lib/hw $(TARGET_OUT_VENDOR)/lib64/hw
$(foreach dir,$(sheldon_gralloc_dirs),$(call symlink-file,$(dir)/gralloc.mt8695.so,gralloc.mt8695.so,$(dir)/gralloc.rogue.so))
ALL_DEFAULT_INSTALLED_MODULES += $(addsuffix /gralloc.rogue.so,$(sheldon_gralloc_dirs))
endif
endif
