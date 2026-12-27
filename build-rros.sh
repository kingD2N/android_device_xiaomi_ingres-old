#!/usr/bin/env bash
#
# Build ResurrectedRemix OS 17 (Android 17, basis LineageOS 24) untuk POCO F4 GT (ingres) - satu perintah.
#
#   bash build-rros.sh            # sync + build (otomatis jalan di byobu)
#   bash build-rros.sh sync       # hanya sync source
#   bash build-rros.sh build      # hanya build (lanjut dari build sebelumnya)
#   bash build-rros.sh status     # lihat progres build yang sedang jalan
#   bash build-rros.sh upload     # upload ulang isi ~/hasil-rros ke GoFile
#   bash build-rros.sh clean      # hapus hasil build lama (out/) lalu berhenti
#   bash build-rros.sh bersih ~/aospa   # hapus source ROM lain / folder lama
#   bash build-rros.sh reset-ingres     # hapus repo ingres/xiaomi lama lalu sync ulang
#   bash build-rros.sh cek66      # cek commit source kernel 6.6 + fstab (tanpa build)
#
# Pengaturan (opsional, isi sebelum perintah, contoh: VARIANT=userdebug bash build-rros.sh):
#   SRC=~/rros         folder source
#   JOBS=<angka>       jumlah job build (default: tanpa batas, semua core)
#   VARIANT=user       user (rilis, default) / userdebug / eng
#   GAPPS=1            build dengan GApps (default, vendor/gms bawaan RROS)
#   GAPPS=0            build vanilla tanpa GApps
#   GAPPS=both         build dua-duanya berurutan (GApps lalu vanilla)
#   DECRYPT=0          /data terenkripsi seperti biasa (default: decrypt)
#   DAX_STOCK=1       tuning Dolby Atmos bawaan hardware/dolby (default: tuning speaker ingres)
#   SPATIAL=0          tanpa Audio spasial Dolby (default: nyala, jalur deep buffer anti kresek)
#   DV_TMAX=800        batas terang Dolby Vision (nit) layar F4 GT (0 = setelan asli Sony)
#   AOD_FADE_MS=500    lama AOD memudar sebelum layar mati, ms (0 = tanpa, perilaku asli)
#   GBOARD_STOCK=1     Gboard GMS biasa (default: Gboard ingres = Gboard Patches + setelan bawaan)
#   GLIMPSE=0          tanpa galeri Glimpse di build GApps (default: Glimpse + Google Photos)
#   GAMESPACE=1        tetap pasang Game Space RROS (default: dibuang, mode game = Ingres Parts)
#   GAME_DASHBOARD=1   tetap pasang Game Dashboard Google (default: dibuang)
#   INSTALLER_BLUR=0   dialog pemasang aplikasi tanpa blur (default: blur)
#   GOOGLE_INSTALLER=1 pemasang aplikasi Google (default: PackageInstaller tampilan Lunaris)
#   SIGN=0             kunci bawaan ROM (default: tanda tangan kingD2N = kunci LineageOS, ~/.ingres-keys)
#   SIGN_NEW=1         sengaja kunci tanda tangan baru (penjaga kunci; pengguna wajib clean flash)
#   KERNEL66=1         kernel Linux 6.6 kingD2N (kernel, devicetree, modul vendor; kleaf) dibuild
#                      di dalam source ROM. Berlaku saat sync (perintah 1/4): device ingres branch
#                      rros-17.0-6.6 (stack sama dengan EvoX 6.6 yang sudah jalan), common
#                      lineage-24.0-6.6, kernel di kernel/platform/kernel-6.6 (+~15 GB). Zip diberi
#                      akhiran -Kernel66-test. Sync berikutnya tanpa KERNEL66=1 kembali ke 5.10.
#   GPU_DRIVER=1       kernel 6.6, PERCOBAAN: driver GPU Adreno V@0800.77 (bawaan V@0800.70)
#   GOFILE=0          jangan upload hasil ke GoFile (default: upload otomatis)
#   GOFILE_TOKEN=xxx   token akun GoFile (opsional)

set -uo pipefail

ROM=rros
ROM_NAME="ResurrectedRemix OS 17"
ROM_MANIFEST="https://github.com/ResurrectedRemixOS/manifest"; ROM_BRANCH="rr-17.0"
SRC="${SRC:-$HOME/rros}"
# launcher repo bawaan server (fork Shra1V32) memaksa cookiefile googlesource -> pakai launcher resmi Gerrit
REPO_ARGS=(--repo-url=https://github.com/GerritCodeReview/git-repo.git --repo-branch=main --no-repo-verify)
VARIANT="${VARIANT:-user}"
SESSION="rros"
LOG="$HOME/build.log"
MANIFEST_URL="https://raw.githubusercontent.com/kingD2N/android_device_xiaomi_ingres-old/rros-17.0/local_manifests/rros.xml"
HASIL_DIR="$HOME/hasil-rros"
# kernel 6.6 kingD2N (KERNEL66=1): local manifest dari branch rros-17.0-6.6
MANIFEST66_URL="https://raw.githubusercontent.com/kingD2N/android_device_xiaomi_ingres-old/rros-17.0-6.6/local_manifests/rros.xml"
KERNEL66_PATH="kernel/platform/kernel-6.6"
KERNEL66_DIR="$KERNEL66_PATH/vendor/xiaomi"
SCRIPT="$(readlink -f "$0")"
CMD="${1:-all}"

ok()   { echo -e "\033[1;32m[OK]\033[0m $*"; }
info() { echo -e "\033[1;34m[..]\033[0m $*"; }
err()  { echo -e "\033[1;31m[GAGAL]\033[0m $*" >&2; }

# repo: /usr/bin/repo di server versi lama dan tidak bisa diperbarui (bukan milik akun ini), jadi
# muncul "A new version of repo ... The launcher is not writable". Pakai launcher terbaru dari
# .repo/repo/repo (disalin ke ~/bin/repo); bila belum ada, repo bawaan server.
repo() {
    local l="$HOME/bin/repo" n="${SRC:-.}/.repo/repo/repo"
    if [ -f "$n" ] && ! cmp -s "$n" "$l" 2>/dev/null; then
        mkdir -p "$HOME/bin" && cp -f "$n" "$l" && chmod +x "$l"
    fi
    if [ -x "$l" ]; then "$l" "$@"; else command repo "$@"; fi
}
# Penjaga kunci tanda tangan (20/12/2026). Semua ROM ingres ditandatangani kunci yang sama
# (~/.ingres-keys) supaya setiap update bisa di-dirty flash. Dulu folder kunci yang kosong (server
# baru, backup belum dipulihkan) membuat skrip diam-diam membuat kunci BARU: ROM jadi bootloop kalau
# di-dirty flash di atas build lama. Kini build berhenti SEBELUM sync bila kunci inti tidak ada, atau
# kunci platform berbeda dari build sebelumnya di server ini (~/.ingres-sign-fp).
#   SIGN_NEW=1 = sengaja memakai/membuat kunci baru (pengguna wajib clean flash)
#   SIGN=0     = kunci bawaan ROM, penjaga tidak dipakai
SIGN_GUARD_CORE="releasekey platform shared media networkstack"
sign_fp() {   # sidik jari SHA-256 sertifikat
    local f
    f=$(openssl x509 -in "$1" -noout -fingerprint -sha256 2>/dev/null | sed 's/.*=//')
    [ -n "$f" ] || f=$(sha256sum "$1" 2>/dev/null | cut -d' ' -f1)
    echo "$f"
}
sign_guard() {
    [ "${SIGN:-1}" = 0 ] && return 0
    local dir="${KEYS_DIR:-$HOME/.ingres-keys}" rec="$HOME/.ingres-sign-fp" k miss="" fp old
    for k in $SIGN_GUARD_CORE; do
        { [ -s "$dir/$k.pk8" ] && [ -s "$dir/$k.x509.pem" ]; } || miss="$miss $k"
    done
    if [ "${SIGN_NEW:-0}" = 1 ]; then
        rm -f "$rec"
        info "Penjaga kunci: SIGN_NEW=1, kunci di $dir dipakai/dibuat sebagai kunci baru."
        info "  Build ini TIDAK bisa di-dirty flash di atas build lama: pengguna wajib clean flash."
        return 0
    fi
    if [ -n "$miss" ]; then
        err "Penjaga kunci: kunci tanda tangan tidak ada di $dir (hilang:$miss)."
        err "  Build dengan kunci baru TIDAK bisa di-dirty flash di atas build lama (bootloop)."
        err "  Pulihkan folder kunci dari backup (menu k), lalu ulangi."
        err "  Sengaja kunci baru (pengguna wajib clean flash): isi SIGN_NEW=1 di Pengaturan tambahan."
        exit 1
    fi
    fp=$(sign_fp "$dir/platform.x509.pem")
    old=$(cat "$rec" 2>/dev/null || true)
    if [ -n "$old" ] && [ -n "$fp" ] && [ "$old" != "$fp" ]; then
        err "Penjaga kunci: kunci platform di $dir BERBEDA dari build sebelumnya di server ini."
        err "  sebelumnya: $old"
        err "  sekarang  : $fp"
        err "  Build ini tidak bisa di-dirty flash di atas build sebelumnya. Pulihkan kunci yang benar (menu k),"
        err "  atau isi SIGN_NEW=1 di Pengaturan tambahan kalau memang sengaja ganti kunci."
        exit 1
    fi
    if [ -z "$old" ]; then
        [ -n "$fp" ] && echo "$fp" > "$rec"
        ok "Penjaga kunci: kunci tanda tangan ada, sidik jari platform dicatat (${fp:0:23}...)"
        return 0
    fi
    ok "Penjaga kunci: kunci tanda tangan sama dengan build sebelumnya (platform ${fp:0:23}...)"
}

# ---------------------------------------------------------------- status
if [ "$CMD" = "status" ]; then
    if [ -f "$LOG" ]; then
        grep -o '\[ *[0-9]*% [0-9]*/[0-9]*\]' "$LOG" | tail -n 1
        tail -n 3 "$LOG"
    else
        echo "Belum ada build.log"
    fi
    byobu ls 2>/dev/null | grep -q "^$SESSION" && echo "Sesi byobu '$SESSION' masih berjalan." \
        || echo "Tidak ada sesi byobu '$SESSION'."
    exit 0
fi

# ------------------------------------------------- bersihkan server
if [ "$CMD" = "bersih" ]; then
    shift
    echo "Ruang disk sekarang:"
    df -h "$HOME" | tail -n 1
    echo
    echo "Isi folder home (terbesar dulu):"
    du -sh "$HOME"/* "$HOME"/.ccache "$HOME"/.cache 2>/dev/null | sort -rh | head -n 15
    echo
    targets=""
    others=()
    for r in "$HOME"/*/.repo; do [ -d "$r" ] && others+=("$(dirname "$r")"); done
    for d in "${others[@]}" "$@"; do
        [ -e "$d" ] || continue
        case "$(readlink -f "$d")" in
            "$(readlink -f "$HOME")"|"$(readlink -f "$SRC")"|"$SCRIPT") echo "Lewati $d (tidak boleh dihapus)"; continue ;;
        esac
        targets="$targets $d"
    done
    if [ -z "$targets" ]; then
        ok "Tidak ada folder lama untuk dihapus."
        exit 0
    fi
    echo "Yang akan DIHAPUS PERMANEN:"
    for d in $targets; do echo "   $d"; done
    echo "Folder hasil-* (zip ROM) tidak ikut dihapus."
    read -r -p "Ketik YA lalu Enter untuk menghapus: " jawab
    [ "$jawab" = "YA" ] || { info "Batal, tidak ada yang dihapus."; exit 0; }
    for s in los24 aospa lunaris evox pixelos alpha axion ascp infinity uwu crdroid rros; do
        [ "$s" = "$SESSION" ] && [ -n "${TMUX:-}" ] && continue
        byobu kill-session -t "$s" >/dev/null 2>&1 && info "Sesi byobu '$s' dihentikan"
    done
    info "Menghapus... (bisa 5-20 menit, jangan tutup Termius)"
    # shellcheck disable=SC2086
    rm -rf $targets
    ok "Selesai. Ruang disk sekarang:"
    df -h "$HOME" | tail -n 1
    exit 0
fi

# ------------------------------------------- selalu jalan di dalam byobu
if [ -z "${TMUX:-}" ] && [ -z "${STY:-}" ] && [ "$CMD" != "clean" ] && [ "$CMD" != "reset-ingres" ] && [ "$CMD" != "cek66" ]; then
    command -v byobu >/dev/null || { err "byobu tidak ada di server"; exit 1; }
    if byobu ls 2>/dev/null | grep -q "^$SESSION"; then
        err "Sesi '$SESSION' sudah ada (satu build per akun). Masuk dengan: byobu attach -t $SESSION"
        exit 1
    fi
    envs="SRC='$SRC' VARIANT='$VARIANT' GOOGLE_INSTALLER='${GOOGLE_INSTALLER:-0}' INSTALLER_BLUR='${INSTALLER_BLUR:-1}' GBOARD_STOCK='${GBOARD_STOCK:-0}' GLIMPSE='${GLIMPSE:-1}' GAMESPACE='${GAMESPACE:-0}' GAME_DASHBOARD='${GAME_DASHBOARD:-0}' GAPPS='${GAPPS:-1}' DECRYPT='${DECRYPT:-1}' SIGN='${SIGN:-1}' SIGN_NEW='${SIGN_NEW:-0}' KEYS_DIR='${KEYS_DIR:-}' AOD_FADE_MS='${AOD_FADE_MS:-500}' DV_TMAX='${DV_TMAX:-800}' DAX_STOCK='${DAX_STOCK:-0}' GOFILE='${GOFILE:-1}' GOFILE_TOKEN='${GOFILE_TOKEN:-}' JOBS='${JOBS:-}' SPATIAL='${SPATIAL:-1}' KERNEL66='${KERNEL66:-0}' GPU_DRIVER='${GPU_DRIVER:-0}'"
    byobu new-session -d -s "$SESSION" "$envs bash '$SCRIPT' $CMD; echo; echo 'Selesai. Tekan Enter untuk menutup.'; read"
    ok "Build berjalan di sesi byobu '$SESSION' (aman kalau Termius ditutup)."
    echo "   Lihat layar build : byobu attach -t $SESSION   (keluar lagi: F6)"
    echo "   Cek progres saja  : bash $SCRIPT status"
    exit 0
fi

# ------------------------------------------------------------- persiapan
check_tools() {
    local miss=""
    for t in git git-lfs python3 curl zip; do command -v "$t" >/dev/null || miss="$miss $t"; done
    if ! command -v repo >/dev/null; then
        info "Memasang repo ke ~/bin"
        mkdir -p "$HOME/bin"
        curl -s https://storage.googleapis.com/git-repo-downloads/repo > "$HOME/bin/repo" && chmod a+x "$HOME/bin/repo"
        export PATH="$HOME/bin:$PATH"
    fi
    [ -z "$miss" ] || { err "Alat belum terpasang di server:$miss (minta pemilik server memasangnya)"; exit 1; }
    git config --global user.name >/dev/null || git config --global user.name "kingD2N"
    git config --global user.email >/dev/null || git config --global user.email "114895723+kingD2N@users.noreply.github.com"
    git lfs install >/dev/null 2>&1 || true
    # ccache hanya mempercepat build ulang. Tidak ada di server = tetap jalan tanpa ccache.
    CCACHE_EXEC="$(command -v ccache || true)"
    if [ -n "$CCACHE_EXEC" ]; then
        export USE_CCACHE=1 CCACHE_EXEC CCACHE_DIR="${CCACHE_DIR:-$HOME/.ccache}"
        ccache -M 50G >/dev/null 2>&1 || true
    else
        export USE_CCACHE=false CCACHE_EXEC
        info "ccache tidak ada di server: tetap jalan, hanya kompilasi C/C++ lebih lama"
    fi
}

check_disk() {
    local need_gb=$1 avail_gb
    [ "${SKIP_DISK_CHECK:-0}" = 1 ] && return 0
    avail_gb=$(df -BG --output=avail "$HOME" | tail -n 1 | tr -dc '0-9')
    info "Ruang disk kosong: ${avail_gb} GB"
    if [ "${avail_gb:-0}" -lt "$need_gb" ]; then
        err "Ruang disk kurang dari ${need_gb} GB. Hapus build lama: bash $SCRIPT clean"
        exit 1
    fi
}

