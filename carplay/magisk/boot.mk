# Use the stock mkbootimg arguments. Only the car boot ramdisk gets Magisk.
sheldon_magisk := device/amazon/sheldon/carplay/magisk
$(INSTALLED_BOOTIMAGE_TARGET): $(MKBOOTIMG) $(INTERNAL_BOOTIMAGE_FILES) $(BOOTIMAGE_EXTRA_DEPS) \
        $(call bootimage-to-kernel,$(INSTALLED_BOOTIMAGE_TARGET)) $(sheldon_magisk)/patch.py $(sheldon_magisk)/Magisk-v31.1.apk
	$(MKBOOTIMG) --kernel $(call bootimage-to-kernel,$@) $(INTERNAL_BOOTIMAGE_ARGS) $(INTERNAL_MKBOOTIMG_VERSION_ARGS) $(BOARD_MKBOOTIMG_ARGS) --output $@.stock
	python3 $(sheldon_magisk)/patch.py $@.stock $@
	$(call assert-max-image-size,$@,$(BOARD_BOOTIMAGE_PARTITION_SIZE))

$(call declare-1p-container,$(INSTALLED_BOOTIMAGE_TARGET),)
$(call declare-container-license-deps,$(INSTALLED_BOOTIMAGE_TARGET),$(INTERNAL_BOOTIMAGE_FILES) $(sheldon_magisk)/Magisk-v31.1.apk,$(PRODUCT_OUT)/:/)
UNMOUNTED_NOTICE_DEPS += $(INSTALLED_BOOTIMAGE_TARGET)

# With BOARD_CUSTOM_BOOTIMG_MK, AOSP already included --kernel in the recovery args.
$(INSTALLED_RECOVERYIMAGE_TARGET): $(recoveryimage-deps) $(RECOVERYIMAGE_EXTRA_DEPS)
	$(call build-recoveryimage-target,$@,)
