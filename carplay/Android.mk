# Official ARM64 release: https://github.com/F-e-n-y-x/CarLink/tree/v1.1.0
ifeq ($(TARGET_PRODUCT),lineage_sheldon_car)
LOCAL_PATH := $(call my-dir)/carlink
include $(CLEAR_VARS)
LOCAL_MODULE := CarLink
LOCAL_MODULE_CLASS := APPS
LOCAL_MULTILIB := 64
LOCAL_MODULE_SUFFIX := $(COMMON_ANDROID_PACKAGE_SUFFIX)
LOCAL_SRC_FILES := CarLink.apk
LOCAL_CERTIFICATE := PRESIGNED
# Do not repack compressed JNI libraries: that invalidates the upstream signature.
LOCAL_REPLACE_PREBUILT_APK_INSTALLED := $(LOCAL_PATH)/$(LOCAL_SRC_FILES)
LOCAL_PREBUILT_JNI_LIBS := $(patsubst $(LOCAL_PATH)/%,%,$(wildcard $(LOCAL_PATH)/jni/arm64/*.so))
ifeq ($(strip $(LOCAL_PREBUILT_JNI_LIBS)),)
$(error Run device/amazon/sheldon/carplay/prepare.sh before building CarLink)
endif
LOCAL_DEX_PREOPT := false
LOCAL_OPTIONAL_USES_LIBRARIES := androidx.window.extensions androidx.window.sidecar
LOCAL_INIT_RC := carlink.rc
LOCAL_REQUIRED_MODULES := CarLinkDefaults
LOCAL_LICENSE_KINDS := SPDX-license-identifier-AGPL-3.0
LOCAL_NOTICE_FILE := $(LOCAL_PATH)/LICENSE
include $(BUILD_PREBUILT)
endif
