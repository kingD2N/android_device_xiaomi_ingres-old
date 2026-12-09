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
# Kernel 6.6: efek suara Dolby (Lunaris) belum bisa. HAL efek AIDL 6.6
# (libaudioeffecthal.qti) hanya memuat library efek AIDL (createEffect/queryEffect),
# sedangkan libswdap/libswgamedap/libswvqe Dolby hanya punya antarmuka lama (AELI) yang
# di 5.10 dimuat lewat audio_effects.xml. Perlu jembatan AELI -> AIDL dulu.
INGRES_ADDONS_DOLBY := false
$(call inherit-product-if-exists, vendor/ingres/addons/addons.mk)

# SELinux Treble Labeling (Android 17): label app GameKeys/MIUI Camera/Dolby dari
# paket tambahan ada di sepolicy vendor; laporkan sebagai peringatan saja
PRODUCT_ENFORCE_SELINUX_TREBLE_LABELING := false

# Audio configs
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/audio/mixer_paths_waipio_mtp.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio/sku_taro/mixer_paths_waipio_mtp.xml \
    $(LOCAL_PATH)/audio/resourcemanager_waipio_mtp.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio/sku_taro/resourcemanager_waipio_mtp.xml \
    $(LOCAL_PATH)/audio/usecaseKvManager.xml:$(TARGET_COPY_OUT_VENDOR)/etc/usecaseKvManager.xml

# Gboard ingres (build-evox.sh fix_gboard): Play Store tidak bisa update Gboard mod diam-diam.
# Penanda hanya dibuat saat Gboard ingres terpasang; GBOARD_STOCK=1 = Gboard GMS biasa.
ifneq ($(wildcard vendor/gms/.ingres-gboard-mod),)
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/configs/sysconfig/ingres-gboard-update-owner.xml:$(TARGET_COPY_OUT_SYSTEM_EXT)/etc/sysconfig/ingres-gboard-update-owner.xml
endif

# Overlay
PRODUCT_PACKAGES += \
    SettingsProviderResIngres \
    WifiResIngres \
    FrameworksResIngres \
    SystemUIResIngres \
    ApertureResIngres \
    NfcResIngres \
    SettingsResIngres

# Galeri bawaan EvoX (Glimpse). EvoX hanya memasangnya di build vanilla, dan di build GApps
# Google Photos menimpanya; build-evox.sh (fix_glimpse) mencabut Glimpse dari daftar override
# Photos sehingga Glimpse ikut terpasang di samping Google Photos.
PRODUCT_PACKAGES += \
    Glimpse

# Soong namespaces
PRODUCT_SOONG_NAMESPACES += \
    $(LOCAL_PATH)
