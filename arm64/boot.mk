# The compressed initrd size is only known after the Android ramdisk build.
sheldon_magisk := device/amazon/sheldon/carplay/magisk
sheldon_fdt_fix := device/amazon/sheldon/arm64/kernel-ramdisk.py
$(INSTALLED_BOOTIMAGE_TARGET): $(MKBOOTIMG) $(INTERNAL_BOOTIMAGE_FILES) $(BOOTIMAGE_EXTRA_DEPS) \
        $(call bootimage-to-kernel,$(INSTALLED_BOOTIMAGE_TARGET)) $(sheldon_fdt_fix) \
        $(HOST_OUT_EXECUTABLES)/fdtget $(HOST_OUT_EXECUTABLES)/fdtput \
        $(sheldon_magisk)/patch.py $(sheldon_magisk)/Magisk-v31.1.apk
	python3 $(sheldon_fdt_fix) $(call bootimage-to-kernel,$@) $(INSTALLED_RAMDISK_TARGET) $@.kernel $(HOST_OUT_EXECUTABLES)
	$(MKBOOTIMG) --kernel $@.kernel $(INTERNAL_BOOTIMAGE_ARGS) $(INTERNAL_MKBOOTIMG_VERSION_ARGS) $(BOARD_MKBOOTIMG_ARGS) --output $@.stock
	python3 $(sheldon_magisk)/patch.py --arm64-ramdisk $@.stock $@.ramdisk
	python3 $(sheldon_fdt_fix) $(call bootimage-to-kernel,$@) $@.ramdisk $@.kernel $(HOST_OUT_EXECUTABLES)
	$(MKBOOTIMG) --kernel $@.kernel $(subst $(INSTALLED_RAMDISK_TARGET),$@.ramdisk,$(INTERNAL_BOOTIMAGE_ARGS)) $(INTERNAL_MKBOOTIMG_VERSION_ARGS) $(BOARD_MKBOOTIMG_ARGS) --output $@
	$(call assert-max-image-size,$@,$(BOARD_BOOTIMAGE_PARTITION_SIZE))

$(call declare-1p-container,$(INSTALLED_BOOTIMAGE_TARGET),)
$(call declare-container-license-deps,$(INSTALLED_BOOTIMAGE_TARGET),$(INTERNAL_BOOTIMAGE_FILES) $(sheldon_fdt_fix) $(sheldon_magisk)/Magisk-v31.1.apk,$(PRODUCT_OUT)/:/)
UNMOUNTED_NOTICE_DEPS += $(INSTALLED_BOOTIMAGE_TARGET)

$(INSTALLED_RECOVERYIMAGE_TARGET): $(recoveryimage-deps) $(RECOVERYIMAGE_EXTRA_DEPS)
	$(call build-recoveryimage-target,$@,)