# ------------------------------------------------- tambalan source
# folder device/vendor/kernel xiaomi sisa percobaan lama (tidak ada di manifest)
# tetap dibaca soong -> modul ganda ("multiple rules generate ..."). Pindahkan.
# path project dari manifest (repo list -p bisa tidak lengkap, jadi baca XML juga)
manifest_paths() {
    { repo list -p 2>/dev/null
      cat .repo/manifests/*.xml .repo/manifests/snippets/*.xml .repo/local_manifests/*.xml 2>/dev/null \
        | grep -o 'path="[^"]*"' | cut -d'"' -f2
    } | sort -u
}

# folder yang tercantum di manifest tapi sempat dipindah ke sisa-lama -> kembalikan
restore_leftovers() {
    local known d bak="$HOME/rros-sisa-lama"
    [ -d "$bak" ] || return 0
    known=$(manifest_paths)
    for d in $(cd "$bak" && find device vendor kernel hardware -mindepth 1 -maxdepth 2 -type d 2>/dev/null); do
        grep -qx "$d" <<<"$known" || continue
        [ -e "$d" ] && continue
        mkdir -p "$(dirname "$d")"
        info "Mengembalikan $d dari $bak"
        mv "$bak/$d" "$d"
    done
}

move_leftovers() {
    local known d bak="$HOME/rros-sisa-lama"
    known=$(manifest_paths)
    [ -n "$known" ] || return 0
    for d in device/xiaomi/* vendor/xiaomi/* kernel/xiaomi/* hardware/xiaomi*; do
        [ -d "$d" ] || continue
        grep -qx "$d" <<<"$known" && continue
        # folder induk dari repo lain (mis. vendor/xiaomi/camera/...) jangan disentuh
        grep -q "^$d/" <<<"$known" && continue
        mkdir -p "$bak/$(dirname "$d")"
        info "Memindahkan folder sisa lama: $d -> $bak/$d"
        rm -rf "${bak:?}/$d"
        mv "$d" "$bak/$d"
    done
}

# GameKeys: libevdev (C) ada di submodule third_party/cpp/evdev (diambil lewat
# local manifest). Crate rust-nya cuma dipakai gamekeyd (vendor), jadi dibuat
# vendor-only agar tidak butuh varian core dari libevdev.
fix_gamekey() {
    local g=vendor/xiaomi/gamekey
    [ -d "$g" ] || return 0
    if [ ! -f "$g/third_party/cpp/evdev/Android.bp" ]; then
        info "Mengambil libevdev untuk GameKeys"
        repo sync -c --force-sync "$g/third_party/cpp/evdev" || true
        # evdev juga submodul di repo GameKeys: isi foldernya bisa kosong walau git-nya ada,
        # dan repo sync tidak memulihkan berkas yang hilang. Pulihkan dari git, lalu ambil ulang.
        if [ ! -f "$g/third_party/cpp/evdev/Android.bp" ] && [ -e "$g/third_party/cpp/evdev/.git" ]; then
            git -C "$g/third_party/cpp/evdev" checkout -f -q HEAD -- . 2>/dev/null || true
        fi
        if [ ! -f "$g/third_party/cpp/evdev/Android.bp" ]; then
            info "libevdev masih kosong, diambil ulang"
            rm -rf "$g/third_party/cpp/evdev"
            repo sync -c --force-sync "$g/third_party/cpp/evdev" || true
        fi
    fi
    [ -f "$g/third_party/cpp/evdev/Android.bp" ] || { err "libevdev GameKeys tidak ada ($g/third_party/cpp/evdev)"; exit 1; }
    if grep -qs 'vendor_available *: *true' "$g"/third_party/rust/*/Android.bp; then
        sed -i 's/vendor_available *: *true/vendor: true/' "$g"/third_party/rust/*/Android.bp
        info "Tambalan: crate rust GameKeys -> vendor: true"
    fi
    # AIDL Rust baru tidak lagi membuat ISettingsServiceDefaultRef (import tak terpakai)
    if grep -qs 'ISettingsServiceDefaultRef' "$g/daemon/src/binder_service.rs"; then
        sed -i 's/, *ISettingsServiceDefaultRef//' "$g/daemon/src/binder_service.rs"
        info "Tambalan: GameKeys tanpa ISettingsServiceDefaultRef"
    fi
    # Android 17: rustutils::system_properties pindah ke rustutils::android::system_properties
    if [ -f system/librustutils/rustutils/src/android/system_properties.rs ] \
        && grep -qs 'rustutils::system_properties' "$g"/daemon/src/*.rs; then
        sed -i 's/rustutils::system_properties/rustutils::android::system_properties/g' "$g"/daemon/src/*.rs
        info "Tambalan: GameKeys -> rustutils::android::system_properties"
    fi
}
# Dolby Vision: composer Qualcomm sengaja tidak melaporkan Dolby Vision di kemampuan
# HDR layar. Tambahkan ke daftar (HDR10/HLG/HDR10+ tetap). SM8450 tidak punya decoder
# Dolby Vision, jadi ini hanya kemampuan layar yang dilaporkan.
fix_dolby_vision() {
    local f=hardware/qcom-caf/sm8450/display/composer/hwc_display.cpp
    [ -f "$f" ] || return 0
    grep -q 'Hdr::DOLBY_VISION) /\* Skip list \*/' "$f" || return 0
    sed -i \
        -e 's|num_types = UINT32(Hdr::HDR10_PLUS) - 1;|num_types = UINT32(Hdr::HDR10_PLUS);|' \
        -e 's|num_types = UINT32(Hdr::HLG) - 1;|num_types = UINT32(Hdr::HLG);|' \
        -e 's|while (type == static_cast<int32_t>(Hdr::DOLBY_VISION) /\* Skip list \*/) {|while (type == 0 /* ingres: Dolby Vision ikut dilaporkan */) {|' \
        -e 's|if (type > (num_types + 1)) {|if (type > static_cast<int32_t>(num_types)) {|' "$f"
    info "Tambalan: composer melaporkan Dolby Vision"
}

# Launcher3 RROS: gestur "geser ke atas dari aplikasi" bawaan (Setelan Launcher > Recents >
# Gestur) mendapat aksi ketiga "Gelembung aplikasi" selain Freeform dan Layar terpisah.
# Pilih aksinya di pengaturan itu, lalu geser ke atas melewati batas (ada getar) dan lepas
# -> aplikasi dibuka sebagai gelembung. Gaya Recents (iOS dll) tidak disentuh.
# Patch disimpan di device tree.
L3_DIR=packages/apps/Launcher3
L3_PATCH="$SRC/device/xiaomi/ingres/patches/launcher3/0001-overview-gesture-app-bubble.patch"
# Kembalikan berkas yang disentuh sebuah tambalan ke kondisi repo (dipakai kalau versi
# tambalan lama masih terpasang dan tidak cocok dengan tambalan baru).
reset_patch_files() {
    local dir="$1" patch="$2" f
    while IFS= read -r f; do
        if git -C "$dir" ls-files --error-unmatch -- "$f" >/dev/null 2>&1; then
            git -C "$dir" checkout -q -- "$f" 2>/dev/null || true
        else
            rm -f "$dir/$f"
        fi
    done < <(sed -n 's#^diff --git a/\(.*\) b/.*#\1#p' "$patch")
}
fix_launcher3_bubble() {
    [ -f "$L3_PATCH" ] && [ -f "$L3_DIR/quickstep/src/com/android/quickstep/AbsSwipeUpHandler.java" ] || return 0
    git -C "$L3_DIR" apply --check -R "$L3_PATCH" 2>/dev/null && return 0   # sudah terpasang
    if ! git -C "$L3_DIR" apply "$L3_PATCH" 2>/dev/null; then
        # mungkin tambalan versi lama masih terpasang: bersihkan lalu pasang ulang
        reset_patch_files "$L3_DIR" "$L3_PATCH"
        git -C "$L3_DIR" apply "$L3_PATCH" 2>/dev/null || {
            err "Tambalan Launcher3 gelembung tidak cocok lagi (Launcher3 RROS berubah), dilewati"
            return 0
        }
    fi
    info "Tambalan: Launcher3 gestur geser ke atas -> aksi gelembung aplikasi"
}

# Refresh rate per aplikasi (Setelan > Layar > Refresh rate per aplikasi), seperti Lunaris.
# Framework: WindowManager (RefreshRatePolicy) memakai pilihan pengguna untuk aplikasi yang
# sedang tampil. Settings: halaman pilihan Hz tiap aplikasi. Pilihan disimpan di
# Settings.System "per_app_refresh_rate". Rate di atas batas sistem butuh Smooth Display nyala.
FW_PERAPP_PATCH="$SRC/device/xiaomi/ingres/patches/frameworks_base/0002-per-app-refresh-rate.patch"
SET_PERAPP_PATCH="$SRC/device/xiaomi/ingres/patches/settings/0001-per-app-refresh-rate.patch"
# Settings > Aplikasi > Gaya pemasang paket (0 = AOSP, 1 = dialog, 2 = lembar bawah), dipakai
# bersama tambalan PackageInstaller Lunaris (fix_package_installer).
SET_PISTYLE_PATCH="$SRC/device/xiaomi/ingres/patches/settings/0002-package-installer-style.patch"
# Setelan > Suara & getaran > Audio > Multi audio: musik tetap berputar saat game/aplikasi lain
# memutar suara (multi audio focus AudioService, Settings.System multi_audio_focus_enabled).
SET_MULTIAUDIO_PATCH="$SRC/device/xiaomi/ingres/patches/settings/0003-multi-audio.patch"
# Pasang satu tambalan dengan aman: lewati kalau sudah terpasang, bersihkan versi lama kalau
# perlu. $1=folder repo, $2=berkas tambalan, $3=berkas penanda, $4=nama untuk pesan.
apply_tree_patch() {
    local dir="$1" patch="$2" marker="$3" name="$4"
    [ -f "$patch" ] && [ -f "$dir/$marker" ] || return 0
    git -C "$dir" apply --check -R "$patch" 2>/dev/null && return 0   # sudah terpasang
    if ! git -C "$dir" apply "$patch" 2>/dev/null; then
        reset_patch_files "$dir" "$patch"
        git -C "$dir" apply "$patch" 2>/dev/null || {
            err "Tambalan $name tidak cocok lagi (source RROS berubah), dilewati"
            return 0
        }
    fi
    info "Tambalan: $name"
}
# Getar ujung daftar (fitur RR "rr_scroll_haptics" di EdgeEffect): satu getar per kali menyentuh
# ujung. Tanpa ini, tarik-ulur di ujung atau tarik lalu fling ke ujung yang sama bisa getar 2-3x.
FW_SCROLLHAPTIC_PATCH="$SRC/device/xiaomi/ingres/patches/frameworks_base/0005-EdgeEffect-scroll-haptic-once.patch"
# Getar slider volume (panel volume SystemUI): jeda antar getar lebih panjang dan lebih
# lembut, supaya geser naik/turun tidak bergetar beruntun.
FW_VOLHAPTIC_PATCH="$SRC/device/xiaomi/ingres/patches/frameworks_base/0006-SystemUI-volume-slider-haptics-smoother.patch"
# Tombol volume: satu getar ringan tiap kali ditekan (PhoneWindowManager); getar slider
# volume dimatikan bawaan (rr_volume_tick = 0) di dialog dan panel volume SystemUI.
FW_VOLKEY_PATCH="$SRC/device/xiaomi/ingres/patches/frameworks_base/0007-volume-key-haptic-once.patch"
# Kunci layar: PIN 4-5 digit juga bisa "Konfirmasi buka kunci otomatis" (AOSP hanya PIN >= 6
# digit), jadi kunci langsung terbuka begitu PIN benar tanpa menekan OK. Aktifkan di Setelan >
# Keamanan > Kunci layar > ikon gerigi. Pilihan itu juga muncul (tercentang) saat membuat PIN baru.
FW_AUTOPIN_PATCH="$SRC/device/xiaomi/ingres/patches/frameworks_base/0008-lockscreen-auto-confirm-pin-4-digit.patch"
SET_AUTOPIN_PATCH="$SRC/device/xiaomi/ingres/patches/settings/0004-auto-confirm-pin-4-digit.patch"
# Sejak 13/12/2026 source RROS sendiri sudah memakai batas 4 digit (framework & Settings);
# tambalan hanya dipasang pada source lama yang masih 6.
FW_AUTOPIN_FILE=core/java/com/android/internal/widget/LockPatternUtils.java
SET_AUTOPIN_FILE=src/com/android/settings/password/ChooseLockPassword.java
autopin_builtin() {   # autopin_builtin <folder repo> <berkas>
    grep -q 'MIN_AUTO_PIN_REQUIREMENT_LENGTH = 4;' "$1/$2" 2>/dev/null \
        && ! git -C "$1" diff --quiet -- "$2" 2>/dev/null && return 1
    grep -q 'MIN_AUTO_PIN_REQUIREMENT_LENGTH = 4;' "$1/$2" 2>/dev/null
}
fix_auto_pin() {
    if autopin_builtin frameworks/base "$FW_AUTOPIN_FILE"; then
        info "Kunci layar: PIN 4 digit konfirmasi otomatis sudah bawaan source RROS (framework)"
    else
        apply_tree_patch frameworks/base "$FW_AUTOPIN_PATCH" "$FW_AUTOPIN_FILE" \
            "kunci layar: PIN 4 digit bisa konfirmasi otomatis (framework)"
    fi
    if autopin_builtin packages/apps/Settings "$SET_AUTOPIN_FILE"; then
        info "Kunci layar: PIN 4 digit konfirmasi otomatis sudah bawaan source RROS (Settings)"
    else
        apply_tree_patch packages/apps/Settings "$SET_AUTOPIN_PATCH" "$SET_AUTOPIN_FILE" \
            "kunci layar: PIN 4 digit bisa konfirmasi otomatis (Settings)"
    fi
}
# Kecerahan otomatis: penyesuaian sementara (slider kecerahan saat mode otomatis) yang nilainya
# sama dengan setelan dibersihkan. Kalau tertinggal, DisplayPowerController menganggap kecerahan
# "sementara" dan semua perubahan kecerahan otomatis langsung loncat tanpa animasi sampai reboot
# (terlihat di dumpsys display: mAppliedTemporaryAutoBrightnessAdjustment=true, rampSpeed=0.0).
FW_BRIGHTADJ_PATCH="$SRC/device/xiaomi/ingres/patches/frameworks_base/0009-auto-brightness-temporary-adjustment-not-stuck.patch"
fix_auto_brightness() {
    apply_tree_patch frameworks/base "$FW_BRIGHTADJ_PATCH" \
        services/core/java/com/android/server/display/brightness/strategy/AutomaticBrightnessStrategy.java \
        "kecerahan otomatis tidak loncat (penyesuaian sementara tidak tertinggal)"
}
fix_scroll_haptic() {
    apply_tree_patch frameworks/base "$FW_VOLKEY_PATCH" \
        services/core/java/com/android/server/policy/PhoneWindowManager.java \
        "getar sekali saat tombol volume ditekan, slider volume tanpa getar"
    apply_tree_patch frameworks/base "$FW_SCROLLHAPTIC_PATCH" \
        core/java/android/widget/EdgeEffect.java "getar ujung daftar cukup sekali (EdgeEffect)"
    apply_tree_patch frameworks/base "$FW_VOLHAPTIC_PATCH" \
        packages/SystemUI/src/com/android/systemui/volume/haptics/ui/VolumeHapticsConfigsProvider.kt \
        "getar slider volume lebih halus (SystemUI)"
}
fix_per_app_refresh_rate() {
    apply_tree_patch frameworks/base "$FW_PERAPP_PATCH" \
        services/core/java/com/android/server/wm/RefreshRatePolicy.java \
        "refresh rate per aplikasi (framework)"
    apply_tree_patch packages/apps/Settings "$SET_PERAPP_PATCH" \
        res/xml/display_settings.xml "refresh rate per aplikasi (Settings)"
    apply_tree_patch packages/apps/Settings "$SET_PISTYLE_PATCH" \
        res/xml/apps.xml "gaya pemasang paket (Settings)"
    apply_tree_patch packages/apps/Settings "$SET_MULTIAUDIO_PATCH" \
        res/xml/sound_settings.xml "multi audio: musik tetap jalan saat buka game (Settings)"
}

# ------------------------------------------------------------- GApps
# GApps: RROS membawa vendor/gms sendiri lewat manifest-nya (GitLab osm1019), jadi tidak
# ada local manifest GApps tambahan. GAPPS=0 = WITH_GMS=false (vanilla).
want_gms() { [ "${GAPPS:-1}" != 0 ] && [ "${GAPPS:-1}" != vanilla ]; }

# Pixel Launcher di vendor_gms butuh overlay Pixel (recents) yang tidak ada di LineageOS,
# jadi selalu dibuang: layar utama tetap Trebuchet dengan fitur geser-ke-gelembung.
fix_gms_launcher() {
    local f
    for f in vendor/gms/gms*.mk; do
        [ -f "$f" ] || continue
        grep -q '^[[:space:]]*NexusLauncherRelease[[:space:]]*\\$' "$f" || continue
        sed -i '/^[[:space:]]*NexusLauncherRelease[[:space:]]*\\$/d' "$f"
        info "Tambalan: Pixel Launcher dibuang dari GApps (tetap Trebuchet)"
    done
    return 0
}

# Pengaman launcher (belajar dari EvoX): Launcher3 crash terus kalau recents/home menunjuk ke
# Pixel Launcher padahal Pixel Launcher tidak ikut terpasang. Overlay dicari dari ISI-nya,
# bukan dari nama foldernya, supaya perubahan nama di vendor_gms tidak lolos diam-diam.
# Di RROS Pixel Launcher tidak dibuang (fix_gms_launcher tidak dipakai), jadi kombinasi itu
# hanya muncul kalau vendor_gms berubah; lebih baik berhenti di sini daripada build berjam-jam.
LAUNCHER_SCAN_DIRS="vendor/gms vendor/rr vendor/extras device/xiaomi"
PIXEL_RECENTS_RE='name="config_(recentsComponentName|secondaryHomePackage)">com\.google\.android\.apps\.nexuslauncher'
GMS_NEXUS_RE='^[[:space:]]*NexusLauncherRelease[[:space:]]*\\$'
pixel_launcher_refs() {
    local d dirs=""
    for d in $LAUNCHER_SCAN_DIRS; do [ -d "$d" ] && dirs="$dirs $d"; done
    [ -n "$dirs" ] || return 0
    grep -rlIE --include='*.xml' "$PIXEL_RECENTS_RE" $dirs 2>/dev/null || true
}
verify_launcher_overlay() {
    want_gms || return 0
    [ -d vendor/gms ] || return 0
    local refs f has_nexus=0
    refs=$(pixel_launcher_refs)
    for f in vendor/gms/gms*.mk; do
        [ -f "$f" ] || continue
        grep -q "$GMS_NEXUS_RE" "$f" && has_nexus=1
    done
    if [ -n "$refs" ] && [ "$has_nexus" = 0 ]; then
        err "Recents/home menunjuk ke Pixel Launcher, tapi Pixel Launcher tidak ikut terpasang:"
        echo "$refs" | sed 's/^/   /' >&2
        err "Launcher3 akan crash. Periksa vendor_gms (NexusLauncherRelease hilang dari gms*.mk)."
        return 1
    fi
    return 0
}

# APK yang tidak terdaftar di .gitattributes vendor_gms ter-checkout sebagai pointer LFS
# (mis. AmbientStreaming): unduh isinya, kalau gagal keluarkan dari daftar paket.
fix_gms_lfs() {
    [ -d vendor/gms ] || return 0
    local apk name rel
    while IFS= read -r apk; do
        head -c 40 "$apk" | grep -q '^version https://git-lfs' || continue
        rel="${apk#vendor/gms/}"
        if (cd vendor/gms && git lfs smudge "$rel" < "$rel" > "$rel.lfs") 2>/dev/null \
                && [ "$(head -c 2 "$apk.lfs")" = PK ]; then
            mv -f "$apk.lfs" "$apk"
            info "Tambalan: $(basename "$apk") diunduh dari LFS"
        else
            rm -f "$apk.lfs"
            name="$(basename "$(dirname "$apk")")"
            sed -i "/^[[:space:]]*${name}[[:space:]]*\\\\\$/d" vendor/gms/gms*.mk
            info "Tambalan: $name dilewati (APK dari LFS tidak bisa diunduh)"
        fi
        if [ -f "$(dirname "$apk")/Android.mk" ] && ! grep -q LOCAL_ENFORCE_USES_LIBRARIES "$(dirname "$apk")/Android.mk"; then
            sed -i 's|^include \$(BUILD_PREBUILT)|LOCAL_ENFORCE_USES_LIBRARIES := false\n&|' "$(dirname "$apk")/Android.mk"
        fi
    done < <(find vendor/gms -name '*.apk' -size -2k 2>/dev/null)
}

# PackageInstaller: tampilan pemasang aplikasi Lunaris (Compose Material 3 Expressive,
# port dari Lunaris-AOSP/frameworks_base 16.2). Gaya bisa diganti tanpa build ulang:
#   settings put secure package_installer_style 2   (0 = AOSP, 1 = dialog, 2 = bottom sheet)
# Build GApps memasang GooglePackageInstaller (APK prebuilt) yang menimpa PackageInstaller,
# jadi APK itu dibuang dari daftar paket GApps. GOOGLE_INSTALLER=1 = tetap pemasang Google.
PI_PATCH="$SRC/device/xiaomi/ingres/patches/frameworks_base/0001-PackageInstaller-Lunaris-expressive-UI.patch"
PI_GMS_DIR=vendor/gms
# Blur di belakang dialog pemasang (dialog Compose, bottom sheet, dan dialog AOSP), sama dengan
# EvoX. Butuh tampilan Lunaris di atas. Tanpa dukungan blur antar-jendela (mis. hemat baterai)
# dialog hanya meredup seperti biasa. INSTALLER_BLUR=0 = tanpa blur.
PI_BLUR_PATCH="$SRC/device/xiaomi/ingres/patches/frameworks_base/0003-PackageInstaller-blur-behind-dialogs.patch"
fix_package_installer() {
    [ -f "$PI_PATCH" ] && [ -d frameworks/base/packages/PackageInstaller ] || return 0
    if git -C frameworks/base apply --check -R "$PI_PATCH" 2>/dev/null; then   # sudah terpasang
        :
    elif [ -f "$PI_BLUR_PATCH" ] && git -C frameworks/base apply --check -R "$PI_BLUR_PATCH" 2>/dev/null; then
        :   # blur terpasang di atasnya: Lunaris pasti sudah ada
    elif git -C frameworks/base apply "$PI_PATCH"; then
        info "Tambalan: PackageInstaller tampilan Lunaris"
    else
        err "Tambalan PackageInstaller Lunaris tidak cocok lagi (frameworks/base berubah), dilewati"
        return 0
    fi
    fix_installer_blur
    drop_google_installer
}
fix_installer_blur() {
    [ -f "$PI_BLUR_PATCH" ] || return 0
    if [ "${INSTALLER_BLUR:-1}" = 0 ]; then
        unpatch_installer_blur
        return 0
    fi
    git -C frameworks/base apply --check -R "$PI_BLUR_PATCH" 2>/dev/null && return 0   # sudah terpasang
    if git -C frameworks/base apply "$PI_BLUR_PATCH"; then
        info "Tambalan: blur di belakang dialog pemasang aplikasi (INSTALLER_BLUR=0 = tanpa)"
    else
        err "Tambalan blur pemasang aplikasi tidak cocok lagi, dilewati"
    fi
}
unpatch_installer_blur() {
    [ -f "$PI_BLUR_PATCH" ] || return 0
    git -C frameworks/base apply --check -R "$PI_BLUR_PATCH" 2>/dev/null || return 0
    git -C frameworks/base apply -R "$PI_BLUR_PATCH" || true
}
drop_google_installer() {
    [ "${GOOGLE_INSTALLER:-0}" = 1 ] && return 0
    [ -d "$PI_GMS_DIR" ] || return 0
    local f changed=0
    while IFS= read -r f; do
        sed -i -E '/^[[:space:]]*GooglePackageInstaller[[:space:]]*(\\)?$/d' "$f"
        changed=1
    done < <(grep -rlE '^[[:space:]]*GooglePackageInstaller[[:space:]]*(\\)?$' "$PI_GMS_DIR" --include='*.mk' 2>/dev/null)
    [ $changed = 1 ] && info "Tambalan: GooglePackageInstaller dibuang, GApps pakai PackageInstaller Lunaris"
    return 0
}

# Gboard ingres (sama dengan EvoX): Gboard Patches (jasonwu1994/Gboard-patches) + "Ingres default
# settings" (setelan Gboard Patches bawaan dipulihkan sekali saat Gboard pertama dibuka; setelan
# pengguna tidak pernah ditimpa). Dibuat workflow gboard-ingres.yml di kingD2N/APK, rilis
# "gboard-ingres". APK-nya menggantikan Gboard GMS (modul LatinIMEGooglePrebuilt yang sama,
# PRESIGNED): tanda tangan Google tetap, dan sebagai aplikasi sistem tidak perlu CorePatch.
# Gagal unduh atau sha256 tidak cocok -> Gboard bawaan GMS tetap dipakai. GBOARD_STOCK=1 = bawaan.
GBOARD_URL="https://github.com/kingD2N/APK/releases/download/gboard-ingres/Gboard-ingres.apk"
GBOARD_CACHE="$HOME/.cache/ingres-gboard"
GBOARD_APK=product/packages/apps/LatinIMEGooglePrebuilt/LatinIMEGooglePrebuilt.apk
# Anti update otomatis Play Store: penanda ini membuat device.mk memasang sysconfig
# <update-ownership> (pemilik update Gboard = "android"), sehingga Play Store butuh
# konfirmasi pengguna untuk menimpa Gboard ingres. Tambalan 0004 frameworks/base membuat
# aturan itu juga berlaku setelah dirty flash dan "Copot update" (AOSP: hanya clean flash).
GBOARD_MARK=vendor/gms/.ingres-gboard-mod
GBOARD_OWNER_PATCH="$SRC/device/xiaomi/ingres/patches/frameworks_base/0004-pm-sysconfig-update-owner-existing-system-apps.patch"
unpatch_gboard() {
    git -C vendor/gms checkout -q -- "$GBOARD_APK" 2>/dev/null || true
    rm -f "$GBOARD_MARK"
    if [ -f "$GBOARD_OWNER_PATCH" ] \
            && git -C frameworks/base apply --check -R "$GBOARD_OWNER_PATCH" 2>/dev/null; then
        git -C frameworks/base apply -R "$GBOARD_OWNER_PATCH" || true
    fi
}
fix_gboard_owner() {
    touch "$GBOARD_MARK"
    [ -f "$GBOARD_OWNER_PATCH" ] && [ -d frameworks/base/services ] || return 0
    git -C frameworks/base apply --check -R "$GBOARD_OWNER_PATCH" 2>/dev/null && return 0   # sudah terpasang
    if git -C frameworks/base apply "$GBOARD_OWNER_PATCH"; then
        info "Tambalan: Play Store tidak bisa update Gboard ingres diam-diam"
    else
        err "Tambalan update owner Gboard tidak cocok lagi: perlindungan update hanya berlaku saat clean flash"
    fi
}
fix_gboard() {
    [ -f "vendor/gms/$GBOARD_APK" ] || return 0   # GMS belum di-sync / susunan GMS berubah
    if [ "${GBOARD_STOCK:-0}" = 1 ] || ! want_gms; then
        unpatch_gboard
        return 0
    fi
    mkdir -p "$GBOARD_CACHE"
    local sha got
    if ! sha=$(curl -fsSL --retry 2 "$GBOARD_URL.sha256" 2>/dev/null | awk '{print $1}') \
            || ! [[ "$sha" =~ ^[0-9a-f]{64}$ ]]; then
        err "Gboard ingres: rilis gboard-ingres tidak bisa dibaca, pakai Gboard bawaan GMS"
        unpatch_gboard
        return 0
    fi
    got=$(sha256sum "$GBOARD_CACHE/Gboard-ingres.apk" 2>/dev/null | awk '{print $1}')
    if [ "$got" != "$sha" ]; then
        info "Unduh Gboard ingres"
        if ! curl -fL --retry 3 -o "$GBOARD_CACHE/Gboard-ingres.apk.part" "$GBOARD_URL"; then
            err "Gboard ingres gagal diunduh, pakai Gboard bawaan GMS"
            rm -f "$GBOARD_CACHE/Gboard-ingres.apk.part"; unpatch_gboard; return 0
        fi
        got=$(sha256sum "$GBOARD_CACHE/Gboard-ingres.apk.part" | awk '{print $1}')
        if [ "$got" != "$sha" ]; then
            err "Gboard ingres: sha256 tidak cocok, pakai Gboard bawaan GMS"
            rm -f "$GBOARD_CACHE/Gboard-ingres.apk.part"; unpatch_gboard; return 0
        fi
        mv -f "$GBOARD_CACHE/Gboard-ingres.apk.part" "$GBOARD_CACHE/Gboard-ingres.apk"
    fi
    if ! cmp -s "$GBOARD_CACHE/Gboard-ingres.apk" "vendor/gms/$GBOARD_APK"; then
        cp -f "$GBOARD_CACHE/Gboard-ingres.apk" "vendor/gms/$GBOARD_APK"
        info "Tambalan: Gboard ingres (Gboard Patches + setelan bawaan) menggantikan Gboard GMS (GBOARD_STOCK=1 = bawaan)"
    fi
    fix_gboard_owner
}

# Glimpse (galeri LineageOS, dipasang vendor/rr common_mobile.mk) di samping Google Photos.
# Modul Photos di vendor/gms menimpanya (LOCAL_OVERRIDES_PACKAGES berisi Glimpse) sehingga
# Glimpse dibuang dari build GApps. Tambalan: Glimpse dicabut dari daftar override Photos.
# GLIMPSE=0 = tanpa Glimpse di build GApps (perilaku asli RROS).
unpatch_glimpse() {
    git -C vendor/gms checkout -q -- 'product/packages/apps/Photos*' 2>/dev/null || true
}
fix_glimpse() {
    if [ "${GLIMPSE:-1}" = 0 ]; then
        unpatch_glimpse
        return 0
    fi
    local f changed=0
    for f in vendor/gms/product/packages/apps/Photos*/Android.mk; do
        [ -f "$f" ] || continue
        if grep -Eq '^LOCAL_OVERRIDES_PACKAGES.*[[:space:]]Glimpse([[:space:]]|$)' "$f"; then
            sed -Ei '/^LOCAL_OVERRIDES_PACKAGES/s/[[:space:]]Glimpse([[:space:]]|$)/\1/' "$f"
            changed=1
        fi
    done
    for f in vendor/gms/product/packages/apps/Photos*/Android.bp; do
        [ -f "$f" ] || continue
        if grep -q '"Glimpse"' "$f"; then
            sed -i 's/"Glimpse",\?//' "$f"
            changed=1
        fi
    done
    [ $changed = 1 ] && info "Tambalan: Glimpse (galeri) dipasang di samping Google Photos (GLIMPSE=0 = tanpa)"
    return 0
}

# Game Space bawaan RROS (aplikasi GameSpace) dibuang supaya mode game hanya diurus Ingres Parts:
# keduanya mematikan notifikasi pop-up & kecerahan otomatis untuk game yang sama, dan urutan
# pengembaliannya bisa meninggalkan nilai 0. Aman tanpa aplikasinya: GameSpaceService di
# framework RROS hanya bekerja untuk game yang didaftarkan lewat aplikasi itu (daftarnya jadi
# kosong) dan memanggil layanannya dengan try/catch; menu Game Space di Setelan tersembunyi
# sendiri (GameSpaceController -> UNSUPPORTED_ON_DEVICE). GAMESPACE=1 = tetap dipasang.
RR_PKGS_MK=vendor/rr/config/common_mobile_full.mk
unpatch_gamespace() {
    git -C vendor/rr checkout -q -- config/common_mobile_full.mk 2>/dev/null || true
}
drop_gamespace() {
    if [ "${GAMESPACE:-0}" = 1 ]; then
        unpatch_gamespace
        return 0
    fi
    if ! [ -f "$RR_PKGS_MK" ]; then
        err "Game Space tidak dibuang: $RR_PKGS_MK tidak ada (susunan source RROS berubah)"
        return 0
    fi
    if grep -q '^[[:space:]]*GameSpace[[:space:]]*\\$' "$RR_PKGS_MK"; then
        sed -i '/^[[:space:]]*GameSpace[[:space:]]*\\$/d' "$RR_PKGS_MK"
        info "Tambalan: Game Space bawaan dibuang, mode game diurus Ingres Parts (GAMESPACE=1 = tetap)"
    elif grep -qw 'GameSpace' "$RR_PKGS_MK"; then
        err "Game Space tidak bisa dibuang otomatis (susunan $RR_PKGS_MK berubah), dilewati"
    fi
    return 0
}

# Game Dashboard Google (ikon stik di kanan atas saat main game, dari GMS). Pengaturnya
# (GameServiceController di GameManagerService) hanya dibuat bila ada fitur sistem
# android.software.game_service, yang dipasang modul game_service dari vendor/gms. Modul itu
# dibuang, mode game diurus Ingres Parts (Game Toolbox). GAME_DASHBOARD=1 = tetap dipasang.
GMS_PRODUCT_MK=vendor/gms/product/blobs/product_blobs.mk
drop_game_dashboard() {
    if [ "${GAME_DASHBOARD:-0}" = 1 ]; then
        git -C vendor/gms checkout -q -- product/blobs/product_blobs.mk 2>/dev/null || true
        return 0
    fi
    [ -f "$GMS_PRODUCT_MK" ] || return 0   # GMS belum di-sync
    if grep -q '^[[:space:]]*game_service[[:space:]]*\\$' "$GMS_PRODUCT_MK"; then
        sed -i '/^[[:space:]]*game_service[[:space:]]*\\$/d' "$GMS_PRODUCT_MK"
        info "Tambalan: Game Dashboard Google dibuang (ikon stik di game, GAME_DASHBOARD=1 = tetap)"
    elif grep -qw 'game_service' "$GMS_PRODUCT_MK"; then
        err "Game Dashboard tidak bisa dibuang otomatis (susunan $GMS_PRODUCT_MK berubah), dilewati"
    fi
    return 0
}

# ---------- Status bar 2 baris (Ingres Parts) ----------
# Tambalannya ada di repo Ingres Parts (statusbar/patch.py): hanya mengganti kelas tiga LinearLayout
# status bar, dan memeriksa dulu susunan ROM ini. Selama setelannya mati, status bar sama dengan
# bawaan ROM. SB_ROWS=0 = bangun tanpa tambalan ini.
SB_ROWS_PATCH="packages/apps/IngresParts/statusbar/patch.py"
SB_ROWS_UI="frameworks/base/packages/SystemUI"

unpatch_status_bar_rows() {
    [ -f "$SB_ROWS_PATCH" ] && [ -d "$SB_ROWS_UI" ] || return 0
    python3 "$SB_ROWS_PATCH" lepas "$SB_ROWS_UI" >/dev/null 2>&1 || true
}

fix_status_bar_rows() {
    [ -f "$SB_ROWS_PATCH" ] && [ -d "$SB_ROWS_UI" ] || return 0
    if [ "${SB_ROWS:-1}" = 0 ]; then
        unpatch_status_bar_rows
        return 0
    fi
    if python3 "$SB_ROWS_PATCH" pasang "$SB_ROWS_UI"; then
        info "Tambalan: status bar 2 baris (atur di Ingres Parts > Layar & sentuhan)"
    else
        err "Susunan status bar ROM ini berbeda, status bar 2 baris dilewati (ROM tetap bisa di-build)"
    fi
    return 0
}

# ---------- DPI per aplikasi (Ingres Parts) ----------
# Tambalannya ada di repo Ingres Parts (perappdpi/patch.py): density, lebar-dp minimal, dan skala
# font per aplikasi. Susunan frameworks/base diperiksa dulu; aplikasi yang tidak diatur sama dengan
# bawaan ROM. APP_DPI=0 = bangun tanpa tambalan ini.
DPI_PATCH="packages/apps/IngresParts/perappdpi/patch.py"
DPI_FW="frameworks/base"

unpatch_per_app_dpi() {
    [ -f "$DPI_PATCH" ] && [ -d "$DPI_FW" ] || return 0
    python3 "$DPI_PATCH" lepas "$DPI_FW" >/dev/null 2>&1 || true
}

fix_per_app_dpi() {
    [ -f "$DPI_PATCH" ] && [ -d "$DPI_FW" ] || return 0
    if [ "${APP_DPI:-1}" = 0 ]; then
        unpatch_per_app_dpi
        return 0
    fi
    if python3 "$DPI_PATCH" pasang "$DPI_FW"; then
        info "Tambalan: DPI per aplikasi (atur di Ingres Parts > Layar & sentuhan)"
    else
        err "frameworks/base ROM ini berbeda, DPI per aplikasi dilewati (ROM tetap bisa di-build)"
    fi
    return 0
}

# ---------- Gelembung (Ingres Parts) ----------
# Tambalannya ada di repo Ingres Parts (bubbles/patch.py): jumlah gelembung 5-50, baris gelembung yang
# bisa digeser, dan garis tepi. Susunan frameworks/base diperiksa dulu; tanpa setelan, gelembung sama
# dengan bawaan ROM. BUBBLES=0 = bangun tanpa tambalan ini.
BUBBLES_PATCH="packages/apps/IngresParts/bubbles/patch.py"
BUBBLES_FW="frameworks/base"

unpatch_bubbles() {
    [ -f "$BUBBLES_PATCH" ] && [ -d "$BUBBLES_FW" ] || return 0
    python3 "$BUBBLES_PATCH" lepas "$BUBBLES_FW" >/dev/null 2>&1 || true
}

fix_bubbles() {
    [ -f "$BUBBLES_PATCH" ] && [ -d "$BUBBLES_FW" ] || return 0
    if [ "${BUBBLES:-1}" = 0 ]; then
        unpatch_bubbles
        return 0
    fi
    if python3 "$BUBBLES_PATCH" pasang "$BUBBLES_FW"; then
        info "Tambalan: jumlah gelembung dan garis tepi (atur di Ingres Parts > Layar & sentuhan)"
    else
        err "frameworks/base ROM ini berbeda, tambalan gelembung dilewati (ROM tetap bisa di-build)"
    fi
    return 0
}

# ---------- Animasi cas bawaan ROM (Ingres Parts) ----------
# Tambalannya ada di repo Ingres Parts (chargeanim/patch.py): animasi cas SystemUI bisa dimatikan dari
# Ingres Parts > Baterai > Animasi charger (Bawaan ROM / Ingres Parts / Mati), jadi tidak bertumpuk.
# Tanpa setelan, animasi cas sama dengan bawaan ROM. CHARGE_ANIM=0 = bangun tanpa tambalan ini.
CHARGE_ANIM_PATCH="packages/apps/IngresParts/chargeanim/patch.py"
CHARGE_ANIM_FW="frameworks/base"

unpatch_charge_anim() {
    [ -f "$CHARGE_ANIM_PATCH" ] && [ -d "$CHARGE_ANIM_FW" ] || return 0
    python3 "$CHARGE_ANIM_PATCH" lepas "$CHARGE_ANIM_FW" >/dev/null 2>&1 || true
}

fix_charge_anim() {
    [ -f "$CHARGE_ANIM_PATCH" ] && [ -d "$CHARGE_ANIM_FW" ] || return 0
    if [ "${CHARGE_ANIM:-1}" = 0 ]; then
        unpatch_charge_anim
        return 0
    fi
    if python3 "$CHARGE_ANIM_PATCH" pasang "$CHARGE_ANIM_FW"; then
        info "Tambalan: animasi cas ROM bisa dimatikan (atur di Ingres Parts > Baterai > Animasi charger)"
    else
        err "SystemUI ROM ini berbeda, saklar animasi cas dilewati (ROM tetap bisa di-build)"
    fi
    return 0
}

unpatch_source() {
    unpatch_status_bar_rows
    unpatch_per_app_dpi
    unpatch_bubbles
    unpatch_charge_anim
    unpatch_dv_cfg
    unpatch_displayqos
    unpatch_gpu_driver
    unpatch_dax
    unpatch_remote_buttons
    unpatch_spatial_audio
    unpatch_aod_fade
    unpatch_slider_haptics
    unpatch_signing
    # frameworks/base: dibuka terbalik dari urutan pasang (0004, 0003, 0001, 0002)
    unpatch_gboard
    unpatch_installer_blur
    if [ -f "$PI_PATCH" ] && git -C frameworks/base apply --check -R "$PI_PATCH" 2>/dev/null; then
        git -C frameworks/base apply -R "$PI_PATCH" || true
    fi
    git -C "$PI_GMS_DIR" checkout -q -- . 2>/dev/null || true
    git -C vendor/gms checkout -q -- . 2>/dev/null || true
    rm -f "$GBOARD_MARK"
    unpatch_gamespace
    git -C hardware/qcom-caf/sm8450/display checkout -q -- composer/hwc_display.cpp 2>/dev/null || true
    git -C vendor/xiaomi/gamekey checkout -q -- third_party/rust daemon/src 2>/dev/null || true
    if [ -f "$L3_PATCH" ] && git -C "$L3_DIR" apply --check -R "$L3_PATCH" 2>/dev/null; then
        git -C "$L3_DIR" apply -R "$L3_PATCH" || true
    fi
    if [ -f "$FW_PERAPP_PATCH" ] && git -C frameworks/base apply --check -R "$FW_PERAPP_PATCH" 2>/dev/null; then
        git -C frameworks/base apply -R "$FW_PERAPP_PATCH" || true
    fi
    if [ -f "$SET_PERAPP_PATCH" ] && git -C packages/apps/Settings apply --check -R "$SET_PERAPP_PATCH" 2>/dev/null; then
        git -C packages/apps/Settings apply -R "$SET_PERAPP_PATCH" || true
    fi
    if [ -f "$SET_PISTYLE_PATCH" ] && git -C packages/apps/Settings apply --check -R "$SET_PISTYLE_PATCH" 2>/dev/null; then
        git -C packages/apps/Settings apply -R "$SET_PISTYLE_PATCH" || true
    fi
    # Tambalan getar, multi audio & PIN otomatis dibuka dulu supaya repo sync tidak bentrok dengan perubahan lokal
    local p
    for p in "$FW_BRIGHTADJ_PATCH:frameworks/base" \
             "$SET_AUTOPIN_PATCH:packages/apps/Settings" "$FW_AUTOPIN_PATCH:frameworks/base" \
             "$SET_MULTIAUDIO_PATCH:packages/apps/Settings" "$FW_VOLKEY_PATCH:frameworks/base" \
             "$FW_VOLHAPTIC_PATCH:frameworks/base" "$FW_SCROLLHAPTIC_PATCH:frameworks/base"; do
        if [ -f "${p%%:*}" ] && git -C "${p##*:}" apply --check -R "${p%%:*}" 2>/dev/null; then
            git -C "${p##*:}" apply -R "${p%%:*}" || true
        fi
    done
}
# AOD memudar halus sebelum layar mati (gaya HyperOS), mis. saat batas waktu/jadwal AOD habis.
# Sama dengan tambalan AxionOS yang sudah diuji; dilewati otomatis bila source ROM berbeda.
# AOSP: ScrimState.OFF tidak beranimasi bila asalnya AOD, dan AOD memakai DOZE_SUSPEND
# (layar membeku) sehingga animasi tidak tergambar. Tambalan: layar dipindah ke DOZE selama
# pemudaran (wakelock dipegang), scrim memudar AOD_FADE_MS, lalu layar OFF.
# AOD_FADE_MS=0 = tanpa tambalan (perilaku asli).
AOD_FADE_MS="${AOD_FADE_MS:-500}"
AOD_SCRIM=frameworks/base/packages/SystemUI/src/com/android/systemui/statusbar/phone/ScrimState.java
AOD_DSS=frameworks/base/packages/SystemUI/src/com/android/systemui/doze/DozeScreenState.java
unpatch_aod_fade() {
    git -C frameworks/base checkout -q -- "${AOD_SCRIM#frameworks/base/}" "${AOD_DSS#frameworks/base/}" 2>/dev/null || true
}
fix_aod_fade() {
    case "$AOD_FADE_MS" in ''|*[!0-9]*) err "AOD_FADE_MS harus angka (ms)"; return 0 ;; esac
    [ "$AOD_FADE_MS" -gt 0 ] || return 0
    [ -d frameworks/base/packages/SystemUI ] || return 0   # source belum disinkron
    [ -f "$AOD_SCRIM" ] && [ -f "$AOD_DSS" ] || { err "AOD halus: file SystemUI tidak ditemukan, dilewati"; return 0; }
    unpatch_aod_fade
    if python3 - "$AOD_SCRIM" "$AOD_DSS" "$AOD_FADE_MS" <<'PY'
import sys
scrim, dss, ms = sys.argv[1], sys.argv[2], sys.argv[3]
s = open(scrim).read()
old = """            if (previousState == AOD) {
                mAnimateChange = false;
            } else {
                mAnimationDuration = ScrimController.ANIMATION_DURATION_LONG;
            }"""
new = """            // ingres: AOD memudar halus sebelum layar mati
            mAnimateChange = true;
            if (previousState == AOD) {
                mAnimationDuration = %s;
            } else {
                mAnimationDuration = ScrimController.ANIMATION_DURATION_LONG;
            }""" % ms
if s.count(old) != 1: sys.exit("ScrimState.OFF tidak cocok")
open(scrim, "w").write(s.replace(old, new))
d = open(dss).read()
reps = [
 ("    private SettableWakeLock mWakeLock;\n",
  "    private SettableWakeLock mWakeLock;\n    private SettableWakeLock mFadeWakeLock;\n"),
 ("        mWakeLock = new SettableWakeLock(wakeLock, TAG);\n",
  "        mWakeLock = new SettableWakeLock(wakeLock, TAG);\n        mFadeWakeLock = new SettableWakeLock(wakeLock, TAG + \"Fade\");\n"),
 ("        mDozeHost.cancelGentleSleep();\n",
  "        mDozeHost.cancelGentleSleep();\n        mFadeWakeLock.setAcquired(false);\n"),
 ("""            } else {
                mDozeHost.prepareForGentleSleep(() -> applyScreenState(screenState));
            }""",
  """            } else if (oldState == DOZE_AOD && newState == DOZE) {
                // ingres: DOZE_SUSPEND membekukan layar; pindah ke DOZE agar pemudaran AOD
                // tergambar, lalu matikan layar setelah scrim selesai memudar.
                applyScreenState(Display.STATE_DOZE);
                mFadeWakeLock.setAcquired(true);
                mDozeHost.prepareForGentleSleep(() -> {
                    applyScreenState(screenState);
                    mFadeWakeLock.setAcquired(false);
                });
            } else {
                mDozeHost.prepareForGentleSleep(() -> applyScreenState(screenState));
            }"""),
]
for o, n in reps:
    if d.count(o) != 1: sys.exit("DozeScreenState tidak cocok: " + o.strip()[:50])
    d = d.replace(o, n)
open(dss, "w").write(d)
PY
    then
        info "Tambalan: AOD memudar halus ${AOD_FADE_MS} ms sebelum layar mati"
    else
        unpatch_aod_fade
        err "AOD halus: source SystemUI berubah, tambalan dilewati (ROM tetap bisa di-build)"
    fi
    return 0
}
# Getar slider (volume, panel volume, slider kecerahan View) dibuat lembut. HAL getar POCO F4 GT
# tidak punya primitive (durasi LOW_TICK 0 ms), sehingga SliderHapticFeedbackProvider memutar
# tekstur hampir tiap frame (terasa "brrr" cepat saat volume digeser, dan getar beruntun seperti
# itu bisa membuat driver getar macet). Di HAL tanpa primitive: satu getar tekstur halus tiap 10%
# gerakan, minimal 60 ms, sama dengan slider kecerahan QS. HP dengan primitive tidak berubah.
SLIDER_HAPTICS=frameworks/base/packages/SystemUI/src/com/android/systemui/haptics/slider/SliderHapticFeedbackProvider.kt
unpatch_slider_haptics() {
    git -C frameworks/base checkout -q -- "${SLIDER_HAPTICS#frameworks/base/}" 2>/dev/null || true
}
fix_slider_haptics() {
    [ -f "$SLIDER_HAPTICS" ] || return 0   # source belum disinkron
    unpatch_slider_haptics
    if python3 - "$SLIDER_HAPTICS" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
TICK = """        if (lowTickDurationMs <= 0) {
            // ingres: HAL tanpa primitive, satu getar tekstur halus (sama dengan slider kecerahan)
            vibratorHelper.vibrate(INGRES_TEXTURE_TICK, VIBRATION_ATTRIBUTES_PIPELINING)
            return
        }
"""
for fn in ("performContinuousSliderDragVibration", "performDiscreteSliderDragVibration"):
    head = "    private fun %s(scale: Float) {\n" % fn
    if s.count(head) != 1: sys.exit(fn + " tidak cocok")
    s = s.replace(head, head + TICK)
lun_old = "        if (deltaProgress < config.deltaProgressForDragThreshold) return\n"
rr_old = "        return if (isComingFromBookend) {\n"
if s.count(lun_old) == 1 and "val elapsedSinceLastDrag = currentTime - dragTextureLastTime\n" in s:
    s = s.replace(lun_old, lun_old + """        // ingres: HAL tanpa primitive (LOW_TICK 0 ms): tiap 10% gerakan, minimal 60 ms
        if (lowTickDurationMs <= 0 &&
            (elapsedSinceLastDrag < INGRES_FALLBACK_MIN_MS ||
                (config.sliderStepSize == 0f && deltaProgress < INGRES_FALLBACK_STEP))
        ) return
""")
elif s.count(rr_old) == 1 and "val isComingFromBookend =" in s:
    s = s.replace(rr_old, """        // ingres: HAL tanpa primitive (LOW_TICK 0 ms): tiap 10% gerakan, minimal 60 ms
        if (lowTickDurationMs <= 0 && !isComingFromBookend &&
            (currentTime - dragTextureLastTime < INGRES_FALLBACK_MIN_MS ||
                (config.sliderStepSize == 0f &&
                    abs(normalizedSliderProgress - dragTextureLastProgress) < INGRES_FALLBACK_STEP))
        ) return false
""" + rr_old)
else:
    sys.exit("pemeriksa tekstur slider tidak cocok")
if "private val lowTickDurationMs" not in s or "import android.os.VibrationEffect\n" not in s:
    sys.exit("lowTickDurationMs/VibrationEffect tidak ada")
s = s.rstrip("\n") + """

// ingres: HAL getar POCO F4 GT tidak punya primitive (durasi LOW_TICK 0 ms), jadi tanpa jeda waktu
// tekstur slider diputar hampir tiap frame. Di HAL seperti itu: satu getar tekstur halus tiap 10%
// gerakan dan minimal 60 ms, sama dengan slider kecerahan QS.
private const val INGRES_FALLBACK_STEP = 0.1f
private const val INGRES_FALLBACK_MIN_MS = 60L
private val INGRES_TEXTURE_TICK: VibrationEffect =
    VibrationEffect.createPredefined(VibrationEffect.EFFECT_TEXTURE_TICK)
"""
open(p, "w").write(s)
PY
    then
        info "Tambalan: getar slider volume lembut seperti slider kecerahan"
    else
        unpatch_slider_haptics
        err "Getar slider: source SystemUI berubah, tambalan dilewati (ROM tetap bisa di-build)"
    fi
    return 0
}
# Dolby Vision: setelan layar POCO F4 GT. dolby_vision.cfg bawaan hardware/dolby berasal dari panel
# Sony (Tmax 589.6 nit, warna panel Sony) sehingga konten HDR tinggi diredupkan berlebihan.
# Diganti batas layar F4 GT: AMOLED 800 nit (HBM), hitam ~0, gamut DCI-P3 (diuji di HP 25/11/2026).
DV_TMAX="${DV_TMAX:-800}"
DV_CFG=hardware/dolby/proprietary/vendor/etc/dolby_vision.cfg
unpatch_dv_cfg() {
    [ -d hardware/dolby/.git ] || [ -f hardware/dolby/.git ] || return 0
    git -C hardware/dolby checkout -q -- proprietary/vendor/etc/dolby_vision.cfg 2>/dev/null
    return 0
}
fix_dv_cfg() {
    [ -f "$DV_CFG" ] || return 0
    [ "$DV_TMAX" = 0 ] && return 0
    sed -i -e "s/^Tmax = .*/Tmax = $DV_TMAX/" \
        -e 's/^Tmin = .*/Tmin = 0.005/' \
        -e 's/^TPrimaries = .*/TPrimaries = 0.680 0.320 0.265 0.690 0.150 0.060 0.3127 0.3290/' "$DV_CFG"
    grep -q "^Tmax = $DV_TMAX\$" "$DV_CFG" && info "Tambalan: Dolby Vision memakai batas layar POCO F4 GT ($DV_TMAX nit, DCI-P3)"
    return 0
}
# Dolby Atmos: tuning speaker POCO F4 GT. dax-default.xml bawaan hardware/dolby adalah tuning
# speaker Sony. Diganti configs/dolby/dax-default.xml: tuning speaker Xiaomi yang disesuaikan untuk
# DAX3 hardware/dolby (virtual-bass-harmgains 4 nilai), profil Musik dan Dinamis dengan surround
# lebih lebar (virtualizer mulai 328 Hz, surround-boost 96) dan kompresi ringan (volmax 56).
# Diuji di HP 13/12/2026 tanpa error dms. DAX_STOCK=1 = tuning bawaan hardware/dolby.
# Kernel 6.6 (hardware/dolby cnb-aidl, DAX3 3.7.0.8 yang sama): file tuning ada di configs/
# (sama dengan EvoX 6.6, diuji di HP 13-14/12/2026 tanpa error dms).
DAX_FILES="hardware/dolby/proprietary/vendor/etc/dolby/dax-default.xml
hardware/dolby/configs/dax-default.xml"
DAX_INGRES="$SRC/device/xiaomi/ingres/configs/dolby/dax-default.xml"
unpatch_dax() {
    local f
    [ -d hardware/dolby/.git ] || [ -f hardware/dolby/.git ] || return 0
    while IFS= read -r f; do
        [ -f "$f" ] && git -C hardware/dolby checkout -q -- "${f#hardware/dolby/}" 2>/dev/null
    done <<<"$DAX_FILES"
    return 0
}
fix_dax() {
    local f n=0
    [ -f "$DAX_INGRES" ] || return 0
    if [ "${DAX_STOCK:-0}" = 1 ]; then
        unpatch_dax
        return 0
    fi
    while IFS= read -r f; do
        [ -f "$f" ] && cp -f "$DAX_INGRES" "$f" && n=$((n + 1))
    done <<<"$DAX_FILES"
    [ "$n" -gt 0 ] && info "Tambalan: Dolby Atmos memakai tuning speaker POCO F4 GT (surround lebar, DAX_STOCK=1 = bawaan)"
    return 0
}
# hardware/xiaomi LineageOS (16/12/2026): XiaomiRemoteButtons (tombol remote TV Xiaomi, tidak dipakai
# HP) kini butuh RemoteButtons-core dari device/lineage/atv versi baru. ROM yang tidak punya modul
# itu (atv dipin versi lama atau tidak ada) gagal di soong "depends on undefined module
# RemoteButtons-core": Android.bp paket itu disembunyikan selama build (dikembalikan saat unpatch).
REMOTE_BP="hardware/xiaomi/packages/RemoteButtons/Android.bp"
fix_remote_buttons() {
    [ -f "$REMOTE_BP" ] || return 0
    grep -q 'RemoteButtons-core' "$REMOTE_BP" || return 0
    grep -rqs --include=Android.bp 'name: "RemoteButtons-core"' device/lineage/atv && return 0
    mv -f "$REMOTE_BP" "$REMOTE_BP.ingres-off" \
        && info "Tambalan: XiaomiRemoteButtons (remote TV) dilewati, RemoteButtons-core tidak ada di ROM ini"
    return 0
}
unpatch_remote_buttons() {
    if [ -f "$REMOTE_BP.ingres-off" ]; then
        mv -f "$REMOTE_BP.ingres-off" "$REMOTE_BP"
    fi
    return 0
}
# Audio spasial Dolby (Spatializer libswspatializer) tanpa kresek.
# Penyebab kresek (diukur di HP 15/12/2026 dengan termius/spasial.sh): HAL audio sm8450 (HIDL
# 7.0) tidak mengenal flag SPATIALIZER; libaudiohal menggantinya dengan FAST|DEEP_BUFFER dan
# HAL memilih FAST = jalur low latency (4-5 ms x 2).
# Tiap kali aplikasi membuka/menutup suara (mis. pratinjau video Shopee saat scroll), Dolby
# membuat ulang Music Listener dan mengirim puluhan parameter ke DAP; pemrosesan DAP tersendat
# sampai 26 ms -> output 4-10 ms kekurangan data -> kresek (jumlah "disc" timestamp = jumlah
# buka/tutup suara). Perbaikan: HAL memakai jalur deep buffer (40 ms x 2) untuk output spasial,
# lalu "spatial output" (flag SPATIALIZER saja, syarat AudioPolicy) + efek libswspatializer
# dipasang di konfigurasi audio sm8450-common. Konfigurasi hanya dipasang bila tambalan HAL
# terpasang (tanpa tambalan HAL = kresek lagi).
AHAL_DIR=hardware/qcom-caf/sm8450/audio/primary-hal
AHAL_SPATIAL_PATCH="$SRC/device/xiaomi/ingres/patches/audio_primary_hal/0001-spatializer-deep-buffer.patch"
SPATIAL_AUDIO_DIR=device/xiaomi/sm8450-common/audio
SPATIAL_XMLS="audio_policy_configuration.xml audio_policy_configuration_a2dp_offload_disabled.xml audio_effects.xml"
# Tanda tambalan HAL audio spasial (versi sekarang dan versi pertama 15/12/2026).
AHAL_SPATIAL_MARK='IsSpatializerOutput\|SpatializerThread) memproses'
unpatch_spatial_audio() {
    local f
    if [ -f "$AHAL_SPATIAL_PATCH" ] && git -C "$AHAL_DIR" apply --check -R "$AHAL_SPATIAL_PATCH" 2>/dev/null; then
        git -C "$AHAL_DIR" apply -R "$AHAL_SPATIAL_PATCH" || true
    fi
    if grep -q "$AHAL_SPATIAL_MARK" "$AHAL_DIR/hal/AudioStream.cpp" 2>/dev/null; then
        git -C "$AHAL_DIR" checkout -q -- hal/AudioStream.cpp 2>/dev/null || true
    fi
    [ -d "$SPATIAL_AUDIO_DIR" ] || return 0
    for f in $SPATIAL_XMLS; do
        git -C "$SPATIAL_AUDIO_DIR" checkout -q -- "$f" 2>/dev/null || true
    done
    return 0
}
fix_spatial_audio() {
    if [ "${SPATIAL:-1}" = 0 ]; then
        unpatch_spatial_audio
        return 0
    fi
    # Kernel 6.6: HAL audio AIDL (sm8450-6.6, fork EvoX sudah membuka spatial output sebagai deep
    # buffer) + Dolby AIDL cnb-aidl (spasial mati bawaan, nyalakan di Setelan > Suara).
    # Tambalan HIDL 5.10 ini tidak dipakai.
    if kernel66_synced; then
        unpatch_spatial_audio
        return 0
    fi
    [ -f "$AHAL_DIR/hal/AudioStream.cpp" ] && [ -f "$SPATIAL_AUDIO_DIR/audio_effects.xml" ] || return 0
    # Tambalan versi pertama (hanya flag SPATIALIZER, tidak pernah sampai ke HAL HIDL 7.0)
    # dibuang dulu supaya tidak menumpuk dengan versi sekarang.
    if grep -q 'SpatializerThread) memproses' "$AHAL_DIR/hal/AudioStream.cpp"; then
        git -C "$AHAL_DIR" checkout -q -- hal/AudioStream.cpp 2>/dev/null || true
    fi
    apply_tree_patch "$AHAL_DIR" "$AHAL_SPATIAL_PATCH" hal/AudioStream.cpp \
        "HAL audio: output spasial (FAST|DEEP_BUFFER dari HIDL 7.0) memakai deep buffer 40 ms"
    if ! git -C "$AHAL_DIR" apply --check -R "$AHAL_SPATIAL_PATCH" 2>/dev/null; then
        err "Audio spasial tidak dipasang: tambalan HAL audio tidak terpasang (tanpa itu suara kresek)"
        unpatch_spatial_audio
        return 0
    fi
    local f files=()
    for f in $SPATIAL_XMLS; do
        [ -f "$SPATIAL_AUDIO_DIR/$f" ] && files+=("$SPATIAL_AUDIO_DIR/$f")
    done
    if python3 - "${files[@]}" <<'PY'
import re, sys

SINKS = {"Speaker", "Wired Headset", "Wired Headphones", "USB Device Out", "USB Headset Out",
         "BT A2DP Out", "BT A2DP Headphones", "BT A2DP Speaker"}
MIX = ('                <!-- Audio spasial Dolby (build-rros.sh): HAL memakai deep buffer -->\n'
       '                <mixPort name="spatial output" role="source" flags="AUDIO_OUTPUT_FLAG_SPATIALIZER">\n'
       '                    <profile name="" format="AUDIO_FORMAT_PCM_16_BIT"\n'
       '                             samplingRates="48000" channelMasks="AUDIO_CHANNEL_OUT_STEREO"/>\n'
       '                </mixPort>\n')


def policy(path):
    s = open(path).read()
    if 'name="spatial output"' in s:
        return
    m = re.search(r'<module[^>]*name="primary".*?</module>', s, re.S)
    if not m:
        sys.exit(f"{path}: modul primary tidak ditemukan")
    mod = m.group(0)
    i = mod.find('</mixPorts>')
    if i < 0:
        sys.exit(f"{path}: </mixPorts> tidak ditemukan")
    ls = mod.rfind('\n', 0, i) + 1
    mod = mod[:ls] + MIX + mod[ls:]
    n = 0

    def route(r):
        nonlocal n
        t = r.group(0)
        sink = re.search(r'sink="([^"]*)"', t)
        if not sink or sink.group(1) not in SINKS:
            return t
        n += 1
        return re.sub(r'sources="', 'sources="spatial output,', t, count=1)

    mod = re.sub(r'<route\s[^>]*?/>', route, mod, flags=re.S)
    if n == 0:
        sys.exit(f"{path}: rute speaker/headset tidak ditemukan")
    open(path, 'w').write(s[:m.start()] + mod + s[m.end():])


def effects(path):
    s = open(path).read()
    if 'libswspatializer' in s:
        return
    if '</libraries>' not in s or '</effects>' not in s:
        sys.exit(f"{path}: </libraries> atau </effects> tidak ditemukan")
    s = s.replace('    </libraries>',
                  '        <library name="spatializer" path="libswspatializer.so"/>\n    </libraries>', 1)
    s = s.replace('    </effects>',
                  '        <effect name="spatializer" library="spatializer" uuid="ccd4cf09-a79d-46c2-9aae-06a1698d6c8f"/>\n'
                  '    </effects>', 1)
    open(path, 'w').write(s)


for p in sys.argv[1:]:
    (effects if p.endswith('audio_effects.xml') else policy)(p)
PY
    then
        info "Tambalan: Audio spasial Dolby nyala (speaker, headset, USB, Bluetooth; SPATIAL=0 = tanpa)"
    else
        err "Audio spasial: konfigurasi audio sm8450-common tidak dikenali, dilewati"
        unpatch_spatial_audio
    fi
    return 0
}

