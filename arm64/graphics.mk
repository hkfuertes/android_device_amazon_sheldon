# Keep Amazon's ARM32 media libraries. Replace the old Rogue stack as a unit.
sheldon_gpu := device/amazon/sheldon/arm64/prebuilt/vendor
ifeq ($(wildcard $(sheldon_gpu)/lib64/egl/libEGL_mtk.so),)
$(error Run arm64/stage.py with the matching kernel and local donor first)
endif
PRODUCT_COPY_FILES := $(filter-out \
    %/rgx.fw.signed %/gralloc.mt8695.so %/vulkan.mt8695.so %/android.hardware.vulkan.compute.xml \
    %/android.hardware.vulkan.level.xml %/android.hardware.vulkan.version.xml \
    %/libEGL_POWERVR_ROGUE.so %/libGLESv1_CM_POWERVR_ROGUE.so %/libGLESv2_POWERVR_ROGUE.so \
    %/libIMGegl.so %/libPVROCL.so %/libPVRScopeServices.so %/libglslcompiler.so %/libusc.so \
    %/libsrv_um.so %/libgralloc_extra.so %/libmtk_eglx.so %/libmtk_gralloc_common.so,\
    $(PRODUCT_COPY_FILES))
PRODUCT_COPY_FILES += $(call find-copy-subdir-files,*,$(sheldon_gpu),$(TARGET_COPY_OUT_VENDOR))
PRODUCT_VENDOR_PROPERTIES += ro.hardware.egl=mtk
