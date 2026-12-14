#
# Copyright (C) 2025 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

# Ingres Parts (baterai, thermal, mode game, layar & sentuhan, speaker). Diset sebelum
# sm8450-common: sakelar "High touch polling rate" di Setelan dipindah ke Ingres Parts (lihat common.mk).
INGRES_ADDONS_PARTS := true

# Inherit from xiaomi sm8450-common
$(call inherit-product, device/xiaomi/sm8450-common/common.mk)

# Inherit from the proprietary version
$(call inherit-product, vendor/xiaomi/ingres/ingres-vendor.mk)

# Paket tambahan: GameKeys, LED, Dolby Lunaris, JamesDSP, MIUI Camera
# (vendor/ingres/addons, lihat local manifest)
INGRES_ADDONS_ROM := los
$(call inherit-product-if-exists, vendor/ingres/addons/addons.mk)

# SELinux Treble Labeling (Android 17): label app GameKeys/MIUI Camera/Dolby dari
# paket tambahan ada di sepolicy vendor; laporkan sebagai peringatan saja
PRODUCT_ENFORCE_SELINUX_TREBLE_LABELING := false

# Audio configs
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/audio/mixer_paths_waipio_mtp.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio/sku_taro/mixer_paths_waipio_mtp.xml \
    $(LOCAL_PATH)/audio/resourcemanager_waipio_mtp.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio/sku_taro/resourcemanager_waipio_mtp.xml \
    $(LOCAL_PATH)/audio/usecaseKvManager.xml:$(TARGET_COPY_OUT_VENDOR)/etc/usecaseKvManager.xml

# Kecerahan otomatis halus: konfigurasi layar MIUI dengan laju transisi sendiri. Dipasang di
# /product karena DisplayDeviceConfig membaca /product lebih dulu daripada /vendor.
# ID layar di ROM ini 4630946545580055169 (port 129, sama dengan addons dan sidik jari);
# 4630946545580055170 adalah nama berkas MIUI, tetap dipasang untuk jaga-jaga.
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/configs/displayconfig/display_ingres.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/displayconfig/display_id_4630946545580055169.xml \
    $(LOCAL_PATH)/configs/displayconfig/display_ingres.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/displayconfig/display_id_4630946545580055170.xml

# Gboard ingres (build-rros.sh fix_gboard): Play Store tidak bisa update Gboard mod diam-diam.
# Penanda hanya dibuat saat Gboard ingres terpasang; GBOARD_STOCK=1 = Gboard GMS biasa.
ifneq ($(WITH_GMS),false)
ifneq ($(wildcard vendor/gms/.ingres-gboard-mod),)
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/configs/sysconfig/ingres-gboard-update-owner.xml:$(TARGET_COPY_OUT_SYSTEM_EXT)/etc/sysconfig/ingres-gboard-update-owner.xml
endif
endif

# Overlay
PRODUCT_PACKAGES += \
    SettingsProviderResIngres \
    WifiResIngres \
    FrameworksResIngres \
    SystemUIResIngres \
    ApertureResIngres \
    NfcResIngres

# Soong namespaces
PRODUCT_SOONG_NAMESPACES += \
    $(LOCAL_PATH)