# ------------------------------------------------------------- kernel 6.6
# Kernel Linux 6.6 kingD2N (KERNEL66=1): stack sama dengan EvoX 6.6 (sudah jalan normal di HP).
# Source RROS dipakai bersama: sync dengan KERNEL66=1 pindah ke 6.6, sync biasa kembali ke 5.10.
# source sekarang kernel 6.6 kingD2N? (dari local manifest sync terakhir)
kernel66_synced() {
    grep -q "path=\"$KERNEL66_DIR/sm8450-kernel\"" "$SRC/.repo/local_manifests/rros.xml" 2>/dev/null
}
# Nama proyek manifest khusus kernel 6.6 (snippets/kernel-6.6.xml + kernel vendor + vendor common
# cupid + fork HAL EvoX). Objek git-nya hanya dihapus saat kembali ke 5.10 dan kalau tidak dipakai
# manifest sekarang (beberapa nama, mis. prebuilts AOSP, juga dipakai ROM).
K66_NAMES="kernel/build platform/build/bazel_common_rules kernel/common kernel/tests kernel/configs
 kernel/common-modules/wonder kernel/common-modules/trusty platform/external/virtio-media
 kernel/common-modules/virtual-device platform/prebuilts/clang/host/linux-x86
 platform/prebuilts/gcc/linux-x86/host/x86_64-linux-glibc2.17-4.8 platform/prebuilts/build-tools
 platform/prebuilts/clang-tools kernel/prebuilts/build-tools platform/prebuilts/rust
 platform/system/tools/mkbootimg platform/prebuilts/jdk/jdk11 toolchain/prebuilts/ndk/r26
 platform/external/libcap-ng platform/external/libcap platform/external/bazel-skylib
 platform/external/bazelbuild-bazel-central-registry platform/external/bazelbuild-platforms
 platform/external/bazelbuild-apple_support platform/external/bazelbuild-rules_cc
 platform/external/bazelbuild-rules_java platform/external/bazelbuild-rules_license
 platform/external/bazelbuild-rules_pkg platform/external/bazelbuild-rules_python
 platform/external/python/absl-py platform/external/lz4 platform/external/pigz
 platform/external/toybox platform/external/zlib platform/external/zopfli
 android_kernel_xiaomi_sm8450-6.6 android_kernel_xiaomi_sm8450-modules-6.6
 cupid-development/android_kernel_xiaomi_sm8450-build-6.6 cupid-development/proprietary_vendor_xiaomi_sm8450-common
 Evolution-X/hardware_qcom_display Evolution-X/hardware_qcom_audio-ar Evolution-X/vendor_qcom_opensource_arpal-lx"
