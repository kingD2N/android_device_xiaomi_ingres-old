#
# Copyright (C) 2025 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

# Ingres Parts (baterai, thermal, mode game, layar & sentuhan, speaker). Diset sebelum
# sm8450-common: sakelar "High touch polling rate" di Setelan dipindah ke Ingres Parts (lihat common.mk).
INGRES_ADDONS_PARTS := true

# Dolby (kernel 6.6): Dolby Atmos AIDL dari Evolution X (hardware/dolby cnb-aidl: blob DAX3
# Sony Xperia 1 VII, DAP software, aplikasi Dolby berbasis Lunaris) + Dolby Vision AIDL.
# Sama dengan EvoX POCO F5 (marble) di sm8450-common cnb-6.6. Dolby lama (libswdap dll.) hanya
# punya antarmuka AELI, sedangkan HAL efek 6.6 hanya memuat efek AIDL.
# Matikan semua: INGRES_ADDONS_DOLBY := false (di sini dan BoardConfig.mk).
# Matikan Dolby Vision saja: INGRES_DOLBY_VISION := false.
# Harus sebelum sm8450-common: untuk tujuan yang sama, PRODUCT_COPY_FILES pertama yang dipakai
# (audio_effects_config.xml qcom parrot dari common, media_codecs_taro.xml dari vendor common).
INGRES_ADDONS_DOLBY := true
INGRES_DOLBY_VISION ?= true
ifeq ($(INGRES_ADDONS_DOLBY),true)
TARGET_INCLUDES_DolbyVision := $(INGRES_DOLBY_VISION)
$(foreach sku, taro diwali cape ukee parrot, \
    $(eval PRODUCT_COPY_FILES += \
        $(LOCAL_PATH)/audio/audio_effects_config_dolby.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio/sku_$(sku)/audio_effects_config.xml))
ifeq ($(INGRES_DOLBY_VISION),true)
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/configs/media/media_codecs_taro_dolby_vision.xml:$(TARGET_COPY_OUT_VENDOR)/etc/media_codecs_taro.xml
PRODUCT_VENDOR_PROPERTIES += \
    ro.vendor.display.dolbyvision.support=true
else
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/configs/media/media_codecs_taro_dolby.xml:$(TARGET_COPY_OUT_VENDOR)/etc/media_codecs_taro.xml
endif
PRODUCT_VENDOR_PROPERTIES += \
    ro.vendor.audio.dolby.dax.disable.fast.check=true \
    ro.vendor.audio.dolby.dax.support=true \
    ro.vendor.audio.dolby.surround.enable=true
# Spatial Audio Dolby tersedia tapi mati bawaan, dinyalakan manual per perangkat di
# Setelan > Suara > Audio spasial. Bawaan AOSP menyalakannya untuk headset (binaural)
# dan speaker (transaural), sehingga semua media lewat output spatializer; di 5.10
# spatializer membuat suara kresek di speaker, headset dan Bluetooth (common a36f9f6).
PRODUCT_VENDOR_PROPERTIES += \
    audio.spatializer.pose_predictor_type=2 \
    audio.spatializer.prediction_duration_ms=50 \
    ro.audio.spatializer_binaural_enabled_default=false \
    ro.audio.spatializer_enabled=true \
    ro.audio.spatializer_transaural_enabled_default=false \
    ro.audio.stereo_spatialization_enabled=true
endif

# Inherit from xiaomi sm8450-common
$(call inherit-product, device/xiaomi/sm8450-common/common.mk)

# HDR dan kecerahan adaptif: di kernel 6.6 ID layar ingres ...170 (port 130), sama dengan
# ROM stock, jadi yang terbaca file stock display_id_...170 dari vendor ingres. File itu
# memakai ambientLightHorizon MIUI (3000/1000 ms), akibatnya kecerahan adaptif tidak bisa
# turun lagi setelah terang. Pakai konfigurasi HDR ingres dari addons (tanpa tag itu).
# Harus sebelum vendor ingres: untuk tujuan yang sama, PRODUCT_COPY_FILES pertama yang dipakai.
ifneq ($(wildcard vendor/ingres/addons/displayconfig/display_ingres.xml),)
PRODUCT_COPY_FILES += \
    vendor/ingres/addons/displayconfig/display_ingres.xml:$(TARGET_COPY_OUT_VENDOR)/etc/displayconfig/display_id_4630946545580055170.xml \
    vendor/ingres/addons/displayconfig/display_ingres.xml:$(TARGET_COPY_OUT_VENDOR)/etc/displayconfig/display_port_130.xml
endif

# Inherit from the proprietary version
$(call inherit-product, vendor/xiaomi/ingres/ingres-vendor.mk)

# Paket tambahan: GameKeys, LED, Dolby Lunaris, JamesDSP, MIUI Camera
# (vendor/ingres/addons, lihat local manifest)
INGRES_ADDONS_ROM := los
# Dolby: INGRES_ADDONS_DOLBY diset di atas (sebelum sm8450-common); addons mewarisi
# hardware/dolby/dolby.mk (cnb-aidl).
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
