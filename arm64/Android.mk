# Official Obtainium APK; native libraries are loaded directly from the signed APK.
ifeq ($(TARGET_PRODUCT):$(TARGET_ARCH),lineage_sheldon_car:arm64)
LOCAL_PATH := $(call my-dir)
include $(CLEAR_VARS)
LOCAL_MODULE := Obtainium
LOCAL_MODULE_CLASS := APPS
LOCAL_MODULE_SUFFIX := $(COMMON_ANDROID_PACKAGE_SUFFIX)
LOCAL_MULTILIB := 64
LOCAL_SRC_FILES := prebuilt/Obtainium.apk
LOCAL_CERTIFICATE := PRESIGNED
LOCAL_REPLACE_PREBUILT_APK_INSTALLED := $(LOCAL_PATH)/$(LOCAL_SRC_FILES)
LOCAL_DEX_PREOPT := false
LOCAL_OPTIONAL_USES_LIBRARIES := androidx.window.extensions androidx.window.sidecar
LOCAL_INIT_RC := obtainium.rc
LOCAL_LICENSE_KINDS := SPDX-license-identifier-GPL-3.0-only
LOCAL_NOTICE_FILE := $(LOCAL_PATH)/prebuilt/Obtainium-LICENSE.txt
include $(BUILD_PREBUILT)
endif