# dipanggil dari do_sync, setelah local manifest terpasang: kernel 6.6 (+~15 GB) dihapus kalau
# sync ini kembali ke 5.10
clean_kernel66() {
    local used name f gone=""
    [ -d "$SRC/.repo" ] || return 0
    [ "${KERNEL66:-0}" = 1 ] && return 0
    if [ -e "$SRC/$KERNEL66_PATH" ] || [ -e "$SRC/.repo/projects/$KERNEL66_PATH" ]; then
        info "Menghapus sisa kernel 6.6: $KERNEL66_PATH (berikut output bazel)"
        rm -rf "${SRC:?}/$KERNEL66_PATH" "${SRC:?}/.repo/projects/$KERNEL66_PATH"
        gone=1
    fi
    rmdir "$SRC/kernel/platform" "$SRC/.repo/projects/kernel/platform" 2>/dev/null
    # tanpa daftar proyek manifest sekarang, objek git dibiarkan (aman)
    used=$(cd "$SRC" && repo list -n -a -g all 2>/dev/null) || used=""
    if [ -n "$used" ]; then
        for name in $K66_NAMES; do
            [ -d "$SRC/.repo/project-objects/$name.git" ] || continue
            grep -qxF "$name" <<<"$used" && continue
            rm -rf "${SRC:?}/.repo/project-objects/$name.git"
            gone=1
        done
    fi
    for f in "$HASIL_DIR"/*Kernel66*; do
        [ -e "$f" ] || continue
        rm -f "$f"
        gone=1
    done
    [ -n "$gone" ] && ok "Sisa kernel 6.6 dibersihkan. Ruang disk kosong: $(df -h --output=avail "$HOME" | tail -n 1 | tr -d ' ')"
    return 0
}
# gitdir proyek yang objek git-nya sudah hilang (mis. vendor/xiaomi/sm8450-common: objek
# cupid-development dihapus clean_kernel66 saat kembali ke 5.10, tapi gitdir di path yang
# sama masih menunjuk ke sana). repo --force-sync melewatkan symlink putus, jadi sync gagal
# terus dengan "not a git repository". Hapus gitdir + checkout-nya, repo membuat ulang.
fix_broken_gitdirs() {
    local l g rel
    [ -d "$SRC/.repo/projects" ] || return 0
    while IFS= read -r l; do
        [ -e "$l" ] && continue
        g="${l%/objects}"
        rel="${g#"$SRC/.repo/projects/"}"; rel="${rel%.git}"
        case "$rel" in ""|/*|*..*) continue ;; esac
        info "Gitdir rusak (objek git hilang), dibuat ulang saat sync: $rel"
        rm -rf "${SRC:?}/$rel" "${SRC:?}/.repo/projects/$rel.git"
    done < <(find "$SRC/.repo/projects" -name objects -type l 2>/dev/null)
    return 0
}
# Proyek yang berganti repo asal antara 5.10 dan 6.6 harus ter-checkout tepat di revisi
# manifest. Kalau sync-nya gagal, isinya masih versi kernel lain: jangan build.
cek_checkout() {
    local p h m bad="" paths="vendor/xiaomi/sm8450-common hardware/dolby"
    # HAL sm8450-6.6 (LineageOS di 5.10 <-> fork EvoX di 6.6) hanya dibuild di kernel 6.6
    kernel66_synced && paths="$paths hardware/qcom-caf/sm8450-6.6/display/hal hardware/qcom-caf/sm8450-6.6/audio/primary-hal hardware/qcom-caf/sm8450-6.6/audio/pal"
    for p in $paths; do
        [ -e "$SRC/$p/.git" ] || continue
        h=$(git -C "$SRC/$p" rev-parse -q --verify HEAD 2>/dev/null) || h=""
        m=$(git -C "$SRC/$p" rev-parse -q --verify "refs/remotes/m/$ROM_BRANCH" 2>/dev/null) || m=""
        if [ -z "$h" ] || [ "$h" != "$m" ]; then bad="$bad $p"; fi
    done
    [ -z "$bad" ] && return 0
    err "Checkout belum sesuai manifest (sisa sync gagal):$bad"
    echo "   Sync ulang dulu: bash $SCRIPT sync" >&2
    return 1
}
# Daftar commit source kernel 6.6 + cek perbaikan penting (hanya membaca).
# Tiap baris: path di source ; repo GitHub ; branch ; label
SRC66_REPOS=(
    "$KERNEL66_DIR/sm8450-kernel;kingD2N/android_kernel_xiaomi_sm8450-6.6;lineage-24.0-6.6;kernel"
    "$KERNEL66_DIR/sm8450-devicetrees;kingD2N/android_kernel_xiaomi_sm8450-devicetrees;lineage-24.0-6.6;devicetree"
    "$KERNEL66_DIR/sm8450-modules;kingD2N/android_kernel_xiaomi_sm8450-modules-6.6;lineage-24.0-6.6;modul vendor"
    "device/xiaomi/sm8450-common;kingD2N/Ingres_device_xiaomi_sm8450-common;lineage-24.0-6.6;sm8450-common"
    "device/xiaomi/ingres;kingD2N/android_device_xiaomi_ingres-old;rros-17.0-6.6;device ingres"
    "vendor/xiaomi/ingres;kingD2N/proprietary_vendor_xiaomi_ingres;lineage-24.0-6.6;vendor ingres"
)
cek_source66() {
    kernel66_synced || return 0
    local e path repo br label loc rem subj lama=0 bad=0 snap
    echo
    info "Source kernel 6.6 (commit di server vs GitHub):"
    for e in "${SRC66_REPOS[@]}"; do
        IFS=';' read -r path repo br label <<<"$e"
        loc=$(git -C "$SRC/$path" rev-parse HEAD 2>/dev/null)
        subj=$(git -C "$SRC/$path" log -1 --format='%s' 2>/dev/null | cut -c1-48)
        rem=$(timeout 20 git ls-remote "https://github.com/$repo" "refs/heads/$br" 2>/dev/null | cut -c1-40)
        if [ -z "$loc" ]; then
            printf '  \033[1;31m%-14s belum ada\033[0m\n' "$label"; lama=1
        elif [ -z "$rem" ]; then
            printf '  %-14s %s  %s  [GitHub tidak terbaca]\n' "$label" "${loc:0:9}" "$subj"
        elif [ "$loc" = "$rem" ]; then
            printf '  %-14s %s  %s  \033[1;32m[terbaru]\033[0m\n' "$label" "${loc:0:9}" "$subj"
        else
            printf '  %-14s %s  %s  \033[1;33m[LAMA, GitHub: %s]\033[0m\n' "$label" "${loc:0:9}" "$subj" "${rem:0:9}"; lama=1
        fi
    done
    # perbaikan bootloop 6 Des 2026: fstab tanpa enkripsi harus sama dengan fstab 6.6
    local fs="$SRC/device/xiaomi/sm8450-common/rootdir/etc/fstab_decrypt.qcom"
    if [ "${DECRYPT:-1}" != 0 ] && [ -f "$fs" ]; then
        if grep -q '^system_dlkm' "$fs" && grep -q 'by-name/vbmeta ' "$fs"; then
            ok "fstab tanpa enkripsi sudah versi 6.6 (system_dlkm + vbmeta)"
        else
            err "fstab_decrypt.qcom masih versi lama -> ROM akan bootloop. Jalankan sync dulu"; lama=1; bad=1
        fi
    fi
    # anti bootloop: HAL display 6.6 harus fork EvoX yang menyalakan SnapAlloc untuk waipio
    # (tanpa itu SurfaceFlinger abort saat impor tekstur)
    snap="$SRC/hardware/qcom-caf/sm8450-6.6/display/hal/init/init.qti.display_boot.sh"
    if [ -f "$snap" ]; then
        if grep -q 'vendor.gralloc.enable_snapalloc 1' "$snap"; then
            ok "HAL display 6.6 menyalakan SnapAlloc (fork Evolution X)"
        else
            err "HAL display 6.6 belum menyalakan SnapAlloc -> ROM akan bootloop. Jalankan sync dulu"; lama=1; bad=1
        fi
    fi
    [ "$lama" = 0 ] || info "Ada source yang belum terbaru: pilih 1) sync + build atau 4) sync saja"
    echo
    return "$bad"
}

# Kernel 6.6: libdisplayqos.so (blob HAL parrot 6.6 dari vendor sm8450-common cupid-development)
# sudah ditambal pengelolanya supaya QOSParserImpl::DetermineXML hanya mengenal DPU 0x80050000
# (cape/SM8475) untuk DPU8__.xml. Ingres = waipio (SM8450) = DPU 0x80010000, jadi XML tidak
# dimuat: SDM menolak semua lapisan ("QoS validation failed", clock tak terhingga) dan seluruh
# komposisi jatuh ke GPU (patah-patah, blur berat). Ganti 1 instruksi di 0x14218:
# mov w8,#0x80050000 (a8 00 b0 52) -> mov w8,#0x80010000 (28 00 b0 52).
# Diuji di HP 10 Des 2026 (fps66n): semua lapisan DEVICE, "QoS validation failed" 0.
# Hanya untuk blob dengan sha1 yang cocok; blob lain (kernel 5.10 / versi baru) dilewati.
DQOS_LIB=vendor/xiaomi/sm8450-common/proprietary/vendor/lib64/libdisplayqos.so
unpatch_displayqos() {
    [ -f "$DQOS_LIB" ] || return 0
    git -C vendor/xiaomi/sm8450-common checkout -q -- proprietary/vendor/lib64/libdisplayqos.so 2>/dev/null
    return 0
}
fix_displayqos() {
    kernel66_synced || return 0
    [ -f "$DQOS_LIB" ] || return 0
    local r=0
    python3 - "$DQOS_LIB" <<'PY' || r=$?
import hashlib, sys
p = sys.argv[1]
d = bytearray(open(p, 'rb').read())
sha = hashlib.sha1(d).hexdigest()
OFF, ASLI, BARU = 0x14218, bytes.fromhex('a800b052'), bytes.fromhex('2800b052')
if sha == 'cc1ad235f3f900c4a07d51f8f1e360ad668cec5e':
    sys.exit(3)                          # sudah ditambal
if sha != 'f343cea67a30e7417e26d6e7048ca5bcf1c0e839' or d[OFF:OFF + 4] != ASLI:
    sys.exit(2)                          # blob lain, jangan disentuh
d[OFF:OFF + 4] = BARU
open(p, 'wb').write(d)
PY
    case $r in
        0|3) info "Tambalan: libdisplayqos mengenal DPU waipio 0x80010000 (komposisi hardware layar aktif)" ;;
        2) info "libdisplayqos bukan blob parrot 6.6 yang dikenal, tambalan DPU dilewati" ;;
        *) err "Tambalan libdisplayqos gagal (kode $r)" ;;
    esac
    return 0
}
# Kernel 6.6: driver GPU bawaan = V@0800.70 dari vendor common 6.6 (cupid-development).
# V@0800.77 (Qualcomm, 11-06-2026, dari OnePlus 13 SM8750 kernel 6.6) lolos modul uji 10/12/2026
# tetapi tidak stabil di ROM, jadi dicabut 11/12/2026 dan hanya dipasang dengan GPU_DRIVER=1
# (percobaan). Satu keluarga (LA.VENDOR.15.4): nama, soname dan NEEDED ke-17 library sama
# persis, firmware GPU (a730_sqe.fw, gmu) tidak diubah. Blob dari TheMuppets (commit dipatok),
# wajib cocok sha256, disimpan di cache. Tanpa GPU_DRIVER=1 blob vendor dikembalikan ke asli
# (git checkout), juga kalau source server masih berisi V@0800.77 dari build sebelumnya.
# Catatan: V@0842.53 (SM8850, LA.VENDOR.16.2 kernel 6.12) TIDAK cocok dengan KGSL 6.6:
# SurfaceFlinger abort "no suitable EGLConfig found" -> bootloop.
GPU_RAW="https://raw.githubusercontent.com/TheMuppets/proprietary_vendor_oneplus_sm8750-common/7f907ffcc2832d029e0b8430431b7c421732ddcc/proprietary/vendor/lib64"
GPU_CACHE="$HOME/.cache/ingres-gpu-0800.77"
GPU_DIR=vendor/xiaomi/sm8450-common/proprietary/vendor/lib64
GPU_ASLI=f328fce5461ab21d0007f0d6abfc27fa0380c8e654ca52cf856435afa9f6dc2e   # libGLESv2_adreno V@0800.70
GPU_LIBS="24f504f68f4a74e60d77e51fdb24871ccbd9bdc149c9660a60e121153c076974 egl/libEGL_adreno.so
281e53fda67dfb040dd346db369612ba90240096cc4a1dc09c7638dc07f8aeaa egl/libGLESv1_CM_adreno.so
42284e043ca788caa1e636db6b09e58cc30a1a34c64d0ae540b8a3b3fc5e19a6 egl/libGLESv2_adreno.so
f61f96435551277e59722a8c1d82f95a78417b80a6af6dfe5b695627d3073d08 egl/libVkLayer_ADRENO_qprofiler.so
2387f717bf65de8b54a676daf9ca1f191e81d89c051f4f38e8cf52c71af92af9 egl/libq3dtools_adreno.so
7e926b7fc5c872ddff9924181ca70b98ff65bdff6292bf03245f1fa911428d6d egl/libq3dtools_esx.so
6e05f86680f5b695e425d1b1c967e33c635f2866443f5d3b241c4303ae03ad32 hw/vulkan.adreno.so
ce625a275a8a5a0300401d69d8e406f626913ff9a10bb857fa1879f08bf77326 libCB.so
cd35cf1ecbfb2053e45566421aa605f819b69ceb5264706ed4feb15bed0942f9 libOpenCL.so
7571bd91b0bb8cad06ce50873865c4161778aa0bf3d2af159a9098a5aa7497ac libOpenCL_adreno.so
45a2a845b5d247ce412a2244b47fbc8106cde92ce5c4809a1821ad50a5e61abb libadreno_app_profiles.so
e891e974c218a73884298216be63c36a988f284356db62e0300554d954ee46c0 libadreno_compiler_cl.so
470d8eb583288c4e3d75e763f29e84666fc6962294ab76cf419ecaa216743121 libadreno_utils.so
8b3f67904a4ebe21aaa5a854cc675756fc54ebe32ec667ca08d711dafafdd4a0 libgpudataproducer.so
7333c3fb17f04130a18ca5991616cf525ac1c0934e8c5b9781a0500b012059c2 libgsl.so
2667ea06f9e73b07275ab8ccadefdbae5ef0314421d9fbd845f3fb2a4ca07656 libllvm-glnext.so
147fa90b370fdd12ab66ce8ca71442f63304253bc785d2037fbf3c58cbe57208 libllvm-qcom.so"
unpatch_gpu_driver() {
    [ -d "$GPU_DIR" ] || return 0
    local h p
    while read -r h p; do
        [ -n "$p" ] && git -C vendor/xiaomi/sm8450-common checkout -q -- "proprietary/vendor/lib64/$p" 2>/dev/null
    done <<<"$GPU_LIBS"
    return 0
}
fix_gpu_driver() {
    kernel66_synced || return 0
    [ -f "$GPU_DIR/egl/libGLESv2_adreno.so" ] || return 0
    if [ "${GPU_DRIVER:-0}" != 1 ]; then
        unpatch_gpu_driver
        if [ "$(sha256sum "$GPU_DIR/egl/libGLESv2_adreno.so" | awk '{print $1}')" = "$GPU_ASLI" ]; then
            info "Driver GPU: bawaan vendor V@0800.70 (V@0800.77 dicabut, uji lagi: GPU_DRIVER=1)"
        else
            err "Driver GPU vendor belum kembali ke V@0800.70 (sha256 beda): cek $GPU_DIR"
        fi
        return 0
    fi
    local h p f cur ok=1 baru
    baru=$(awk '$2 == "egl/libGLESv2_adreno.so" {print $1}' <<<"$GPU_LIBS")
    cur=$(sha256sum "$GPU_DIR/egl/libGLESv2_adreno.so" | awk '{print $1}')
    if [ "$cur" = "$baru" ]; then
        info "PERCOBAAN (GPU_DRIVER=1): driver GPU Adreno V@0800.77 menggantikan V@0800.70"
        return 0
    fi
    if [ "$cur" != "$GPU_ASLI" ]; then
        info "Driver GPU vendor bukan V@0800.70 yang dikenal, penggantian ke V@0800.77 dilewati"
        return 0
    fi
    # unduh + cek semua dulu; file vendor baru ditimpa kalau ke-17 library lengkap dan cocok
    while read -r h p; do
        [ -n "$p" ] || continue
        f="$GPU_CACHE/$p"
        mkdir -p "${f%/*}"
        [ "$(sha256sum "$f" 2>/dev/null | awk '{print $1}')" = "$h" ] && continue
        if ! curl -fsSL --retry 3 -o "$f.part" "$GPU_RAW/$p" \
            || [ "$(sha256sum "$f.part" | awk '{print $1}')" != "$h" ]; then
            rm -f "$f.part"; ok=0; break
        fi
        mv -f "$f.part" "$f"
    done <<<"$GPU_LIBS"
    if [ "$ok" != 1 ]; then
        err "Driver GPU V@0800.77 gagal diunduh atau sha256 tidak cocok: ROM memakai driver bawaan V@0800.70"
        return 0
    fi
    while read -r h p; do
        [ -n "$p" ] && cp -f "$GPU_CACHE/$p" "$GPU_DIR/$p"
    done <<<"$GPU_LIBS"
    if [ "$(sha256sum "$GPU_DIR/egl/libGLESv2_adreno.so" | awk '{print $1}')" != "$baru" ]; then
        unpatch_gpu_driver
        err "Pemasangan driver GPU V@0800.77 gagal: dikembalikan ke bawaan V@0800.70"
        return 0
    fi
    info "PERCOBAAN (GPU_DRIVER=1): driver GPU Adreno V@0800.77 menggantikan V@0800.70"
}

patch_source() {
    fix_dv_cfg
    fix_displayqos
    fix_gpu_driver
    fix_dax
    fix_remote_buttons
    fix_spatial_audio
    fix_aod_fade
    fix_slider_haptics
    fix_dolby_vision
    fix_gamekey
    fix_gms_lfs
    fix_launcher3_bubble
    fix_per_app_refresh_rate
    fix_scroll_haptic
    fix_auto_pin
    fix_auto_brightness
    fix_package_installer
    fix_gboard
    fix_glimpse
    drop_gamespace
    drop_game_dashboard
    # (fix_gms_launcher sengaja tidak dipanggil: Pixel Launcher dibiarkan; lihat verify_launcher_overlay)
    fix_status_bar_rows
    fix_per_app_dpi
    fix_bubbles
    fix_charge_anim
}

# ------------------------------------------------------------------ sync
do_sync() {
    # aturan server: maksimal 2 source ROM per akun (termasuk ROM ini)
    local other others="" n_other=0
    for other in "$HOME"/*/.repo; do
        [ -d "$other" ] || continue
        other="$(dirname "$other")"
        [ "$(readlink -f "$other")" = "$(readlink -f "$SRC")" ] && continue
        others="$others $other"
        n_other=$((n_other + 1))
    done
    if [ "$n_other" -ge 2 ]; then
        err "Sudah ada $n_other source ROM lain:$others (server maksimal 2 source ROM)."
        echo "   Simpan dulu zip-nya kalau perlu, lalu hapus salah satu: bash $SCRIPT bersih <folder>"
        exit 1
    fi
    mkdir -p "$SRC" && cd "$SRC" || exit 1
    local cur_url cur_branch relaunch=0
    # launcher lama (fork Shra1V32) tertinggal dari percobaan gagal -> hapus agar diganti launcher Gerrit
    if [ -d .repo/repo/.git ] && ! git -C .repo/repo config remote.origin.url 2>/dev/null | grep -q GerritCodeReview; then
        rm -rf .repo/repo; relaunch=1
    fi
    cur_url=$(git -C .repo/manifests config remote.origin.url 2>/dev/null || true)
    cur_branch=$(git -C .repo/manifests config branch.default.merge 2>/dev/null | sed 's#refs/heads/##' || true)
    if [ ! -d .repo ]; then
        check_disk 300
        info "repo init $ROM_NAME"
        repo init "${REPO_ARGS[@]}" -u "$ROM_MANIFEST" -b "$ROM_BRANCH" \
            --git-lfs --no-clone-bundle --depth=1 || { err "repo init gagal"; exit 1; }
    elif [ "$relaunch" = 1 ] || [ "${cur_url%.git}" != "$ROM_MANIFEST" ] || { [ -n "$cur_branch" ] && [ "$cur_branch" != "$ROM_BRANCH" ]; }; then
        info "repo init ulang dengan launcher resmi ($ROM_NAME, source yang sama dipakai ulang)"
        repo init "${REPO_ARGS[@]}" -u "$ROM_MANIFEST" -b "$ROM_BRANCH" \
            --git-lfs --no-clone-bundle --depth=1 || { err "repo init gagal"; exit 1; }
    fi
    mkdir -p .repo/local_manifests
    # local manifest lama (percobaan sebelumnya) bisa bentrok, singkirkan
    for f in .repo/local_manifests/*.xml; do
        case "$(basename "$f")" in rros.xml) continue ;; esac
        [ -e "$f" ] && mv -f "$f" "$f.bak" && info "Menyingkirkan $(basename "$f")"
    done
    if [ "${KERNEL66:-0}" = 1 ]; then
        check_disk 60
        curl -fsSL -o .repo/local_manifests/rros.xml "$MANIFEST66_URL?$(date +%s)" || { err "Gagal unduh local manifest kernel 6.6"; exit 1; }
        kernel66_synced || { err "Local manifest kernel 6.6 tidak valid"; exit 1; }
        info "Kernel Linux 6.6 kingD2N di $KERNEL66_PATH (stack sama dengan EvoX 6.6)"
    else
        curl -fsSL -o .repo/local_manifests/rros.xml "$MANIFEST_URL?$(date +%s)" || { err "Gagal unduh local manifest"; exit 1; }
    fi
    if want_gms; then
        info "GApps: vendor/gms bawaan manifest RROS ikut di-sync"
    fi

    # sisa percobaan lama: folder ingres/xiaomi yang bukan hasil repo ini bikin
    # "unsupported checkout state" dan Android.bp lama (vendor common salah versi)
    reset_project() {
        local rel="${1#"$SRC"/}"; rel="${rel%/.git}"; rel="${rel%/}"
        case "$rel" in ""|/*|*..*) return ;; esac
        info "Menghapus checkout lama: $rel"
        rm -rf "${SRC:?}/$rel" "${SRC:?}/.repo/projects/$rel.git"
    }

    unpatch_source
    clean_kernel66
    fix_broken_gitdirs
    local n rc synced=0 cfail d slog="$HOME/sync-rros.log"
    for n in 1 2 3; do
        info "repo sync (percobaan $n/3)"
        repo sync -c --force-sync --no-clone-bundle --no-tags --optimized-fetch --prune --force-remove-dirty 2>&1 | tee "$slog"
        rc=${PIPESTATUS[0]}
        if [ "$rc" -eq 0 ]; then synced=1; break; fi
        # Checkout gagal (mis. sync sebelumnya terputus: index.lock tertinggal / checkout
        # setengah jadi). Tampilkan pesan aslinya, lalu checkout + gitdir proyek itu dibuat
        # ulang di percobaan berikutnya (objek git tetap dipakai, tidak unduh ulang).
        cfail=$(awk '/^Failing repos \(checkout\):/ {f=1; next}
            f && (/^Try re-running/ || /^=+$/ || /^$/ || /^error:/ || /^Failing repos/) {f=0}
            f && NF {print $1}' "$slog" | sort -u)
        while read -r d; do
            [ -n "$d" ] || continue
            info "Checkout gagal: $d. Pesan aslinya:"
            grep -F -A3 -- "$d" "$slog" | grep -iE 'fatal|error|lock|unable|cannot|not a tree|no space|denied' \
                | grep -vE '^(error: Unable to fully sync|error: Checking out|Try re-running|Repo command failed|Failing repos)' \
                | awk '!s[$0]++' | head -n 6 | sed 's/^/      /'
            reset_project "$d"
        done <<<"$cfail"
        # checkout rusak / repo asal berganti di path yang sama / gitdir hilang -> buat ulang
        grep -o '/[^ :]*\.git: unsupported checkout state' "$slog" | sed 's/: unsupported checkout state//' \
            | sort -u | while read -r d; do reset_project "$d"; done
        sed -n 's#.* is different in .*/\.repo/projects/\(.*\)\.git vs .*#\1#p' "$slog" \
            | sort -u | while read -r d; do reset_project "$d"; done
        sed -n "s#.*not a git repository: '[^']*/\.repo/projects/\(.*\)\.git'.*#\1#p" "$slog" \
            | sort -u | while read -r d; do reset_project "$d"; done
        [ "$n" -lt 3 ] && sleep 30
    done
    if [ "$synced" != 1 ]; then
        err "repo sync gagal 3 kali (log: $slog). Source belum siap, jangan build dulu. Ulangi: bash $SCRIPT sync"
        exit 1
    fi
    if grep -q 'unsupported checkout state' "$slog" 2>/dev/null; then
        err "Masih ada checkout rusak. Jalankan: bash $SCRIPT reset-ingres  lalu  bash $SCRIPT"
        exit 1
    fi

    cek_checkout || exit 1

    # pastikan bagian penting ingres benar-benar lengkap
    local kcheck="kernel/xiaomi/sm8450/arch/arm64/configs/vendor/ingres_GKI.config" kproj="kernel/xiaomi/sm8450"
    if [ "${KERNEL66:-0}" = 1 ]; then
        kcheck="$KERNEL66_DIR/sm8450-kernel/waipio.bzl"
        kproj="$KERNEL66_DIR/sm8450-kernel $KERNEL66_DIR/sm8450-devicetrees $KERNEL66_DIR/sm8450-modules $KERNEL66_DIR/sm8450-build"
    fi
    if ! [ -f vendor/xiaomi/ingres/ingres-vendor.mk ] \
        || ! [ -f device/xiaomi/sm8450-common/common.mk ] \
        || ! [ -f "$kcheck" ]; then
        restore_leftovers
        info "Mengulang sync repo ingres yang belum lengkap"
        # shellcheck disable=SC2086
        repo sync -c --force-sync device/xiaomi/ingres device/xiaomi/sm8450-common vendor/xiaomi/ingres $kproj || true
    fi
    if [ "${KERNEL66:-0}" = 1 ] && ! [ -x "$KERNEL66_PATH/tools/bazel" ]; then
        err "Kernel 6.6 belum lengkap ($KERNEL66_PATH/tools/bazel tidak ada). Ulangi: KERNEL66=1 bash $SCRIPT sync"
        exit 1
    fi
    restore_leftovers
    move_leftovers
    patch_source
    verify_launcher_overlay || err "Periksa launcher/vendor_gms sebelum build"
    cek_source66 || { err "Sync selesai tapi source kernel 6.6 belum aman (lihat di atas), build dihentikan. Ulangi sync"; exit 1; }
    ok "Source siap di $SRC"
}

