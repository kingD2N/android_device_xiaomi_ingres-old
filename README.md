Copyright (C) 2025 The LineageOS Project

Device configuration for Redmi K50 Gaming/POCO F4 GT
=========================================

The Redmi K50 Gaming/POCO F4 GT (codenamed _"ingres"_) is a high-end gaming smartphone from Redmi/POCO.

It was globally released in Feb 2022.

## Device specifications

Basic   | Spec Sheet
-------:|:-------------------------
Platform | Snapdragon® 8 Gen 1 (SM8450)
RAM & Storage | 8GB/128GB, 12GB/256GB (LPDDR5 RAM, UFS 3.1 storage)
Shipped Android Version | 12
Battery | Non-removable, 4700 mAh
Display | 6.67" OLED, 120Hz, 2400x1080 (~395 ppi)
Rear camera | 64MP IMX686 wide angle, 8MP ultra wide-angle, 2MP macro
Front camera | 20MP IMX596 in-display

## Device picture

![POCO F4 GT](https://i01.appmifile.com/webfile/globalimg/products/pc/poco-f4-gt/specs01.png "POCO F4 GT in all colours")

## Build LineageOS 24.0 (Android 17)

| Bagian | Repo | Branch |
|---|---|---|
| Device // ingres | [kingD2N/android_device_xiaomi_ingres-old](https://github.com/kingD2N/android_device_xiaomi_ingres-old) | lineage-24.0 |
| Device // common | [kingD2N/Ingres_device_xiaomi_sm8450-common](https://github.com/kingD2N/Ingres_device_xiaomi_sm8450-common) | lineage-24.0 |
| Vendor // ingres | kingD2N/proprietary_vendor_xiaomi_ingres | lineage-24.0 |
| Vendor // common | [TheMuppets/proprietary_vendor_xiaomi_sm8450-common](https://github.com/TheMuppets/proprietary_vendor_xiaomi_sm8450-common) | lineage-24.0 |
| Kernel | [kingD2N/android_kernel_xiaomi_sm8450](https://github.com/kingD2N/android_kernel_xiaomi_sm8450) | lineage-24.0 |
| Kernel module | [LineageOS/android_kernel_xiaomi_sm8450-modules](https://github.com/LineageOS/android_kernel_xiaomi_sm8450-modules) | lineage-24.0 |
| Kernel device tree | [kingD2N/android_kernel_xiaomi_sm8450-devicetrees](https://github.com/kingD2N/android_kernel_xiaomi_sm8450-devicetrees) | lineage-24.0 |

Cara paling mudah (skrip otomatis, jalan di byobu):

```bash
curl -fsSL -o ~/build-ingres.sh https://raw.githubusercontent.com/kingD2N/android_device_xiaomi_ingres-old/lineage-24.0/build-ingres.sh
bash ~/build-ingres.sh          # sync + build (varian user)
bash ~/build-ingres.sh status   # cek progres
```

| Perintah | Fungsi |
|---|---|
| `bash ~/build-ingres.sh` | sync + build |
| `bash ~/build-ingres.sh sync` / `build` | hanya sync / hanya build |
| `bash ~/build-ingres.sh status` | lihat progres |
| `bash ~/build-ingres.sh upload` | upload ulang hasil ke GoFile |
| `bash ~/build-ingres.sh bersih [folder]` | hapus source ROM lain (default `~/lunaris`) |
| `bash ~/build-ingres.sh reset-ingres` | hapus repo ingres/xiaomi lalu sync ulang |
| `bash ~/build-ingres.sh clean` | hapus `out/` dan `~/hasil-los24` |

Varian default **user**; debug: `VARIANT=userdebug bash ~/build-ingres.sh`. Hasil di `~/hasil-los24`
dan otomatis diupload ke GoFile (matikan dengan `GOFILE=0`).

Manual:

```bash
repo init -u https://github.com/LineageOS/android.git -b lineage-24.0 --git-lfs --no-clone-bundle
mkdir -p .repo/local_manifests
curl -L -o .repo/local_manifests/ingres.xml \
  https://raw.githubusercontent.com/kingD2N/android_device_xiaomi_ingres-old/lineage-24.0/local_manifests/ingres.xml
repo sync -c -j$(nproc --all) --force-sync --no-clone-bundle --no-tags
source build/envsetup.sh
breakfast ingres
m bacon
```

## Decrypt

`/data` **tanpa enkripsi** secara default (`TARGET_DECRYPTED_DATA := true`): wajib Format Data saat pertama
flash. Build terenkripsi: `DECRYPT=0 bash ~/build-ingres.sh`.

## Firmware

ROM ini **tidak** membawa firmware (sama seperti ROM AOSP/LineageOS pada umumnya): zip hanya
berisi partisi ROM (boot, dtbo, vendor_boot, recovery, system, system_ext, product, vendor,
vendor_dlkm, odm, vbmeta). Blob vendor diambil dari HyperOS **OS2.0.8.0.ULJCNXM**, jadi
pastikan firmware di HP sudah OS2.0.8.0 (atau versi HyperOS 2 terbaru) sebelum memasang ROM.

Image firmware OS2.0.8.0 tersedia di release
[ingres-firmware-OS2.0.8.0.ULJCNXM](https://github.com/kingD2N/firmware_Update/releases/tag/ingres-firmware-OS2.0.8.0.ULJCNXM)
untuk di-flash manual lewat fastboot (`fastboot flash <partisi>_a <partisi>.img` dan `_b`).

## Paket tambahan

Setiap build otomatis membawa: **GameKeys**, **LED** (app Leds + lampu status notifikasi/baterai),
**Dolby Lunaris**, **JamesDSP**, dan **MIUI Camera**. Sumbernya ada di local manifest
(`vendor/ingres/addons` = [kingD2N/LED_ingres_for_Notifikasi_system](https://github.com/kingD2N/LED_ingres_for_Notifikasi_system/tree/addons) branch `addons`).
Matikan satu paket di `device.mk` sebelum baris addons, misal `INGRES_ADDONS_MIUICAMERA := false`.

## Tambalan build (sama dengan EvoX)

`build-rros.sh` memasang ini otomatis; matikan satu dengan variabel di depan perintah:

| Tambalan | Bawaan | Matikan |
|---|---|---|
| Gboard ingres (Gboard Patches + setelan bawaan), Play Store tidak bisa update diam-diam | nyala (build GApps) | `GBOARD_STOCK=1` |
| Glimpse (galeri) di samping Google Photos | nyala | `GLIMPSE=0` |
| Blur di belakang dialog pemasang aplikasi (PackageInstaller Lunaris) | nyala | `INSTALLER_BLUR=0` |
| Game Space RROS dibuang, mode game diurus Ingres Parts | dibuang | `GAMESPACE=1` |
| Game Dashboard Google (ikon stik di game) dibuang | dibuang | `GAME_DASHBOARD=1` |

Tombol "Hapus semua" di Recents sudah bawaan Launcher3 RROS (Setelan Launcher > Recents).

## Kernel Linux 6.6 (branch `rros-17.0-6.6`)

Branch ini = device tree RROS + perubahan kernel 6.6 yang sama dengan EvoX 6.6 (`evox-cnb-6.6`,
sudah jalan normal di HP). Dipakai otomatis oleh `build-rros.sh` saat `KERNEL66=1`
(menu server: **rros66**); sync berikutnya tanpa `KERNEL66=1` kembali ke kernel 5.10.

| Bagian | Repo | Branch |
|---|---|---|
| Device // common | kingD2N/Ingres_device_xiaomi_sm8450-common | lineage-24.0-6.6 |
| Vendor // ingres | kingD2N/proprietary_vendor_xiaomi_ingres | lineage-24.0-6.6 |
| Vendor // common | cupid-development/proprietary_vendor_xiaomi_sm8450-common | lineage-24.0-6.6 |
| Kernel / devicetree / modul vendor (kleaf) | kingD2N/android_kernel_xiaomi_sm8450-6.6, -devicetrees, -modules-6.6 | lineage-24.0-6.6 |
| HAL display, audio-ar, PAL 6.6 | Evolution-X/hardware_qcom_display, hardware_qcom_audio-ar, vendor_qcom_opensource_arpal-lx | cnb-caf-sm8450-6.6 |

HAL display LineageOS belum menyalakan SnapAlloc untuk waipio; tanpa fork Evolution X itu
SurfaceFlinger abort (bootloop), jadi tiga HAL di atas diganti lewat local manifest.

Dolby memakai stack AIDL Evolution X
([kingD2N/hardware_dolby](https://github.com/kingD2N/hardware_dolby/tree/cnb-aidl) branch `cnb-aidl`):
Dolby Atmos, aplikasi Dolby berbasis Lunaris, Spatial Audio (mati bawaan, nyalakan manual di
Setelan > Suara), dan Dolby Vision. Matikan Dolby dengan `INGRES_ADDONS_DOLBY := false`
(di `device.mk` dan `BoardConfig.mk`), atau Dolby Vision saja dengan `INGRES_DOLBY_VISION := false`.
