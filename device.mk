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
# JamesDSP (bawaan Lunaris sejak 21/12/2026, DOLBY=0 di build-lunaris.sh): hardware/dolby tidak
# disinkron, jadi Dolby dan Audio Spasial tidak dipasang. Dolby DAP crash (SIGILL libswdap) setiap
# menyala di Lunaris A16. JamesDSP dibuka dari Ingres Parts > Fitur lain (ikonnya disembunyikan).
ifeq ($(wildcard hardware/dolby/dolby.mk),)
INGRES_ADDONS_DOLBY := false
INGRES_ADDONS_JAMESDSP := true
endif
$(call inherit-product-if-exists, vendor/ingres/addons/addons.mk)

# Audio. Bawaan: JamesDSP (lihat atas). Preset suara ingres (backup JamesDSP kingD2N 01/11/2026:
# bass, convolver Dolby Surround, DDC MONSTER DNA, Liveprog Gemini 8 band, postgain 8 dB) dipasang
# dari Ingres Parts > Fitur lain > Pasang preset suara ingres.
# DOLBY=1 saat sync: Dolby ROM A17 = hardware/dolby Gurinbone sony-A17-test tanpa aplikasi +
# LunarisDolby dari packages/apps/DolbyUI, sama dengan RROS, EvoX dan LOS24 (sm8450-common
# lineage-24.0). DOLBY=1 DOLBY_A17=0: Dolby Ghosuto 16 (aplikasi LunarisDolby ada di dalamnya).
# Database DMS dibuang sekali saat Dolby berganti (dirty flash): database Dolby yang lain membuat
# DMS crash, tanpa suara (configs/dolby/init.ingres.dolby-*.rc).
ifeq ($(wildcard hardware/dolby/dolby.mk),)
PRODUCT_COPY_FILES += \
    device/xiaomi/ingres/configs/jamesdsp/ingres-preset.tar:$(TARGET_COPY_OUT_PRODUCT)/etc/jamesdsp/ingres-preset.tar
# Bawaan JamesDSP: Mode Legacy mati, Pemrosesan Ditingkatkan menyala (overlay/JamesDSP)
PRODUCT_PACKAGES += \
    JamesDSPResIngres
else ifneq ($(wildcard packages/apps/DolbyUI/LunarisDolby/Android.bp),)
PRODUCT_PACKAGES += \
    LunarisDolby
PRODUCT_COPY_FILES += \
    device/xiaomi/ingres/configs/dolby/init.ingres.dolby-a17.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/init.ingres.dolby.rc
# Audio spasial juga untuk konten stereo, seperti ROM A17 (dolby.mk Gurinbone menyetelnya di
# system_ext; vendor menimpa system_ext, jadi di sini juga true). Properti Dolby bawaan Ghosuto
# yang tidak disetel Gurinbone ikut dipasang supaya Lunaris melihat Dolby seperti biasa. DAP tidak
# dikunci bypass saat volume sangat kecil (sama dengan sm8450-common lineage-24.0).
PRODUCT_VENDOR_PROPERTIES += \
    ro.audio.stereo_spatialization_enabled=true \
    ro.vendor.audio.dolby.dax.support=true \
    ro.vendor.audio.dolby.surround.enable=true \
    ro.vendor.dolby.dap_bypassed_on_tiny_volume=0
else
# Dolby Ghosuto: audio spasial stereo (musik, YouTube, game) sengaja tidak dinyalakan. Layanan
# Dolby vendor (DMS) menerapkan ulang ±30 setelan setiap pemutar membuat track baru (next lagu
# manual); lewat audio spasial stereo, mesin spasial Dolby ikut diatur ulang dan terdengar seperti
# kaset rusak 1-2 detik (log 20/12/2026, juga saat aplikasi Dolby dimatikan). Konten multichannel
# (5.1/7.1) tetap memakai audio spasial; sakelar Audio Spasial memilih profil Dolby
# (fix_dolby_spatial_switch di build-lunaris.sh).
PRODUCT_VENDOR_PROPERTIES += \
    ro.audio.stereo_spatialization_enabled=false
PRODUCT_COPY_FILES += \
    device/xiaomi/ingres/configs/dolby/init.ingres.dolby-ghosuto.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/init.ingres.dolby.rc
endif

# Audio configs
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/audio/mixer_paths_waipio_mtp.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio/sku_taro/mixer_paths_waipio_mtp.xml \
    $(LOCAL_PATH)/audio/resourcemanager_waipio_mtp.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio/sku_taro/resourcemanager_waipio_mtp.xml \
    $(LOCAL_PATH)/audio/usecaseKvManager.xml:$(TARGET_COPY_OUT_VENDOR)/etc/usecaseKvManager.xml

# Overlay
PRODUCT_PACKAGES += \
    SettingsProviderResIngres \
    SettingsResIngres \
    WifiResIngres \
    FrameworksResIngres \
    SystemUIResIngres \
    ApertureResIngres \
    NfcResIngres

# Soong namespaces
PRODUCT_SOONG_NAMESPACES += \
    $(LOCAL_PATH)

# Gboard ingres (fix_gboard di skrip build): Play Store tidak bisa update Gboard mod diam-diam.
# Penanda hanya dibuat saat Gboard ingres terpasang; GBOARD_STOCK=1 = Gboard GApps biasa.
ifneq ($(wildcard vendor/gms/.ingres-gboard-mod vendor/pixel/gms/.ingres-gboard-mod vendor/google/gms/.ingres-gboard-mod),)
PRODUCT_COPY_FILES += \
    device/xiaomi/ingres/configs/sysconfig/ingres-gboard-update-owner.xml:$(TARGET_COPY_OUT_SYSTEM_EXT)/etc/sysconfig/ingres-gboard-update-owner.xml
endif