# Header kernel hasil generate (generated_kernel_includes) hanya dibuat ulang kalau
# Makefile/include kernel berubah. Kalau header UAPI vendor (audio/display) tidak
# lengkap, hapus supaya dibuat ulang dari kernel yang sekarang.
fix_kernel_headers() {
    local g=out/soong/.intermediates/vendor/rr/build/soong/generated_kernel_includes
    local stamp=out/.ingres-kernel-headers want
    # Header kernel dibuat soong sekali dan tidak ikut berubah kalau source kernel berubah
    # (juga saat pindah 5.10 <-> 6.6): buat ulang kalau versi source beda.
    if kernel66_synced; then
        want="6.6 $(git -C "$KERNEL66_DIR/sm8450-kernel" rev-parse HEAD 2>/dev/null) $(git -C "$KERNEL66_DIR/sm8450-modules" rev-parse HEAD 2>/dev/null)"
    else
        want="5.10 $(git -C kernel/xiaomi/sm8450 rev-parse HEAD 2>/dev/null)"
    fi
    if [ "$(cat "$stamp" 2>/dev/null)" != "$want" ]; then
        [ -d "$g" ] && info "Header kernel dibuat ulang (source kernel berubah)"
        rm -rf "$g"
        mkdir -p out && echo "$want" > "$stamp"
        return 0
    fi
    [ -d "$g" ] || return 0
    if [ -z "$(find "$g" -path '*usr/include/display/drm/sde_drm.h' -print -quit 2>/dev/null)" ] \
        || [ -z "$(find "$g" -path '*usr/include/audio/linux/msm_audio.h' -print -quit 2>/dev/null)" ]; then
        info "Header kernel tidak lengkap, dibuat ulang"
        rm -rf "$g"
    fi
}

