#
# Copyright (C) 2025 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

# Security patch level
VENDOR_SECURITY_PATCH := 2025-04-01

# /data tanpa enkripsi (lihat lineage_ingres.mk), dipakai recovery.fstab
TARGET_DECRYPTED_DATA ?= true

# RROS (vendor/rr) menyalakan OTA zstd (BOARD_OTA_ENABLE_REPLACE_ZSTD ?= true).
# Recovery pihak ketiga (TWRP/OrangeFox) umumnya belum paham payload zstd, jadi zip
# gagal diflash. Dimatikan (kembali ke xz) agar zip bisa diflash lewat TWRP/OFox.
BOARD_OTA_ENABLE_REPLACE_ZSTD := false

# Inherit from xiaomi sm8450-common
include device/xiaomi/sm8450-common/BoardConfigCommon.mk

# Inherit from the proprietary version
include vendor/xiaomi/ingres/BoardConfigVendor.mk

DEVICE_PATH := device/xiaomi/ingres

# Audio
AUDIO_FEATURE_ENABLED_CIRRUS_CALIBRATION_RESISTANCE := true
AUDIO_FEATURE_ENABLED_ULTRASOUND_PROXIMITY := true

# Kernel modules (kernel 6.6: driver ingres + LDO kamera WL2866D dan termistor konektor USB,
# di 5.10 dimuat dari daftar sm8450-common)
BOARD_VENDOR_KERNEL_MODULES_LOAD += \
    leds-aw22xxx.ko \
    qti-adc-tm.ko \
    wl2866d_ldo.ko \
    xm_gamekey.ko

# Properties
TARGET_SYSTEM_PROP += $(DEVICE_PATH)/properties/system.prop
TARGET_VENDOR_PROP += $(DEVICE_PATH)/properties/vendor.prop

# Screen density
TARGET_SCREEN_DENSITY := 395

# Paket tambahan (GameKeys, LED, Dolby Lunaris, JamesDSP, MIUI Camera)
INGRES_ADDONS_ROM := los
# Ingres Parts
INGRES_ADDONS_PARTS := true
# Dolby AIDL (hardware/dolby cnb-aidl), samakan dengan device.mk
INGRES_ADDONS_DOLBY := true
-include vendor/ingres/addons/BoardConfigAddons.mk

ifeq ($(INGRES_ADDONS_DOLBY),true)
# hardware/dolby memasang manifest VINTF Dolby Vision (DVS) lewat PRODUCT_COPY_FILES
BUILD_BROKEN_VINTF_PRODUCT_COPY_FILES := true
BOARD_VENDOR_SEPOLICY_DIRS += $(DEVICE_PATH)/sepolicy/dolby
endif
