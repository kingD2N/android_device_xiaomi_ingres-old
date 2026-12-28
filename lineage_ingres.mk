#
# Copyright (C) 2025 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

# /data tanpa enkripsi (decrypt). Wajib format data saat pertama kali flash.
# Build terenkripsi: DECRYPT=0 bash <script build>
TARGET_DECRYPTED_DATA ?= true

# Inherit from ingres device
$(call inherit-product, device/xiaomi/ingres/device.mk)

# Inherit from common lineage configuration
$(call inherit-product, vendor/lineage/config/common_full_phone.mk)

# GApps (build-ingres.sh GAPPS=1): paket GApps Android 17 dari Evolution-X vendor_gms (cnb).
# Pixel Launcher dibuang oleh build-ingres.sh supaya layar utama tetap Trebuchet (Launcher3).
ifeq ($(WITH_GMS),true)
$(call inherit-product-if-exists, vendor/gms/gms_full.mk)
DONT_DEXPREOPT_PREBUILTS := true
# APK Google (GoogleDialer, GoogleContacts, dll.) mendaftarkan uses-library yang tidak
# dicatat di Android.mk vendor_gms; EvoX melonggarkan pemeriksaannya dengan cara yang sama.
RELAX_USES_LIBRARY_CHECK := true
# Setelan framework untuk aplikasi Google (asisten, isi otomatis, Kesehatan Digital, dll.)
PRODUCT_PACKAGES += FrameworksResIngresGms
# baseline_setupwizard_enabled khusus Pixel Setup, yang tidak dipasang di sini
PRODUCT_PRODUCT_PROPERTIES += \
    ro.opa.eligible_device=true \
    ro.setupwizard.rotation_locked=true
endif

PRODUCT_NAME := lineage_ingres
PRODUCT_DEVICE := ingres
PRODUCT_MANUFACTURER := Xiaomi
PRODUCT_BRAND := Redmi
PRODUCT_MODEL := 21121210G

PRODUCT_BUILD_PROP_OVERRIDES += \
    BuildDesc="ingres-user 14 UKQ1.240624.001 OS2.0.8.0.ULJCNXM release-keys" \
    BuildFingerprint=Redmi/ingres/ingres:14/UKQ1.240624.001/OS2.0.8.0.ULJCNXM:user/release-keys \
    DeviceProduct=ingres \
    SystemName=ingres

PRODUCT_GMS_CLIENTID_BASE := android-xiaomi