# ---------------------------------------------- tanda tangan kingD2N
# Semua ROM ingres ditandatangani kunci pribadi yang sama dengan LineageOS 24 (~/.ingres-keys).
# Kunci dibuat sekali (oleh ROM mana pun yang dibuild pertama) lalu dipakai ulang semua ROM.
# Kunci dipasang ke folder kunci yang dibaca ROM itu (vendor/<rom>-priv/keys); ROM tanpa
# folder seperti itu mendapat -include di device.mk. SIGN=0 = pakai kunci bawaan ROM.
SIGN_KEYS_DIR="${KEYS_DIR:-$HOME/.ingres-keys}"
SIGN_KEY_NAMES="releasekey platform shared media networkstack sdk_sandbox bluetooth nfc verity testkey cyngn-app testcert"
SIGN_SUBJECT="/C=ID/ST=Indonesia/L=Indonesia/O=kingD2N/OU=kingD2N/CN=kingD2N"
SIGN_MARK="# ingres-sign"
SIGN_DEVMK=device/xiaomi/ingres/device.mk
sign_make_key() {   # $1 = nama kunci (dibuat di $SIGN_KEYS_DIR, tanpa password)
    local k="$1" t top="$PWD"
    if [ -x "$top/development/tools/make_key" ]; then
        # make_key menolak path bertitik (".ingres-keys"): jalankan dari dalam folder kunci
        (cd "$SIGN_KEYS_DIR" && echo | "$top/development/tools/make_key" "$k" "$SIGN_SUBJECT") >/dev/null 2>&1
    fi
    if ! [ -s "$SIGN_KEYS_DIR/$k.pk8" ] && command -v openssl >/dev/null 2>&1; then
        rm -f "$SIGN_KEYS_DIR/$k.pk8" "$SIGN_KEYS_DIR/$k.x509.pem"
        t=$(mktemp "$SIGN_KEYS_DIR/tmp.XXXXXX") || return 1
        openssl genrsa -f4 2048 2>/dev/null > "$t" \
            && openssl req -new -x509 -sha256 -key "$t" -out "$SIGN_KEYS_DIR/$k.x509.pem" \
                   -days 10000 -subj "$SIGN_SUBJECT" 2>/dev/null \
            && openssl pkcs8 -in "$t" -topk8 -outform DER -out "$SIGN_KEYS_DIR/$k.pk8" -nocrypt 2>/dev/null
        rm -f "$t"
    fi
    [ -s "$SIGN_KEYS_DIR/$k.pk8" ] && [ -s "$SIGN_KEYS_DIR/$k.x509.pem" ]
}
sign_priv_dir() {   # folder kunci yang dibaca konfigurasi ROM, mis. vendor/lineage-priv/keys
    grep -rhoE 'vendor/[A-Za-z0-9_.-]+-priv/keys' vendor/*/config vendor/*/*.mk 2>/dev/null \
        | sort | uniq -c | sort -rn | awk 'NR==1 {print $2}' || true
}
unpatch_signing() {
    [ -f "$SIGN_DEVMK" ] && sed -i "/$SIGN_MARK\$/d" "$SIGN_DEVMK"
    return 0
}
setup_signing() {
    local priv k made=0 viadev=""
    unpatch_signing
    if [ "${SIGN:-1}" = 0 ]; then
        for priv in vendor/*-priv/keys; do
            [ -f "$priv/.ingres-sign" ] && rm -rf "$priv"
        done
        info "Tanda tangan: kunci bawaan ROM (SIGN=0)"
        return 0
    fi
    mkdir -p "$SIGN_KEYS_DIR" && chmod 700 "$SIGN_KEYS_DIR"
    for k in $SIGN_KEY_NAMES; do
        [ -s "$SIGN_KEYS_DIR/$k.pk8" ] && [ -s "$SIGN_KEYS_DIR/$k.x509.pem" ] && continue
        sign_make_key "$k" || { err "Gagal membuat kunci $k: build dihentikan supaya ROM tidak memakai kunci bawaan (tidak bisa dirty flash)"; exit 1; }
        made=$((made + 1))
    done
    chmod 600 "$SIGN_KEYS_DIR"/* 2>/dev/null || true
    priv=$(sign_priv_dir)
    if [ -z "$priv" ]; then
        [ -f "$SIGN_DEVMK" ] || { err "Tanda tangan: $SIGN_DEVMK tidak ada, build dihentikan (kunci bawaan tidak bisa dirty flash)"; exit 1; }
        priv=vendor/ingres-priv/keys; viadev=1
    fi
    rm -rf "$priv" && mkdir -p "$priv"
    for k in $SIGN_KEY_NAMES; do
        cp -f "$SIGN_KEYS_DIR/$k.pk8" "$SIGN_KEYS_DIR/$k.x509.pem" "$priv/"
    done
    echo "PRODUCT_DEFAULT_DEV_CERTIFICATE := $priv/releasekey" > "$priv/keys.mk"
    cat > "$priv/BUILD.bazel" <<'BZL'
filegroup(
    name = "android_certificate_directory",
    srcs = glob([
        "*.pk8",
        "*.pem",
    ]),
    visibility = ["//visibility:public"],
)
BZL
    : > "$priv/.ingres-sign"
    if [ -n "$viadev" ]; then
        sed -i -e '$a\' "$SIGN_DEVMK"
        echo "-include $priv/keys.mk $SIGN_MARK" >> "$SIGN_DEVMK"
    fi
    [ "$made" -gt 0 ] && info "Tanda tangan: $made kunci baru dibuat di $SIGN_KEYS_DIR (backup folder ini!)"
    info "Tanda tangan kingD2N: kunci $SIGN_KEYS_DIR -> $priv${viadev:+ (lewat device.mk)}"
    return 0
}

# ----------------------------------------------------------------- build
do_build() {
    cd "$SRC" 2>/dev/null && [ -f build/envsetup.sh ] || { err "Source belum ada. Jalankan: bash $SCRIPT sync"; exit 1; }
    if [ -d out/target/product/ingres ]; then check_disk 20; else check_disk 160; fi

    local jobs ram_gb
    ram_gb=$(free -g | awk '/^Mem:/{print $2}')
    # Jumlah job tidak dibatasi (permintaan pemilik server): sistem build memakai semua core.
    # JOBS=<angka> hanya dipakai bila diisi sendiri di depan perintah.
    jobs=${JOBS:-}
    if [ -n "$jobs" ]; then info "Build dengan $jobs job (diisi JOBS; RAM ${ram_gb} GB, CPU $(nproc) core)"; else info "Build dengan job otomatis tanpa batas (RAM ${ram_gb} GB, CPU $(nproc) core)"; fi

    restore_leftovers
    move_leftovers
    patch_source
    verify_launcher_overlay || exit 1
    fix_kernel_headers
    info "Varian build: $VARIANT"
    if [ "${DECRYPT:-1}" = 0 ]; then export TARGET_DECRYPTED_DATA=false; info "/data terenkripsi"; else export TARGET_DECRYPTED_DATA=true; info "/data tanpa enkripsi (decrypt)"; fi
    setup_signing
    set +u   # envsetup.sh / breakfast memakai variabel yang belum diisi
    local start rc
    start=$(date +%s)
    info "ROM: $ROM_NAME"
    local ksub
    if [ "${KERNEL66:-0}" = 1 ] && ! kernel66_synced; then
        err "KERNEL66=1 tapi source belum kernel 6.6. Sync dulu (perintah 1 atau 4) dengan KERNEL66=1"
        exit 1
    fi
    if kernel66_synced; then
        K66_TAG="-Kernel66-test"
        ksub=$(sed -n 's/^SUBLEVEL = //p' "$KERNEL66_DIR/sm8450-kernel/Makefile" 2>/dev/null)
        info "Kernel: Linux 6.6.$ksub kingD2N ($(git -C "$KERNEL66_DIR/sm8450-kernel" log -1 --format='%h' 2>/dev/null)), hasil diberi akhiran $K66_TAG"
        # "build saja": source tidak baru di-sync, jadi dicek di sini (sync + build sudah dicek do_sync)
        if [ "$CMD" = build ]; then
            cek_checkout || exit 1
            if ! cek_source66; then err "Build dihentikan supaya tidak membuang waktu (ulangi sync dengan KERNEL66=1)"; exit 1; fi
        fi
        [ "${KERNEL66:-0}" = 1 ] || info "Source masih kernel 6.6 dari sync sebelumnya; kembali ke 5.10: sync (perintah 4) tanpa KERNEL66=1"
    else
        K66_TAG=""
        ksub=$(sed -n 's/^SUBLEVEL = //p' kernel/xiaomi/sm8450/Makefile 2>/dev/null)
        info "Kernel: Linux 5.10.$ksub ($(git -C kernel/xiaomi/sm8450 log -1 --format='%h' 2>/dev/null))"
    fi
    # shellcheck disable=SC1091
    source build/envsetup.sh >/dev/null
    local gms_list g
    case "${GAPPS:-1}" in
        both|2|semua) gms_list="true false" ;;
        0|vanilla)    gms_list="false" ;;
        *)            gms_list="true" ;;
    esac
    if [[ "$gms_list" == *true* ]] && ! [ -f vendor/gms/gms_full.mk ]; then
        err "GApps belum di-sync (vendor/gms tidak ada). Jalankan: bash $SCRIPT   (sync + build)"
        echo "   atau build vanilla: GAPPS=0 bash $SCRIPT build"
        exit 1
    fi
    mkdir -p "$HASIL_DIR"
    # zip ROM hasil build sebelumnya (tanggal lain) tidak ikut diupload lagi
    rm -f "$HASIL_DIR"/ResurrectedRemix-*.zip "$HASIL_DIR"/ResurrectedRemix-*.zip.sha256
    for g in $gms_list; do
        build_variant "$g" "$jobs"
    done
    echo "Durasi total: $(( ($(date +%s) - start) / 60 )) menit"
    ok "BUILD BERHASIL"
    ls -lh "$HASIL_DIR"
    if [ "${GOFILE:-1}" != 0 ]; then
        do_upload || echo "Upload GoFile gagal. Ulangi dengan: bash $SCRIPT upload"
    else
        echo "Ambil file di folder $HASIL_DIR lewat SFTP Termius."
    fi
}

# Build satu varian: $1 = true (GApps) / false (vanilla), $2 = jumlah job
build_variant() {
    local gms="$1" jobs="$2" rc vstart name
    vstart=$(date +%s)
    export WITH_GMS="$gms"
    if [ "$gms" = true ]; then
        name="GApps"
        export RELAX_USES_LIBRARY_CHECK=true   # APK Google punya uses-library opsional
    else
        name="vanilla (tanpa GApps)"
        unset RELAX_USES_LIBRARY_CHECK
    fi
    info "Build $name"
    breakfast ingres "$VARIANT" || { err "breakfast ingres $VARIANT gagal (cek local manifest / sync)"; exit 1; }
    # GApps <-> vanilla: file GApps lama masih tertinggal di out/ -> installclean
    if [ -f .gms-ingres ] && [ "$(cat .gms-ingres)" != "$gms" ]; then
        info "Varian GApps berganti: installclean dulu"
        m installclean >/dev/null 2>&1 || true
    fi
    echo "$gms" > .gms-ingres
    # Zip RR build sebelumnya dibuang dulu. Zip itu hard link ke OTA yang sama, jadi ikut
    # tertimpa dan jam filenya sama dengan zip baru -> "ls -t" bisa memilih nama tanggal lama.
    rm -f out/target/product/ingres/ResurrectedRemix-*-ingres.zip \
          out/target/product/ingres/ResurrectedRemix-*-ingres.zip.sha256sum
    m bacon ${jobs:+-j"$jobs"} 2>&1 | tee "$LOG"
    rc=${PIPESTATUS[0]}
    echo "Durasi $name: $(( ($(date +%s) - vstart) / 60 )) menit"

    if [ "$rc" -ne 0 ]; then
        err "Build gagal. Ini penyebabnya (kirim screenshot bagian ini):"
        echo "------------------------------------------------------------"
        # baris progres "[ 23% ...]" berisi nama modul (mis. libthiserror) -> buang
        { grep -n -A12 '^FAILED: ' "$LOG" | grep -v -E '^[0-9]+[-:]\[ *[0-9]+% ' | head -n 40
          grep -n -E '(^|[^a-z_])(error|e): |ninja: build stopped' "$LOG" | grep -v -E 'warning:|^[0-9]+:\[ *[0-9]+% ' | tail -n 15
        } | grep . || tail -n 60 "$LOG"
        # error Python (mis. saat membuat zip OTA) ada di Traceback-nya
        if grep -q 'Traceback (most recent call last)' "$LOG"; then
            echo "------------------------------------------------------------"
            grep -n -A30 'Traceback (most recent call last)' "$LOG" | tail -n 40
        fi
        echo "------------------------------------------------------------"
        echo "Setelah source ditambal, lanjutkan dengan: bash $SCRIPT build"
        exit 1
    fi

    local p="out/target/product/ingres" zip out
    # nama berisi tanggal YYYYMMDD -> urut nama, ambil yang terakhir (tanggal build ini)
    zip=$(ls "$p"/ResurrectedRemix-*-ingres.zip 2>/dev/null | sort | tail -n 1)
    [ -n "$zip" ] || { err "Build selesai tapi zip tidak ditemukan"; exit 1; }
    out="$(basename "${zip%.zip}")${K66_TAG:-}.zip"
    [ "$gms" = true ] && out="${out%.zip}-GApps.zip"
    cp "$zip" "$HASIL_DIR/$out"
    cp $p/boot.img $p/dtbo.img $p/vendor_boot.img $p/recovery.img "$HASIL_DIR"/ 2>/dev/null
    (cd "$HASIL_DIR" && sha256sum "$out" > "$out.sha256")
    ok "Selesai: $out"
}

# ------------------------------------------------------------- GoFile
gofile_put() {   # $1=file $2=folderId(opsional) $3=token(opsional) -> JSON
    # upload.gofile.io sering menjawab "Error selecting upload server"; kalau begitu
    # langsung ke server regional GoFile (Singapura, Hong Kong, Paris, Phoenix).
    local args=(-sS --retry 3 --retry-delay 10 --connect-timeout 30 -F "file=@$1") h resp=""
    [ -n "$2" ] && args+=(-F "folderId=$2")
    [ -n "$3" ] && args+=(-H "Authorization: Bearer $3")
    for h in upload upload-ap-sgp upload-ap-hkg upload-eu-par upload-na-phx; do
        resp=$(curl "${args[@]}" "https://$h.gofile.io/uploadfile" 2>&1)
        case "$resp" in *'"status":"ok"'*) break ;; esac
        echo "   GoFile $h gagal: $(printf '%s' "$resp" | tr '\n' ' ' | head -c 160) - coba server lain" >&2
        sleep 5
    done
    printf '%s\n' "$resp"
}

is_ok() {         # JSON di stdin berstatus ok?
    python3 -c "import json,sys
try: sys.exit(0 if json.load(sys.stdin).get('status')=='ok' else 1)
except Exception: sys.exit(1)"
}

json_get() {     # $1=key -> nilai dari JSON di stdin (data.<key>)
    python3 -c "import json,sys
try: print(json.load(sys.stdin).get('data',{}).get('$1',''))
except Exception: pass"
}

do_upload() {
    local files=() f resp link folder token="${GOFILE_TOKEN:-}" linkfile="$HASIL_DIR/link-gofile.txt"
    for f in "$HASIL_DIR"/*.zip "$HASIL_DIR"/*.sha256 "$HASIL_DIR"/*.img; do
        [ -f "$f" ] && files+=("$f")
    done
    [ ${#files[@]} -gt 0 ] || { err "Tidak ada file di $HASIL_DIR untuk diupload"; return 1; }
    info "Upload ${#files[@]} file ke GoFile (zip ROM paling lama, sabar)"
    folder=""; link=""
    : > "$linkfile"
    for f in "${files[@]}"; do
        info "Upload $(basename "$f") ($(du -h "$f" | cut -f1))"
        resp=$(gofile_put "$f" "$folder" "$token")
        if ! echo "$resp" | is_ok; then
            # coba sekali lagi sebagai file terpisah
            resp=$(gofile_put "$f" "" "${GOFILE_TOKEN:-}")
        fi
        if echo "$resp" | is_ok; then
            [ -n "$folder" ] || folder=$(echo "$resp" | json_get parentFolder)
            [ -n "$token" ] || token=$(echo "$resp" | json_get guestToken)
            local page; page=$(echo "$resp" | json_get downloadPage)
            [ -n "$link" ] || link="$page"
            echo "$(basename "$f")  $page" >> "$linkfile"
        else
            err "Gagal upload $(basename "$f"): $(echo "$resp" | head -c 200)"
            echo "$(basename "$f")  GAGAL" >> "$linkfile"
        fi
    done
    echo
    ok "Link GoFile (buka di browser HP untuk download):"
    cat "$linkfile"
    echo "Link juga tersimpan di $linkfile"
}

# ------------------------------------------------------------------ main
case "$CMD" in
    all)   check_tools; sign_guard; do_sync; do_build ;;
    sync)  check_tools; do_sync ;;
    build) check_tools; sign_guard; do_build ;;
    upload) do_upload ;;
    cek66)
        kernel66_synced || { info "Source RROS di $SRC belum kernel 6.6 (pilih RROS + kernel 6.6 -> sync)"; exit 0; }
        cek_source66 ;;
    reset-ingres)
        cd "$SRC" 2>/dev/null || { err "Folder $SRC tidak ada"; exit 1; }
        for d in device/xiaomi/ingres device/xiaomi/sm8450-common hardware/xiaomi \
                 vendor/xiaomi/ingres vendor/xiaomi/sm8450-common \
                 kernel/xiaomi/sm8450 kernel/xiaomi/sm8450-modules kernel/xiaomi/sm8450-devicetrees \
                 "$KERNEL66_DIR/sm8450-kernel" "$KERNEL66_DIR/sm8450-devicetrees" "$KERNEL66_DIR/sm8450-modules"; do
            [ -e "$SRC/$d" ] || [ -e "$SRC/.repo/projects/$d.git" ] || continue
            info "Menghapus $d"
            rm -rf "${SRC:?}/$d" "${SRC:?}/.repo/projects/$d.git"
        done
        ok "Selesai. Lanjutkan dengan: bash $SCRIPT"
        ;;
    clean)
        info "Menghapus $SRC/out dan $HASIL_DIR"
        rm -rf "${SRC:?}/out" "$HASIL_DIR"
        ok "Bersih. Ruang disk kosong: $(df -h --output=avail "$HOME" | tail -n 1)"
        ;;
    *) err "Perintah tidak dikenal: $CMD (pakai: all | sync | build | upload | clean | status | bersih | reset-ingres | cek66)"; exit 1 ;;
esac
