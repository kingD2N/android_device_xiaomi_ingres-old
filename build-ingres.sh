#!/usr/bin/env bash
#
# Build LineageOS 24 (Android 17) untuk POCO F4 GT (ingres) - satu perintah.
#
#   bash build-ingres.sh            # sync + build (otomatis jalan di byobu)
#   bash build-ingres.sh sync       # hanya sync source
#   bash build-ingres.sh build      # hanya build (lanjut dari build sebelumnya)
#   bash build-ingres.sh status     # lihat progres build yang sedang jalan
#   bash build-ingres.sh upload     # upload ulang isi ~/hasil-los24 ke GoFile
#   bash build-ingres.sh clean      # hapus hasil build lama (out/) lalu berhenti
#   bash build-ingres.sh bersih ~/aospa   # hapus source ROM lain / folder lama
#   bash build-ingres.sh reset-ingres     # hapus repo ingres/xiaomi lama lalu sync ulang
#
# Pengaturan (opsional, isi sebelum perintah, contoh: VARIANT=userdebug bash build-ingres.sh):
#   SRC=~/los24        folder source
#   JOBS=<angka>       jumlah job build (default: tanpa batas, semua core)
#   VARIANT=user       user (rilis, default) / userdebug / eng
#   GAPPS=1            build dengan GApps (default, dari Evolution-X vendor_gms)
#   GAPPS=0            build vanilla tanpa GApps
#   GAPPS=both         build dua-duanya berurutan (GApps lalu vanilla)
#   GOOGLE_SETUP=1     setup awal Google (akun Google saat boot pertama; bawaan MIX OS). Pixel Setup
#                      selalu dibuang karena crash. Default LineageOS 24: tanpa setup Google
#   MAINTAINER=nama    nama maintainer di versi ROM & nama zip (default: kingD2N)
#   SIGN=0             build test-keys (default: ditandatangani kunci pribadi di ~/.ingres-keys)
#   SIGN_NEW=1         sengaja kunci tanda tangan baru (penjaga kunci; pengguna wajib clean flash)
#   KEYS_DIR=folder    lokasi kunci pribadi (default: ~/.ingres-keys, BACKUP folder ini!)
#   DECRYPT=0          /data terenkripsi seperti biasa (default: decrypt)
#   DV_TMAX=800        batas terang Dolby Vision (nit) layar F4 GT (0 = setelan asli Sony)
#   AOD_FADE_MS=500    lama AOD memudar sebelum layar mati, ms (0 = tanpa, perilaku asli)
#   GBOARD_STOCK=1    Gboard bawaan GApps (default: Gboard ingres = Gboard Patches + setelan bawaan)
#   GLASS_FX=0         MIX OS: tanpa kaca, blur, aplikasi transparan, dan animasi layar mati/hidup
#   CERAH_LONCAT=1     tanpa tambalan kecerahan otomatis yang loncat
#   CERAH_GOOGLE=1     Google boleh mengganti kurva kecerahan otomatis
#   GETAR_ASLI=1       getar slider volume bawaan LineageOS
#   MIXOS_SETELAN=0    MIX OS: halaman utama Setelan bawaan LineageOS
#   MIXOS_LAUNCHER=0   MIX OS: launcher bawaan LineageOS
#   MIXOS_SYSTEMUI=0   MIX OS: SystemUI bawaan LineageOS (tanpa panel terpisah dan pulau dinamis)
#   MIXOS_TWRP=0       MIX OS: recovery LineageOS, bukan TWRP
#   MIXOS_KERNEL=0     MIX OS: kernel LineageOS, bukan kernel MIX OS
#   TELEGRAM=0         MIX OS: jangan kirim hasil build ke Telegram
#   DAX_STOCK=1       tuning Dolby Atmos bawaan (default: tuning speaker POCO F4 GT)
#   CEK_BLOB=0         tanpa cek keutuhan berkas vendor (kamera, sensor, audio) dan aplikasi hasil build
#   GOFILE=0           jangan upload hasil ke GoFile (default: upload otomatis)
#   GOFILE_TOKEN=xxx   token akun GoFile (opsional)

set -uo pipefail

# ~/build-mixos.sh (disimpan oleh termius/mixos.sh) selalu berarti MIX OS, juga bila dijalankan langsung.
if [ "$(basename "$0")" = build-mixos.sh ] && [ -z "${MIXOS_DIR:-}" ] && [ -f "$HOME/.mixos/mixos.sh" ]; then
    MIXOS_DIR="$HOME/.mixos"; SRC="${SRC:-$HOME/mixos}"
fi

ROM=los24
ROM_NAME="LineageOS 24"
ROM_MANIFEST="https://github.com/LineageOS/android"; ROM_BRANCH="lineage-24.0"
SRC="${SRC:-$HOME/los24}"
VARIANT="${VARIANT:-user}"
SESSION="los24"
LOG="$HOME/build.log"
MANIFEST_URL="https://raw.githubusercontent.com/kingD2N/android_device_xiaomi_ingres-old/lineage-24.0/local_manifests/ingres.xml"
HASIL_DIR="$HOME/hasil-los24"
SCRIPT="$(readlink -f "$0")"
CMD="${1:-all}"

ok()   { echo -e "\033[1;32m[OK]\033[0m $*"; }
info() { echo -e "\033[1;34m[..]\033[0m $*"; }
err()  { echo -e "\033[1;31m[GAGAL]\033[0m $*" >&2; }

# MIX OS (ROM kingD2N berbasis LineageOS 24): termius/mixos.sh mengisi MIXOS_DIR = folder repo MIX OS.
# mixos.sh di dalamnya mengganti nama ROM, sesi, log, dan folder hasil, lalu memberi mixos_patch,
# mixos_unpatch, dan mixos_zip. Kosong = LineageOS 24 biasa, tidak ada yang berubah.
if [ -n "${MIXOS_DIR:-}" ]; then
    [ -f "$MIXOS_DIR/mixos.sh" ] || { err "Repo MIX OS tidak ada di $MIXOS_DIR"; exit 1; }
    # shellcheck disable=SC1091
    . "$MIXOS_DIR/mixos.sh"
fi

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
# Awal skrip: zip di folder hasil yang lebih tua dari ini berasal dari build sebelumnya.
HASIL_T0=$(date +%s)
# Zip terbaru dari daftar "ls -t": jam file paling baru; kalau jamnya sama (zip tanggal lama
# adalah hard link ke OTA yang sama, jadi ikut tertimpa build baru), ambil nama paling akhir
# (tanggal terbaru). Tanpa ini zip build baru bisa diberi nama tanggal kemarin.
newest_zip() {
    local f t best="" bt=0
    while IFS= read -r f; do
        [ -f "$f" ] || continue
        t=$(stat -c %Y "$f" 2>/dev/null) || continue
        if [ "$t" -gt "$bt" ] || { [ "$t" -eq "$bt" ] && [[ "$f" > "$best" ]]; }; then
            best=$f; bt=$t
        fi
    done
    [ -n "$best" ] && echo "$best"
    return 0
}
# Zip ROM build sebelumnya di folder hasil dibuang supaya tidak ikut diupload lagi.
clean_old_hasil() {
    local f
    for f in "$HASIL_DIR"/*.zip "$HASIL_DIR"/*.sha256; do
        [ -f "$f" ] || continue
        [ "$(stat -c %Y "$f" 2>/dev/null || echo 0)" -lt "$HASIL_T0" ] && rm -f "$f"
    done
    return 0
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
    for d in "$HOME/lunaris" "$HOME/hasil-lunaris" "$HOME/build-lunaris.log" "$HOME/.ccache" "$@"; do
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
    echo "Simpan dulu zip ROM lama (mis. ~/hasil-lunaris) lewat SFTP kalau masih perlu."
    read -r -p "Ketik YA lalu Enter untuk menghapus: " jawab
    [ "$jawab" = "YA" ] || { info "Batal, tidak ada yang dihapus."; exit 0; }
    for s in los24 aospa lunaris; do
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
if [ -z "${TMUX:-}" ] && [ -z "${STY:-}" ] && [ "$CMD" != "clean" ] && [ "$CMD" != "reset-ingres" ]; then
    command -v byobu >/dev/null || { err "byobu tidak ada di server"; exit 1; }
    if byobu ls 2>/dev/null | grep -q "^$SESSION"; then
        err "Sesi '$SESSION' sudah ada (satu build per akun). Masuk dengan: byobu attach -t $SESSION"
        exit 1
    fi
    envs="MIXOS_DIR='${MIXOS_DIR:-}' MIXOS_VERSION='${MIXOS_VERSION:-}' MIXOS_ORG='${MIXOS_ORG:-}' MIXOS_TWRP='${MIXOS_TWRP:-1}' MIXOS_KERNEL='${MIXOS_KERNEL:-1}' MIXOS_SETELAN='${MIXOS_SETELAN:-1}' MIXOS_LAUNCHER='${MIXOS_LAUNCHER:-1}' MIXOS_SYSTEMUI='${MIXOS_SYSTEMUI:-1}' TELEGRAM='${TELEGRAM:-1}' SRC='$SRC' VARIANT='$VARIANT' DAX_STOCK='${DAX_STOCK:-0}' GBOARD_STOCK='${GBOARD_STOCK:-0}' GOOGLE_INSTALLER='${GOOGLE_INSTALLER:-0}' GOOGLE_SETUP='${GOOGLE_SETUP:-0}' MAINTAINER='${MAINTAINER:-kingD2N}' SIGN='${SIGN:-1}' SIGN_NEW='${SIGN_NEW:-0}' KEYS_DIR='${KEYS_DIR:-}' GAPPS='${GAPPS:-1}' DECRYPT='${DECRYPT:-1}' AOD_FADE_MS='${AOD_FADE_MS:-500}' DV_TMAX='${DV_TMAX:-800}' SB_ROWS='${SB_ROWS:-1}' APP_DPI='${APP_DPI:-1}' BUBBLES='${BUBBLES:-1}' CHARGE_ANIM='${CHARGE_ANIM:-1}' GLASS_FX='${GLASS_FX:-1}' CERAH_LONCAT='${CERAH_LONCAT:-0}' CERAH_GOOGLE='${CERAH_GOOGLE:-0}' GETAR_ASLI='${GETAR_ASLI:-0}' GOFILE='${GOFILE:-1}' GOFILE_TOKEN='${GOFILE_TOKEN:-}' JOBS='${JOBS:-}'"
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
    local known d bak="$HOME/los24-sisa-lama"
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
    local known d bak="$HOME/los24-sisa-lama"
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

# Launcher3: geser ke atas dari aplikasi melewati batas (ada getar), lepas -> aplikasi
# dibuka sebagai gelembung (bubble). Pengaturan ada di Setelan Layar utama.
# Patch disimpan di device tree.
L3_DIR=packages/apps/Launcher3
L3_PATCH="$SRC/device/xiaomi/ingres/patches/launcher3/0001-recents-freeform-gesture.patch"
fix_launcher3_bubble() {
    [ -f "$L3_PATCH" ] && [ -f "$L3_DIR/quickstep/src/com/android/quickstep/AbsSwipeUpHandler.java" ] || return 0
    git -C "$L3_DIR" apply --check -R "$L3_PATCH" 2>/dev/null && return 0   # sudah terpasang
    if git -C "$L3_DIR" apply "$L3_PATCH"; then
        info "Tambalan: Launcher3 geser ke atas -> gelembung aplikasi"
    else
        err "Tambalan Launcher3 gelembung tidak cocok lagi (Launcher3 berubah), dilewati"
    fi
}

# ------------------------------------------------------------- GApps
# Paket GApps Android 17 dari Evolution-X vendor_gms (GitHub, isi APK lewat Git LFS).
GMS_MANIFEST='<?xml version="1.0" encoding="UTF-8"?>
<!-- GApps untuk LineageOS 24 ingres (dibuat otomatis oleh build-ingres.sh) -->
<manifest>
  <remote name="evo-gms" fetch="https://github.com/Evolution-X" />
  <project path="vendor/gms" name="vendor_gms" remote="evo-gms" revision="cnb" clone-depth="1" />
</manifest>'
want_gms() { [ "${GAPPS:-1}" != 0 ] && [ "${GAPPS:-1}" != vanilla ]; }

# Pixel Launcher di vendor_gms butuh overlay Pixel (recents) yang tidak ada di LineageOS,
# jadi selalu dibuang: layar utama tetap Trebuchet dengan fitur geser-ke-gelembung.
# Selain itu, overlay apa pun di vendor_gms yang mengarahkan recents/home ke Pixel Launcher
# ikut diarahkan balik ke Launcher3 (dicari dari ISI file, bukan nama folder, karena
# vendor_gms bisa mengganti nama/struktur tanpa kabar). Kalau recents menunjuk ke aplikasi
# yang sudah dibuang, Trebuchet crash terus dan aplikasi tidak bisa dibuka.
GMS_SCAN_DIRS="vendor/gms vendor/pixel-style vendor/evolution"
GMS_RECENTS_RE='name="config_(recentsComponentName|secondaryHomePackage)">com\.google\.android\.apps\.nexuslauncher'
GMS_NEXUS_RE='^[[:space:]]*NexusLauncherRelease[[:space:]]*\\$'
# file xml yang masih mengarahkan recents/home ke Pixel Launcher
gms_launcher_refs() {
    local d dirs=""
    for d in $GMS_SCAN_DIRS; do [ -d "$d" ] && dirs="$dirs $d"; done
    [ -n "$dirs" ] || return 0
    grep -rlIE --include='*.xml' "$GMS_RECENTS_RE" $dirs 2>/dev/null || true
}
fix_gms_launcher() {
    local f
    for f in vendor/gms/gms*.mk; do
        [ -f "$f" ] || continue
        grep -q "$GMS_NEXUS_RE" "$f" || continue
        sed -i "/$GMS_NEXUS_RE/d" "$f"
        info "Tambalan: Pixel Launcher dibuang dari GApps (tetap Trebuchet)"
    done
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        sed -i \
            -e 's|\(name="config_recentsComponentName">\)com\.google\.android\.apps\.nexuslauncher/|\1com.android.launcher3/|' \
            -e 's|\(name="config_secondaryHomePackage">\)com\.google\.android\.apps\.nexuslauncher<|\1com.android.launcher3<|' \
            "$f"
        info "Tambalan: recents/home di $f diarahkan ke Launcher3"
    done < <(gms_launcher_refs)
    return 0
}
# Pengaman: kalau setelah ditambal recents/home masih menunjuk ke Pixel Launcher, ROM-nya
# pasti bermasalah di launcher. Lebih baik berhenti di sini daripada build berjam-jam.
verify_gms_launcher() {
    local left
    left=$(gms_launcher_refs)
    if [ -n "$left" ]; then
        err "Recents/home masih menunjuk ke Pixel Launcher setelah ditambal:"
        echo "$left" | sed 's/^/   /' >&2
        err "Trebuchet akan crash. Perbaiki fix_gms_launcher (struktur vendor_gms berubah)."
        return 1
    fi
    return 0
}

# Setup awal Google (akun Google saat boot pertama). Susunannya sama dengan MindTheGapps di basis
# LineageOS: SetupWizardPrebuilt + PartnerSetupPrebuilt dari vendor_gms, halamannya diatur
# LineageSetupWizard (wizard_script.xml). Dua hal di vendor_gms dibetulkan:
#   - SetupWizardPixelPrebuilt dibuang: khusus Pixel, crash di sini ("Pixel Setup keeps stopping").
#   - LineageSetupWizard tidak lagi digantikan SetupWizardPrebuilt (LOCAL_OVERRIDES_PACKAGES).
# Tanpa setup Google, perlindungan reset pabrik (FRP) dari ROM sebelumnya tidak pernah bisa dibuka
# sesudah format data: kunci layar ditolak ("Cannot change credential while factory reset
# protection is active"), begitu juga akun dan pemasangan aplikasi.
# GOOGLE_SETUP=1 = dengan setup Google (bawaan MIX OS). 0 = hanya LineageSetupWizard (bawaan
# LineageOS 24 sampai susunan ini terbukti di HP).
GMS_SUW_RE='^[[:space:]]*(SetupWizardPixelPrebuilt|SetupWizardPrebuilt|PartnerSetupPrebuilt)[_A-Za-z0-9.-]*[[:space:]]*(\\)?$'
GMS_PIXEL_SUW_RE='^[[:space:]]*SetupWizardPixelPrebuilt[_A-Za-z0-9.-]*[[:space:]]*(\\)?$'
GMS_GOOGLE_SUW_RE='^[[:space:]]*SetupWizardPrebuilt[_A-Za-z0-9.-]*[[:space:]]*(\\)?$'
GMS_SUW_OVERRIDE_RE='^LOCAL_OVERRIDES_PACKAGES.*[[:space:]=]LineageSetupWizard([[:space:]]|$)'
# Android.mk SetupWizardPrebuilt yang masih menggantikan LineageSetupWizard
gms_suw_overrides() {
    [ -d vendor/gms ] || return 0
    grep -rlE --include=Android.mk "$GMS_SUW_OVERRIDE_RE" vendor/gms 2>/dev/null || true
}
fix_gms_setupwizard() {
    [ -d vendor/gms ] || return 0
    local f n re="$GMS_PIXEL_SUW_RE" what="Pixel Setup"
    [ "${GOOGLE_SETUP:-0}" = 0 ] && { re="$GMS_SUW_RE"; what="Pixel/Google Setup"; }
    for f in vendor/gms/gms*.mk; do
        [ -f "$f" ] || continue
        n=$(grep -cE "$re" "$f")
        [ "$n" -gt 0 ] || continue
        sed -i -E "/$re/d" "$f"
        info "Tambalan: $what dibuang dari $(basename "$f") ($n paket)"
    done
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        sed -i -E '/^LOCAL_OVERRIDES_PACKAGES/ s/([[:space:]=])LineageSetupWizard([[:space:]]|$)/\1\2/' "$f"
        info "Tambalan: setup awal ROM tetap dipasang bersama setup Google"
    done < <(gms_suw_overrides)
    return 0
}
verify_gms_setupwizard() {
    [ "${GOOGLE_SETUP:-0}" = 0 ] && return 0
    local bad=""
    grep -qE "$GMS_GOOGLE_SUW_RE" vendor/gms/gms_full.mk 2>/dev/null || bad="setup Google tidak ada di gms_full.mk"
    grep -qE "$GMS_PIXEL_SUW_RE" vendor/gms/gms_full.mk 2>/dev/null && bad="Pixel Setup masih ada di gms_full.mk"
    [ -n "$(gms_suw_overrides)" ] && bad="setup awal ROM masih digantikan setup Google"
    [ -z "$bad" ] && return 0
    err "Setup awal GApps tidak beres: $bad (susunan vendor_gms berubah)."
    err "Perbaiki fix_gms_setupwizard, atau build dengan GOOGLE_SETUP=0 (tanpa setup Google)."
    return 1
}

# Aplikasi inti yang tetap memakai versi ROM. Setelan dan launcher LineageOS mencarinya dengan
# nama paket com.android.*, sedangkan pengganti dari vendor_gms bernama com.google.android.*
# (di EvoX namanya diganti lewat overlay). Akibatnya menunya hilang di build GApps:
#   SettingsIntelligence -> kolom pencarian Setelan
#   ThemePicker          -> Wallpaper & gaya (Setelan dan layar utama)
#   AvatarPicker         -> pilih foto profil pengguna
GMS_CORE_RE='^[[:space:]]*(SettingsIntelligenceGooglePrebuilt|WallpaperPickerGoogleRelease|AvatarPickerGoogle)[_A-Za-z0-9.-]*[[:space:]]*(\\)?$'
fix_gms_core_apps() {
    local f n
    for f in vendor/gms/gms*.mk; do
        [ -f "$f" ] || continue
        n=$(grep -cE "$GMS_CORE_RE" "$f")
        [ "$n" -gt 0 ] || continue
        sed -i -E "/$GMS_CORE_RE/d" "$f"
        info "Tambalan: pencarian Setelan, Wallpaper & gaya, foto profil tetap versi ROM di $(basename "$f") ($n paket)"
    done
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
fix_package_installer() {
    [ -f "$PI_PATCH" ] && [ -d frameworks/base/packages/PackageInstaller ] || return 0
    if git -C frameworks/base apply --check -R "$PI_PATCH" 2>/dev/null; then   # sudah terpasang
        drop_google_installer
        return 0
    fi
    if git -C frameworks/base apply "$PI_PATCH"; then
        info "Tambalan: PackageInstaller tampilan Lunaris"
    else
        err "Tambalan PackageInstaller Lunaris tidak cocok lagi (frameworks/base berubah), dilewati"
        return 0
    fi
    drop_google_installer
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

# FPS per aplikasi: Pengaturan > Tampilan > "Refresh rate per aplikasi".
# Framework (RefreshRatePolicy + PerAppRefreshRateStore) membaca Settings.System per_app_refresh_rate
# ("paket=rate,paket=rate"); app Settings menyediakan layar pemilihannya. Rate pilihan diabaikan
# untuk aplikasi kamera (rentang kamera Android 16 tidak diubah). ROM yang sudah punya fitur
# serupa sendiri tidak ditambal.
FW_PERAPP_PATCH="$SRC/device/xiaomi/ingres/patches/frameworks_base/0002-per-app-refresh-rate.patch"
SET_PERAPP_PATCH="$SRC/device/xiaomi/ingres/patches/settings/0001-per-app-refresh-rate.patch"
# Kembalikan berkas yang disentuh sebuah tambalan ke kondisi repo (tambalan lama tidak bisa di-reverse).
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
apply_tree_patch() {
    local dir="$1" patch="$2" marker="$3" name="$4"
    [ -f "$patch" ] && [ -f "$dir/$marker" ] || return 0
    git -C "$dir" apply --check -R "$patch" 2>/dev/null && return 0   # sudah terpasang
    if ! git -C "$dir" apply "$patch" 2>/dev/null; then
        reset_patch_files "$dir" "$patch"
        git -C "$dir" apply "$patch" 2>/dev/null || {
            err "Tambalan $name tidak cocok lagi (source ROM berubah), dilewati"
            return 0
        }
    fi
    info "Tambalan: $name"
}
fix_per_app_refresh_rate() {
    [ -f "$SET_PERAPP_PATCH" ] && [ -f packages/apps/Settings/res/xml/display_settings.xml ] || return 0
    if ! git -C packages/apps/Settings apply --check -R "$SET_PERAPP_PATCH" 2>/dev/null \
        && grep -rqsiE 'key="[a-z_]*(per_app_refresh|app_refresh_rate|screen_refresh_rate)[a-z_]*"' \
            packages/apps/Settings/res/xml 2>/dev/null; then
        info "FPS per aplikasi: ROM ini sudah punya sendiri, tambalan dilewati"
        return 0
    fi
    apply_tree_patch frameworks/base "$FW_PERAPP_PATCH" \
        services/core/java/com/android/server/wm/RefreshRatePolicy.java \
        "refresh rate per aplikasi (framework)"
    apply_tree_patch packages/apps/Settings "$SET_PERAPP_PATCH" \
        res/xml/display_settings.xml "refresh rate per aplikasi (Settings)"
}
unpatch_per_app_refresh_rate() {
    if [ -f "$FW_PERAPP_PATCH" ] && git -C frameworks/base apply --check -R "$FW_PERAPP_PATCH" 2>/dev/null; then
        git -C frameworks/base apply -R "$FW_PERAPP_PATCH" || true
    fi
    if [ -f "$SET_PERAPP_PATCH" ] && git -C packages/apps/Settings apply --check -R "$SET_PERAPP_PATCH" 2>/dev/null; then
        git -C packages/apps/Settings apply -R "$SET_PERAPP_PATCH" || true
    fi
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

# ---------- Alat build di server RBE ----------
# Alat RBE server menambah import "android/soong/remoteexec" ke build/soong/java/aapt2.go selagi build
# berjalan, tapi bagian yang memakainya tidak ikut terpasang di Android 17. Go menolak import yang tidak
# dipakai, jadi build berhenti di detik-detik awal. Import itu dipasang lebih dulu di sini beserta
# pemakaiannya; cara kerja aapt2 tidak berubah.
# Aturan Kotlin-nya (java/kotlin.go) memakai "$(perintah)", padahal di ninja harus "$$(perintah)":
# soong_build panic "invalid character after '$'". Pembaca aturan (build/blueprint) dibuat menerima
# keduanya. RBE khusus Kotlin belum terbukti jalan, jadi dimatikan lewat sakelar milik tambalan server
# itu sendiri (RBE_KOTLINC=false; RBE_KOTLINC=true = nyalakan). Variabel server yang ada tidak diubah.
# Semua ini hanya di server yang memakai RBE (USE_RBE).
SOONG_AAPT2="java/aapt2.go"
SOONG_TANDA="ingres: import untuk alat RBE server"
SOONG_NINJA_GO="ninja_strings.go"
unpatch_soong_rbe() {
    if grep -qs "ingresShellSubst" "build/blueprint/$SOONG_NINJA_GO"; then
        git -C build/blueprint checkout -q -- "$SOONG_NINJA_GO" 2>/dev/null || true
    fi
    grep -qs "$SOONG_TANDA" "build/soong/$SOONG_AAPT2" || return 0
    git -C build/soong checkout -q -- "$SOONG_AAPT2" 2>/dev/null || true
}
fix_soong_rbe() {
    local f="build/soong/$SOONG_AAPT2"
    [ -f "$f" ] || return 0
    unpatch_soong_rbe
    case "${USE_RBE:-}" in ''|0|false) return 0 ;; esac
    export RBE_KOTLINC="${RBE_KOTLINC:-false}"
    if python3 - "build/blueprint/$SOONG_NINJA_GO" <<'PY'
import sys
p = sys.argv[1]
t = open(p).read()
a = "func parseNinjaOrSimpleString(scope scope, str string) (*ninjaString, string, error) {\n"
if t.count(a) != 1 or '"strings"' not in t:
    sys.exit("ninja_strings.go tidak cocok")
open(p, "w").write(t.replace(a, """// ingres: "$(perintah)" dari alat RBE server dibaca sebagai "$$(perintah)", penulisan yang benar di ninja.
func ingresShellSubst(str string) string {
	if !strings.Contains(str, "$(") {
		return str
	}
	var b strings.Builder
	for i := 0; i < len(str); i++ {
		b.WriteByte(str[i])
		if str[i] == '$' && i+1 < len(str) && (str[i+1] == '$' || str[i+1] == '(') {
			if str[i+1] == '(' {
				b.WriteByte('$')
			}
			i++
			b.WriteByte(str[i])
		}
	}
	return b.String()
}

""" + a + "\tstr = ingresShellSubst(str)\n"))
PY
    then info "Tambalan: aturan Kotlin dari RBE server bisa dibaca (RBE_KOTLINC=$RBE_KOTLINC)"
    else err "build/blueprint berubah, penyesuaian aturan Kotlin dilewati"; fi
    if grep -q '"android/soong/remoteexec"' "$f"; then
        grep -q 'remoteexec\.' "$f" && return 0      # LineageOS sudah memakainya sendiri
        git -C build/soong checkout -q -- "$SOONG_AAPT2" 2>/dev/null
    fi
    if [ "$(grep -c '^	"android/soong/android"$' "$f")" = 1 ] && [ "$(grep -c '^func isPathValueResource' "$f")" = 1 ]; then
        sed -i -e 's|^	"android/soong/android"$|&\n	"android/soong/remoteexec"|' \
            -e "s|^func isPathValueResource|// $SOONG_TANDA\nvar _ = remoteexec.PoolKey\n\n&|" "$f"
        info "Tambalan: aapt2.go disesuaikan dengan RBE server"
    else
        err "aapt2.go LineageOS berubah, penyesuaian RBE dilewati"
    fi
    return 0
}

# ---------- Zip akhir untuk bot server ----------
# LineageOS membuat zip ROM dengan "ln -f": satu berkas dengan dua nama. Bot ServerHive menolaknya
# ("Symbolic links or unsafe files are not allowed"), jadi tombol Download di Telegram hanya berisi
# super_empty.img. Diganti "mv -f", sama dengan Evolution X yang zip-nya diterima bot.
BACON_MK="vendor/lineage/build/tasks/bacon.mk"
unpatch_zip_bot() {
    grep -qs 'mv -f $(INTERNAL_OTA_PACKAGE_TARGET) $(LINEAGE_TARGET_PACKAGE)' "$BACON_MK" || return 0
    git -C vendor/lineage checkout -q -- build/tasks/bacon.mk 2>/dev/null || true
}
fix_zip_bot() {
    [ -f "$BACON_MK" ] || return 0
    grep -q 'mv -f $(INTERNAL_OTA_PACKAGE_TARGET) $(LINEAGE_TARGET_PACKAGE)' "$BACON_MK" && return 0
    if grep -q 'ln -f $(INTERNAL_OTA_PACKAGE_TARGET) $(LINEAGE_TARGET_PACKAGE)' "$BACON_MK"; then
        sed -i 's/ln -f $(INTERNAL_OTA_PACKAGE_TARGET) $(LINEAGE_TARGET_PACKAGE)/mv -f $(INTERNAL_OTA_PACKAGE_TARGET) $(LINEAGE_TARGET_PACKAGE)/' "$BACON_MK"
        info "Tambalan: zip ROM bisa diunggah bot server ke Telegram"
    fi
    return 0
}

unpatch_source() {
    if [ -n "${MIXOS_DIR:-}" ]; then mixos_unpatch; fi
    unpatch_soong_rbe
    unpatch_zip_bot
    unpatch_status_bar_rows
    unpatch_per_app_dpi
    unpatch_bubbles
    unpatch_charge_anim
    unpatch_auto_brightness
    unpatch_brightness_curve
    unpatch_slider_haptics
    unpatch_dax
    unpatch_remote_buttons
    unpatch_spatial_audio
    unpatch_gboard
    unpatch_dv_cfg
    unpatch_aod_fade
    unpatch_per_app_refresh_rate
    if [ -f "$PI_PATCH" ] && git -C frameworks/base apply --check -R "$PI_PATCH" 2>/dev/null; then
        git -C frameworks/base apply -R "$PI_PATCH" || true
    fi
    git -C "$PI_GMS_DIR" checkout -q -- . 2>/dev/null || true
    git -C vendor/gms checkout -q -- . 2>/dev/null || true
    local d
    for d in vendor/pixel-style vendor/evolution; do
        git -C "$d" checkout -q -- '*.xml' 2>/dev/null || true
    done
    git -C hardware/qcom-caf/sm8450/display checkout -q -- composer/hwc_display.cpp 2>/dev/null || true
    git -C vendor/xiaomi/gamekey checkout -q -- third_party/rust daemon/src 2>/dev/null || true
    if [ -f "$L3_PATCH" ] && git -C "$L3_DIR" apply --check -R "$L3_PATCH" 2>/dev/null; then
        git -C "$L3_DIR" apply -R "$L3_PATCH" || true
    fi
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
# Gboard ingres: Gboard Patches (jasonwu1994/Gboard-patches) + "Ingres default settings"
# (setelan Gboard Patches bawaan dipulihkan sekali saat Gboard pertama dibuka; setelan pengguna
# tidak pernah ditimpa). Dibuat workflow gboard-ingres.yml di kingD2N/APK, rilis tetap
# "gboard-ingres" (sama dengan EvoX dan RROS). APK-nya menggantikan Gboard bawaan GApps (modul
# presigned yang sama): tanda tangan Google tetap, dan sebagai aplikasi sistem tidak perlu CorePatch.
# Gagal unduh atau sha256 tidak cocok -> Gboard bawaan GApps tetap dipakai. GBOARD_STOCK=1 = bawaan.
GBOARD_URL="https://github.com/kingD2N/APK/releases/download/gboard-ingres/Gboard-ingres.apk"
GBOARD_CACHE="$HOME/.cache/ingres-gboard"
# Letak Gboard di paket GApps tiap ROM (Pixel GMS, vendor/gms AxionOS/PenguinOS/EvoX, AOSPA)
GBOARD_APKS="vendor/pixel/gms/common/proprietary/product/app/LatinIMEGooglePrebuilt/LatinIMEGooglePrebuilt.apk
vendor/gms/common/proprietary/product/app/LatinIMEGooglePrebuilt/LatinIMEGooglePrebuilt.apk
vendor/gms/product/packages/apps/LatinIMEGooglePrebuilt/LatinIMEGooglePrebuilt.apk
vendor/google/gms/proprietary/product/app/LatinImeGoogle/LatinImeGoogle.apk"
# Anti update otomatis Play Store: penanda ini (di akar repo GApps) membuat device.mk memasang
# sysconfig <update-ownership> (pemilik update Gboard = "android"), sehingga Play Store butuh
# konfirmasi pengguna untuk menimpa Gboard ingres. Tambalan 0004 frameworks/base membuat aturan
# itu juga berlaku setelah dirty flash dan "Copot update" (AOSP: hanya clean flash).
GBOARD_MARK=.ingres-gboard-mod
GBOARD_OWNER_PATCH="$SRC/device/xiaomi/ingres/patches/frameworks_base/0004-pm-sysconfig-update-owner-existing-system-apps.patch"
gboard_gms_apks() {   # Gboard GApps yang ada di source ini
    local f
    while IFS= read -r f; do [ -f "$f" ] && echo "$f"; done <<<"$GBOARD_APKS"
    return 0
}
unpatch_gboard() {
    local f top
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        git -C "$(dirname "$f")" checkout -q -- "$(basename "$f")" 2>/dev/null || true
        top=$(git -C "$(dirname "$f")" rev-parse --show-toplevel 2>/dev/null) && rm -f "$top/$GBOARD_MARK"
    done < <(gboard_gms_apks)
    if [ -f "$GBOARD_OWNER_PATCH" ] \
            && git -C frameworks/base apply --check -R "$GBOARD_OWNER_PATCH" 2>/dev/null; then
        git -C frameworks/base apply -R "$GBOARD_OWNER_PATCH" || true
    fi
}
fix_gboard_owner() {
    [ -f "$GBOARD_OWNER_PATCH" ] && [ -d frameworks/base/services ] || return 0
    git -C frameworks/base apply --check -R "$GBOARD_OWNER_PATCH" 2>/dev/null && return 0   # sudah terpasang
    if git -C frameworks/base apply "$GBOARD_OWNER_PATCH"; then
        info "Tambalan: Play Store tidak bisa update Gboard ingres diam-diam"
    else
        err "Tambalan update owner Gboard tidak cocok lagi: perlindungan update hanya berlaku saat clean flash"
    fi
}
fix_gboard() {
    local apks f top sha got n=0
    apks=$(gboard_gms_apks)
    [ -n "$apks" ] || return 0   # build vanilla / susunan GApps berubah
    case "${GAPPS:-}" in 0|vanilla|false) unpatch_gboard; return 0 ;; esac
    if [ "${GBOARD_STOCK:-0}" = 1 ]; then
        unpatch_gboard
        return 0
    fi
    mkdir -p "$GBOARD_CACHE"
    if ! sha=$(curl -fsSL --retry 2 "$GBOARD_URL.sha256" 2>/dev/null | awk '{print $1}') \
            || ! [[ "$sha" =~ ^[0-9a-f]{64}$ ]]; then
        # GitHub kadang menolak server (403). Salinan dari build sebelumnya sudah dicocokkan sha256-nya
        # saat diunduh (nama akhirnya baru dipakai setelah cocok), jadi aman dipakai lagi.
        if [ -s "$GBOARD_CACHE/Gboard-ingres.apk" ] && unzip -tqq "$GBOARD_CACHE/Gboard-ingres.apk" >/dev/null 2>&1; then
            info "Gboard ingres: GitHub tidak bisa dibaca, pakai salinan yang tersimpan di server"
            sha=$(sha256sum "$GBOARD_CACHE/Gboard-ingres.apk" | awk '{print $1}')
        else
            err "Gboard ingres: rilis gboard-ingres tidak bisa dibaca, pakai Gboard bawaan GApps"
            unpatch_gboard
            return 0
        fi
    fi
    got=$(sha256sum "$GBOARD_CACHE/Gboard-ingres.apk" 2>/dev/null | awk '{print $1}')
    if [ "$got" != "$sha" ]; then
        info "Unduh Gboard ingres"
        if ! curl -fL --retry 3 -o "$GBOARD_CACHE/Gboard-ingres.apk.part" "$GBOARD_URL"; then
            err "Gboard ingres gagal diunduh, pakai Gboard bawaan GApps"
            rm -f "$GBOARD_CACHE/Gboard-ingres.apk.part"; unpatch_gboard; return 0
        fi
        got=$(sha256sum "$GBOARD_CACHE/Gboard-ingres.apk.part" | awk '{print $1}')
        if [ "$got" != "$sha" ]; then
            err "Gboard ingres: sha256 tidak cocok, pakai Gboard bawaan GApps"
            rm -f "$GBOARD_CACHE/Gboard-ingres.apk.part"; unpatch_gboard; return 0
        fi
        mv -f "$GBOARD_CACHE/Gboard-ingres.apk.part" "$GBOARD_CACHE/Gboard-ingres.apk"
    fi
    while IFS= read -r f; do
        cmp -s "$GBOARD_CACHE/Gboard-ingres.apk" "$f" || { cp -f "$GBOARD_CACHE/Gboard-ingres.apk" "$f"; n=1; }
        top=$(git -C "$(dirname "$f")" rev-parse --show-toplevel 2>/dev/null) && touch "$top/$GBOARD_MARK"
    done <<<"$apks"
    [ $n = 1 ] && info "Tambalan: Gboard ingres (Gboard Patches + setelan bawaan) menggantikan Gboard GApps (GBOARD_STOCK=1 = bawaan)"
    fix_gboard_owner
}

# Dolby Atmos: tuning speaker POCO F4 GT (sama dengan RROS; diuji di HP 13-14/12/2026 tanpa error
# dms). dax-default.xml bawaan Dolby ROM ini (hardware/dolby Sony, Ghosuto, cnb-aidl, atau blob
# vendor ingres; semuanya DAX3 3.7.0.8, format 3.3) diganti configs/dolby/dax-default.xml: tuning
# speaker Xiaomi untuk DAX3 (virtual-bass-harmgains 4 nilai), profil Musik dan Dinamis dengan
# surround lebih lebar (virtualizer mulai 328 Hz, surround-boost 96) dan kompresi ringan
# (volmax 56). DAX_STOCK=1 = tuning bawaan.
DAX_INGRES="$SRC/device/xiaomi/ingres/configs/dolby/dax-default.xml"
DAX_FILES="hardware/dolby/proprietary/vendor/etc/dolby/dax-default.xml
hardware/dolby/configs/dax/dax-default.xml
hardware/dolby/configs/dax-default.xml
vendor/xiaomi/ingres/proprietary/vendor/etc/dolby/dax-default.xml"
dax_files() {   # dax-default.xml Dolby yang ada di source ini
    local f
    while IFS= read -r f; do [ -f "$f" ] && echo "$f"; done <<<"$DAX_FILES"
    return 0
}
unpatch_dax() {
    local f
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        git -C "$(dirname "$f")" checkout -q -- "$(basename "$f")" 2>/dev/null || true
    done < <(dax_files)
}
fix_dax() {
    local f n=0
    [ -f "$DAX_INGRES" ] || return 0
    if [ "${DAX_STOCK:-0}" = 1 ]; then
        unpatch_dax
        return 0
    fi
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        cmp -s "$DAX_INGRES" "$f" || cp -f "$DAX_INGRES" "$f"
        n=1
    done < <(dax_files)
    [ $n = 1 ] && info "Tambalan: Dolby Atmos memakai tuning speaker POCO F4 GT (surround lebar, DAX_STOCK=1 = bawaan)"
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
# Audio spasial Dolby (Spatializer libswspatializer) tanpa kresek. Diuji di RROS 15/12/2026 dengan
# termius/spasial.sh: periode HAL 40 ms, write terlambat 0, kresek hilang.
# Penyebab kresek: HAL audio sm8450 (HIDL 7.0) tidak mengenal flag SPATIALIZER; libaudiohal
# menggantinya dengan FAST|DEEP_BUFFER dan HAL memilih jalur low latency (4 ms). Saat aplikasi
# membuka/menutup suara (mis. scroll Shopee), Dolby DAP tersendat sampai 26 ms -> output kekurangan
# data -> kresek. Perbaikan: tambalan HAL (output spasial = deep buffer 40 ms x 2), lalu "spatial
# output" + efek libswspatializer dipasang di konfigurasi audio sm8450-common. Hanya dipasang bila
# tambalan HAL terpasang dan Dolby ROM ini punya libswspatializer. SPATIAL=0 = tanpa audio spasial.
SPATIAL_PATCH="$SRC/device/xiaomi/ingres/patches/audio_primary_hal/0001-spatializer-deep-buffer.patch"
SPATIAL_HAL_DIRS="hardware/qcom-caf/sm8450/audio/primary-hal vendor/qcom/opensource/audio-hal/primary-hal"
SPATIAL_CFG_DIRS="device/xiaomi/sm8450-common/audio device/xiaomi/sm8450-common/configs/audio"
SPATIAL_XMLS="audio_policy_configuration.xml audio_policy_configuration_a2dp_offload_disabled.xml audio_effects.xml"
SPATIAL_MARK="Audio spasial Dolby (ingres)"
unpatch_spatial_audio() {
    local d f
    for d in $SPATIAL_HAL_DIRS; do
        grep -q 'IsSpatializerOutput' "$d/hal/AudioStream.cpp" 2>/dev/null \
            && git -C "$d" checkout -q -- hal/AudioStream.cpp 2>/dev/null
    done
    for d in $SPATIAL_CFG_DIRS; do
        for f in $SPATIAL_XMLS; do
            grep -q "$SPATIAL_MARK" "$d/$f" 2>/dev/null && git -C "$d" checkout -q -- "$f" 2>/dev/null
        done
    done
    return 0
}
fix_spatial_audio() {
    local d hal="" cfg="" f files=()
    if [ "${SPATIAL:-1}" = 0 ]; then
        unpatch_spatial_audio
        return 0
    fi
    for d in $SPATIAL_HAL_DIRS; do
        [ -f "$d/hal/AudioStream.cpp" ] && { hal=$d; break; }
    done
    for d in $SPATIAL_CFG_DIRS; do
        [ -f "$d/audio_effects.xml" ] && { cfg=$d; break; }
    done
    # HAL audio AIDL (mis. tree kernel 6.6) tidak punya hal/AudioStream.cpp/audio_effects.xml ini
    [ -n "$hal" ] && [ -n "$cfg" ] && [ -f "$SPATIAL_PATCH" ] || return 0
    if [ -z "$(find hardware/dolby vendor/xiaomi vendor/ingres -name libswspatializer.so 2>/dev/null | head -n 1)" ]; then
        info "Audio spasial dilewati: Dolby ROM ini tidak membawa libswspatializer"
        unpatch_spatial_audio
        return 0
    fi
    if ! git -C "$hal" apply --check -R "$SPATIAL_PATCH" 2>/dev/null; then
        grep -q 'IsSpatializerOutput' "$hal/hal/AudioStream.cpp" \
            && git -C "$hal" checkout -q -- hal/AudioStream.cpp 2>/dev/null
        if ! git -C "$hal" apply "$SPATIAL_PATCH" 2>/dev/null; then
            err "Audio spasial tidak dipasang: tambalan HAL audio tidak cocok dengan $hal (tanpa itu suara kresek)"
            unpatch_spatial_audio
            return 0
        fi
    fi
    for f in $SPATIAL_XMLS; do
        [ -f "$cfg/$f" ] && files+=("$cfg/$f")
    done
    if python3 - "$SPATIAL_MARK" "${files[@]}" <<'PY'
import re, sys

MARK = sys.argv[1]
SINKS = {"Speaker", "Wired Headset", "Wired Headphones", "USB Device Out", "USB Headset Out",
         "BT A2DP Out", "BT A2DP Headphones", "BT A2DP Speaker"}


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
    ind = re.match(r'[ \t]*', mod[ls:]).group(0) + '    '
    mix = (f'{ind}<!-- {MARK}: HAL memakai deep buffer -->\n'
           f'{ind}<mixPort name="spatial output" role="source" flags="AUDIO_OUTPUT_FLAG_SPATIALIZER">\n'
           f'{ind}    <profile name="" format="AUDIO_FORMAT_PCM_16_BIT"\n'
           f'{ind}             samplingRates="48000" channelMasks="AUDIO_CHANNEL_OUT_STEREO"/>\n'
           f'{ind}</mixPort>\n')
    mod = mod[:ls] + mix + mod[ls:]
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
    lib = re.search(r'^([ \t]*)</libraries>', s, re.M)
    fx = re.search(r'^([ \t]*)</effects>', s, re.M)
    if not lib or not fx:
        sys.exit(f"{path}: </libraries> atau </effects> tidak ditemukan")
    li, ei = lib.group(1) + '    ', fx.group(1) + '    '
    s = (s[:lib.start()]
         + f'{li}<!-- {MARK} -->\n{li}<library name="spatializer" path="libswspatializer.so"/>\n'
         + s[lib.start():])
    fx = re.search(r'^([ \t]*)</effects>', s, re.M)
    s = (s[:fx.start()]
         + f'{ei}<!-- {MARK} -->\n'
         + f'{ei}<effect name="spatializer" library="spatializer" uuid="ccd4cf09-a79d-46c2-9aae-06a1698d6c8f"/>\n'
         + s[fx.start():])
    open(path, 'w').write(s)


for p in sys.argv[2:]:
    (effects if p.endswith('audio_effects.xml') else policy)(p)
PY
    then
        info "Tambalan: Audio spasial Dolby tanpa kresek (HAL deep buffer 40 ms; SPATIAL=0 = tanpa)"
    else
        err "Audio spasial: konfigurasi audio sm8450-common tidak dikenali, dilewati"
        unpatch_spatial_audio
    fi
    return 0
}

# ---------- Kecerahan otomatis tidak loncat ----------
# Sesudah slider kecerahan disentuh di mode otomatis, penyesuaian sementaranya bisa tertinggal bila
# nilainya sama dengan setelan. Selama tertinggal, sistem menganggap slider masih dipegang dan semua
# perubahan kecerahan otomatis langsung loncat tanpa animasi sampai reboot. Sama dengan tambalan RROS
# yang sudah berfungsi di HP (12/2026). CERAH_LONCAT=1 = tanpa tambalan ini (perilaku asli).
FW_BRIGHTADJ_PATCH="$SRC/device/xiaomi/ingres/patches/frameworks_base/0009-auto-brightness-temporary-adjustment-not-stuck.patch"
BRIGHTADJ_FILE="services/core/java/com/android/server/display/brightness/strategy/AutomaticBrightnessStrategy.java"
unpatch_auto_brightness() {
    grep -qs 'ingres: penyesuaian sementara' "frameworks/base/$BRIGHTADJ_FILE" || return 0
    git -C frameworks/base checkout -q -- "$BRIGHTADJ_FILE" 2>/dev/null || true
}
fix_auto_brightness() {
    unpatch_auto_brightness
    [ "${CERAH_LONCAT:-0}" = 1 ] && return 0
    apply_tree_patch frameworks/base "$FW_BRIGHTADJ_PATCH" "$BRIGHTADJ_FILE" \
        "kecerahan otomatis berubah halus, tidak loncat setelah slider disentuh"
}

# ---------- Kurva kecerahan otomatis tidak ditimpa aplikasi Google ----------
# Kecerahan Adaptif Google belajar dari geseran slider lalu mengganti kurva kecerahan ROM. Di ingres
# kurva belajarnya jadi datar (gelap 16 nit, ruangan 61 nit; bawaan ROM 3,9 dan 83 nit), jadi
# kecerahan otomatis terasa tidak berfungsi (26/12/2026, terbukti normal lagi setelah kurva
# dikembalikan). Kini kurva dari aplikasi diabaikan, juga yang sudah telanjur tersimpan di /data.
# Slider tetap berfungsi seperti biasa. CERAH_GOOGLE=1 = tanpa tambalan ini (perilaku asli).
CURVE_FILE="services/core/java/com/android/server/display/DisplayManagerService.java"
CURVE_MARK="ingres: kurva kecerahan ROM"

unpatch_brightness_curve() {
    grep -qs "$CURVE_MARK" "frameworks/base/$CURVE_FILE" || return 0
    git -C frameworks/base checkout -q -- "$CURVE_FILE" 2>/dev/null || true
}

fix_brightness_curve() {
    local f="frameworks/base/$CURVE_FILE"
    [ -f "$f" ] || return 0
    unpatch_brightness_curve
    [ "${CERAH_GOOGLE:-0}" = 1 ] && return 0
    if python3 - "$f" "$CURVE_MARK" <<'PY'
import re, sys
f, mark = sys.argv[1:3]
s = open(f, encoding="utf-8").read()
# 1. Kurva baru dari aplikasi tidak dipasang. Kurva null (kembali ke bawaan) tetap diterima.
s, a = re.subn(r"(private void setBrightnessConfigurationForDisplayInternal\([^)]*\) \{\n"
               r" +validateBrightnessConfiguration\(c\);\n)",
               lambda m: m[1] + "        if (c != null) return; // " + mark + "\n", s)
# 2. Kurva lama yang tersimpan di /data tidak dipakai lagi saat menyala.
s, b = re.subn(r"(private BrightnessConfiguration getBrightnessConfigForDisplayWithPdsFallbackLocked\("
               r"[^)]*\) \{\n(?:(?!\n    \}\n).)*?)        return config;\n(    \}\n)",
               lambda m: m[1] + "        return null; // " + mark + "\n" + m[2], s, flags=re.S)
if (a, b) != (1, 1):
    sys.exit(1)
open(f, "w", encoding="utf-8").write(s)
PY
    then
        info "Tambalan: kurva kecerahan otomatis memakai bawaan ROM, tidak ditimpa Google"
    else
        err "DisplayManagerService berubah, tambalan kurva kecerahan dilewati (ROM tetap bisa di-build)"
    fi
    return 0
}

# Getar slider (volume, panel volume, slider kecerahan View) dibuat lembut. HAL getar POCO F4 GT
# tidak punya primitive (durasi LOW_TICK 0 ms), sehingga SliderHapticFeedbackProvider memutar
# tekstur hampir tiap frame (terasa "brrr" cepat saat volume digeser, dan getar beruntun seperti
# itu bisa membuat driver getar macet). Di HAL tanpa primitive: satu getar tekstur halus tiap 10%
# gerakan, minimal 60 ms, sama dengan slider kecerahan QS. HP dengan primitive tidak berubah.
# GETAR_ASLI=1 = tanpa tambalan ini.
SLIDER_HAPTICS=frameworks/base/packages/SystemUI/src/com/android/systemui/haptics/slider/SliderHapticFeedbackProvider.kt
unpatch_slider_haptics() {
    git -C frameworks/base checkout -q -- "${SLIDER_HAPTICS#frameworks/base/}" 2>/dev/null || true
}
fix_slider_haptics() {
    [ -f "$SLIDER_HAPTICS" ] || return 0   # source belum disinkron
    unpatch_slider_haptics
    [ "${GETAR_ASLI:-0}" = 1 ] && return 0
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

patch_source() {
    fix_soong_rbe
    fix_zip_bot
    fix_dv_cfg
    fix_aod_fade
    fix_per_app_refresh_rate
    fix_dolby_vision
    fix_gamekey
    # fix_launcher3_bubble  # dimatikan: gestur gelembung hanya dipasang di AxionOS, EvoX, RROS
    fix_package_installer
    fix_gms_launcher
    fix_gms_setupwizard
    fix_gms_core_apps
    fix_gms_lfs
    fix_gboard
    fix_dax
    fix_remote_buttons
    fix_spatial_audio
    fix_status_bar_rows
    fix_per_app_dpi
    fix_bubbles
    fix_charge_anim
    fix_auto_brightness
    fix_brightness_curve
    fix_slider_haptics
    if [ -n "${MIXOS_DIR:-}" ]; then mixos_patch; fi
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
    label_bot lepas
    local cur_url cur_branch
    cur_url=$(git -C .repo/manifests config remote.origin.url 2>/dev/null || true)
    cur_branch=$(git -C .repo/manifests config branch.default.merge 2>/dev/null | sed 's#refs/heads/##' || true)
    if [ ! -d .repo ]; then
        check_disk 300
        info "repo init $ROM_NAME"
        repo init -u "$ROM_MANIFEST" -b "$ROM_BRANCH" \
            --git-lfs --no-clone-bundle --depth=1 || { err "repo init gagal"; exit 1; }
    elif [ "${cur_url%.git}" != "$ROM_MANIFEST" ] || { [ -n "$cur_branch" ] && [ "$cur_branch" != "$ROM_BRANCH" ]; }; then
        info "Pindah manifest ke $ROM_NAME (source yang sama dipakai ulang)"
        repo init -u "$ROM_MANIFEST" -b "$ROM_BRANCH" \
            --git-lfs --no-clone-bundle --depth=1 || { err "repo init gagal"; exit 1; }
    fi
    mkdir -p .repo/local_manifests
    # local manifest lama (percobaan sebelumnya) bisa bentrok, singkirkan
    for f in .repo/local_manifests/*.xml; do
        case "$(basename "$f")" in ingres.xml|gapps.xml) continue ;; esac
        [ -e "$f" ] && mv -f "$f" "$f.bak" && info "Menyingkirkan $(basename "$f")"
    done
    curl -fsSL -o .repo/local_manifests/ingres.xml "$MANIFEST_URL" || { err "Gagal unduh local manifest"; exit 1; }
    if want_gms; then
        printf '%s\n' "$GMS_MANIFEST" > .repo/local_manifests/gapps.xml
        info "GApps: vendor/gms (Evolution-X vendor_gms) ikut di-sync"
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
    local n rc synced=0 cfail d slog="$HOME/sync-$ROM.log"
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

    # pastikan bagian penting ingres benar-benar lengkap
    if ! [ -f vendor/xiaomi/ingres/ingres-vendor.mk ] \
        || ! [ -f device/xiaomi/sm8450-common/common.mk ] \
        || ! [ -f kernel/xiaomi/sm8450/arch/arm64/configs/vendor/ingres_GKI.config ]; then
        restore_leftovers
        info "Mengulang sync repo ingres yang belum lengkap"
        repo sync -c --force-sync device/xiaomi/ingres device/xiaomi/sm8450-common vendor/xiaomi/ingres kernel/xiaomi/sm8450 || true
    fi
    restore_leftovers
    move_leftovers
    patch_source
    verify_gms_launcher || err "Periksa tambalan launcher sebelum build"
    if want_gms; then verify_gms_setupwizard || true; fi
    ok "Source siap di $SRC"
}

# Header kernel hasil generate (generated_kernel_includes) hanya dibuat ulang kalau
# Makefile/include kernel berubah. Kalau header UAPI vendor (audio/display) tidak
# lengkap, hapus supaya dibuat ulang dari kernel yang sekarang.
fix_kernel_headers() {
    local g=out/soong/.intermediates/vendor/lineage/build/soong/generated_kernel_includes
    [ -d "$g" ] || return 0
    if [ -z "$(find "$g" -path '*usr/include/display/drm/sde_drm.h' -print -quit 2>/dev/null)" ] \
        || [ -z "$(find "$g" -path '*usr/include/audio/linux/msm_audio.h' -print -quit 2>/dev/null)" ]; then
        info "Header kernel tidak lengkap, dibuat ulang"
        rm -rf "$g"
    fi
}

# --------------------------------------------------------- tanda tangan
# Nama maintainer: tampil di versi LineageOS (Setelan -> Tentang ponsel) dan nama zip
# (lineage-24.0-<tanggal>-UNOFFICIAL-<nama>-ingres.zip), plus ro.build.user/host.
MAINTAINER="${MAINTAINER:-kingD2N}"
set_maintainer() {
    export BUILD_USERNAME="$MAINTAINER" BUILD_HOSTNAME="$MAINTAINER"
    if grep -rqs TARGET_UNOFFICIAL_BUILD_ID vendor/lineage/config/; then
        export TARGET_UNOFFICIAL_BUILD_ID="$MAINTAINER"
        info "Maintainer: $MAINTAINER (versi LineageOS & nama zip)"
    else
        info "Maintainer: $MAINTAINER (ro.build.user/host; versi LineageOS tidak mendukung nama tambahan)"
    fi
}
# Kunci tanda tangan pribadi (release-keys). Disimpan di luar source ($KEYS_DIR) supaya
# tidak ikut terhapus saat sync ulang, dan tidak pernah masuk ke GitHub.
# SIMPAN CADANGAN folder ini: tanpa kunci yang sama, ROM berikutnya wajib clean flash.
# SIGN=0 = build test-keys bawaan LineageOS.
KEYS_DIR="${KEYS_DIR:-$HOME/.ingres-keys}"
KEY_NAMES="releasekey platform shared media networkstack sdk_sandbox bluetooth nfc verity testkey cyngn-app testcert"
KEY_SUBJECT="/C=ID/ST=Indonesia/L=Indonesia/O=$MAINTAINER/OU=$MAINTAINER/CN=$MAINTAINER"
setup_signing() {
    local priv=vendor/lineage-priv/keys k made=0
    if [ "${SIGN:-1}" = 0 ]; then
        rm -rf vendor/lineage-priv
        info "Tanda tangan: test-keys bawaan (SIGN=0)"
        return 0
    fi
    if ! grep -rqs 'lineage-priv/keys/keys.mk' vendor/lineage/; then
        err "vendor/lineage tidak membaca vendor/lineage-priv/keys/keys.mk, build dihentikan (test-keys tidak bisa dirty flash)"
        exit 1
    fi
    [ -x development/tools/make_key ] || { err "development/tools/make_key tidak ada, build dihentikan (test-keys tidak bisa dirty flash)"; exit 1; }
    mkdir -p "$KEYS_DIR" && chmod 700 "$KEYS_DIR"
    for k in $KEY_NAMES; do
        [ -f "$KEYS_DIR/$k.pk8" ] && [ -f "$KEYS_DIR/$k.x509.pem" ] && continue
        rm -f "$KEYS_DIR/$k.pk8" "$KEYS_DIR/$k.x509.pem"
        # tanpa password: make_key membaca satu baris kosong dari stdin.
        # make_key menolak path yang mengandung titik (mis. ".ingres-keys"), jadi dijalankan
        # dari dalam folder kunci dengan nama kunci saja.
        (cd "$KEYS_DIR" && echo | "$SRC/development/tools/make_key" "$k" "$KEY_SUBJECT") >/dev/null 2>&1
        if ! [ -s "$KEYS_DIR/$k.pk8" ] || ! [ -s "$KEYS_DIR/$k.x509.pem" ]; then
            err "Gagal membuat kunci $k, build dihentikan (test-keys tidak bisa dirty flash)"
            exit 1
        fi
        made=$((made+1))
    done
    chmod 600 "$KEYS_DIR"/* 2>/dev/null
    rm -rf vendor/lineage-priv && mkdir -p "$priv"
    for k in $KEY_NAMES; do
        # disalin (bukan symlink): sandbox build tidak selalu bisa membaca di luar source
        cp -f "$KEYS_DIR/$k.pk8" "$KEYS_DIR/$k.x509.pem" "$priv/"
    done
    echo 'PRODUCT_DEFAULT_DEV_CERTIFICATE := vendor/lineage-priv/keys/releasekey' > "$priv/keys.mk"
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
    if [ "$made" -gt 0 ]; then
        info "Tanda tangan: $made kunci baru dibuat di $KEYS_DIR (backup folder ini!)"
    else
        info "Tanda tangan: pakai kunci pribadi dari $KEYS_DIR"
    fi
}

# ----------------------------------------------------------------- build
# Logo ROM di terminal, bila ROM-nya punya (MIX OS)
# Bot server mengambil nama dan logo ROM dari pemilik alamat manifest (profil GitHub-nya), jadi ROM turunan
# terbaca sebagai ROM dasarnya. ROM_LABEL (diisi mixos.sh) dipasang sebagai alamat itu selama build saja;
# isi source tetap dari ROM_MANIFEST, dan alamat asli dikembalikan saat skrip selesai, gagal, atau sebelum sync.
label_bot() {
    local d="$SRC/.repo/manifests" u
    [ -n "${ROM_LABEL:-}" ] && [ -d "$d" ] || return 0
    u=$(git -C "$d" config remote.origin.url 2>/dev/null)
    case "$1" in
        pasang)
            if [ "${u%.git}" != "$ROM_MANIFEST" ] && [ "$u" != "$ROM_LABEL" ]; then
                err "Bot server: nama $ROM_NAME tidak dipasang, alamat manifest lain: $u (build tetap lanjut)"; return 0
            fi
            git -C "$d" config remote.origin.url "$ROM_LABEL" && [ "$(git -C "$d" config remote.origin.url)" = "$ROM_LABEL" ] \
                || { err "Bot server: alamat manifest tidak bisa diganti, bot akan menulis nama ROM dasarnya (build tetap lanjut)"; return 0; }
            trap 'label_bot lepas' EXIT
            info "Bot server: nama ROM selama build = $ROM_NAME ($ROM_LABEL)" ;;
        lepas) [ "$u" != "$ROM_LABEL" ] || git -C "$d" config remote.origin.url "$ROM_MANIFEST" ;;
    esac
    return 0
}

logo_rom() { if declare -F mixos_logo >/dev/null; then mixos_logo "$@"; fi; return 0; }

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
    verify_gms_launcher || exit 1
    if want_gms; then verify_gms_setupwizard || exit 1; fi
    fix_kernel_headers
    set_maintainer
    setup_signing
    info "Varian build: $VARIANT"
    if [ "${DECRYPT:-1}" = 0 ]; then export TARGET_DECRYPTED_DATA=false; info "/data terenkripsi"; else export TARGET_DECRYPTED_DATA=true; info "/data tanpa enkripsi (decrypt)"; fi
    set +u   # envsetup.sh / breakfast memakai variabel yang belum diisi
    local start rc
    start=$(date +%s)
    info "ROM: $ROM_NAME"
    label_bot pasang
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
    for g in $gms_list; do
        build_variant "$g" "$jobs"
    done
    local menit=$(( ($(date +%s) - start) / 60 ))
    echo "Durasi total: $menit menit"
    ok "BUILD BERHASIL"
    ls -lh "$HASIL_DIR"
    if [ "${GOFILE:-1}" != 0 ]; then
        do_upload || echo "Upload GoFile gagal. Ulangi dengan: bash $SCRIPT upload"
    else
        echo "Ambil file di folder $HASIL_DIR lewat SFTP Termius."
    fi
    if declare -F mixos_telegram >/dev/null; then mixos_telegram kirim "$menit" || true; fi
    logo_rom selesai "$menit"
}

# Pastikan GApps benar-benar masuk ROM. Layanan Google Play ada di dalam APEX gmssystem.
cek_gapps() {   # cek_gapps <out/target/product/ingres>
    local kurang="" x f
    for x in "Layanan Google Play;*google.android.gmssystem*.apex" "Play Store;Phonesky.apk" "Google Services Framework;GoogleServicesFramework.apk"; do
        f=$(find "$1/product" "$1/system_ext" "$1/system" -name "${x#*;}" -size +100k -print -quit 2>/dev/null)
        [ -n "$f" ] || kurang="$kurang${kurang:+, }${x%%;*}"
    done
    if [ -z "$kurang" ]; then ok "GApps ada di ROM: Layanan Google Play, Play Store, Google Services Framework"
    else err "GApps TIDAK lengkap di ROM ini, tidak ditemukan: $kurang. Kirim screenshot ini sebelum di-flash."; fi
    return 0
}

# Berkas yang isinya rusak (disk/RAM server) tidak menggagalkan build, tapi di HP layanan atau aplikasinya
# crash (30/12/2026: satu berkas data sensor rusak, semua kamera mati), dan build berikutnya memakai lagi
# berkas rusak dari out/. Yang rusak dipulihkan dari git atau dibuang supaya dibuat ulang.
CEK_URL="https://raw.githubusercontent.com/kingD2N/Device_ingres_aospa/main/termius"
jalankan_cek() {   # jalankan_cek <berkas .py> <mode> [zip] -> kode keluar alatnya; 0 juga bila dilewati
    local t rc
    t=$(mktemp) || return 0
    if curl -fsSL "$CEK_URL/$1?$(date +%s)" -o "$t"; then python3 "$t" "$2" "$SRC" ${3:+"$3"}; rc=$?
    else echo "Pemeriksa $1 tidak bisa diunduh, dilewati."; rc=0; fi
    rm -f "$t"
    return "$rc"
}
cek_sumber_vendor() {   # sebelum build
    [ "${CEK_BLOB:-1}" != 0 ] || return 0
    info "Cek keutuhan berkas vendor di source"
    jalankan_cek cek-blob.py sumber
    [ $? -ne 4 ] || err "Ada berkas vendor yang rusak dan tidak bisa dipulihkan. Sync ulang repo di atas, lalu build lagi. Kirim screenshot ini"
    return 0
}
buang_rusak() {   # sesudah build. 0 = ada yang dibuang, perlu build lagi
    [ "${CEK_BLOB:-1}" != 0 ] || return 1
    local ada=1
    jalankan_cek cek-blob.py bersih; [ $? -ne 3 ] || ada=0
    jalankan_cek cek-dex.py bersih; [ $? -ne 3 ] || ada=0
    return "$ada"
}

# Salin zip ROM ke folder hasil, lalu periksa salinannya: itulah yang diunggah dan di-flash (2/1/2027: berkas kamera di
# HP rusak padahal hasil build sudah diperiksa). Rusak saat disalin = disalin ulang; zip aslinya rusak = dikemas ulang.
salin_zip() {   # salin_zip <zip di out/> <nama di folder hasil>
    local zip="$1" tujuan="$HASIL_DIR/$2" p="out/target/product/ingres"
    cp "$zip" "$tujuan" || return 1
    [ "${CEK_BLOB:-1}" != 0 ] || return 0
    info "Cek keutuhan zip ROM (beberapa menit)"
    jalankan_cek cek-blob.py zip "$tujuan"; [ $? -eq 3 ] || return 0
    err "Zip yang akan di-flash rusak. Disalin ulang dari hasil build"
    cp "$zip" "$tujuan"
    jalankan_cek cek-blob.py zip "$tujuan"; [ $? -eq 3 ] || return 0
    err "Zip aslinya juga rusak. Dikemas ulang"
    rm -f "$zip"; rm -rf "${p:?}/obj/PACKAGING/target_files_intermediates"
    if m bacon ${JOBS:+-j"$JOBS"} 2>&1 | tee -a "$LOG" && [ -f "$zip" ]; then
        cp "$zip" "$tujuan"
        jalankan_cek cek-blob.py zip "$tujuan"; [ $? -eq 3 ] || return 0
    fi
    mv -f "$tujuan" "$tujuan.RUSAK"
    err "Zip ROM MASIH rusak setelah dikemas ulang dan TIDAK diunggah. Kirim screenshot ini (disk atau RAM server perlu dicek)"
    return 1
}

# Build satu varian: $1 = true (GApps) / false (vanilla), $2 = jumlah job
# Catat perubahan build/soong selagi build berjalan (server RBE menambalnya sementara, lalu dikembalikan).
# Hanya membaca. Isinya ditampilkan bila alat build gagal dikompilasi.
SOONG_CATAT="$HOME/soong-saat-build.txt"
pantau_soong() {
    local lama="" baru n=0
    : > "$SOONG_CATAT"
    while [ "$n" -lt 600 ]; do
        baru=$(GIT_OPTIONAL_LOCKS=0 git -C build/soong diff -- java android cc 2>/dev/null)
        if [ "$baru" != "$lama" ]; then
            { echo "== $(date '+%T')"; [ -n "$baru" ] && echo "$baru" || echo "(kembali seperti source resmi)"; } >> "$SOONG_CATAT"
            lama="$baru"
        fi
        n=$((n + 1)); sleep 0.5
    done
}
tampil_soong() {
    grep -qE 'build/soong/[^ ]+\.go:[0-9]+:[0-9]+: |^panic: |generating ninja file at out/soong' "$LOG" || return 0
    [ -s "$SOONG_CATAT" ] || return 0
    echo "------------------------------------------------------------"
    echo "Perubahan build/soong selama build (lengkapnya: $SOONG_CATAT):"
    grep -E '^(==|\(|[+-])' "$SOONG_CATAT" | cut -c1-140 | tail -n 45
}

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
    cek_sumber_vendor
    pantau_soong & local pantau=$!
    m bacon ${jobs:+-j"$jobs"} 2>&1 | tee "$LOG"
    rc=${PIPESTATUS[0]}
    # MIX OS: bagian tambahan yang gagal dibuild dilepas, lalu build dilanjutkan dari titik terakhir
    while [ "$rc" -ne 0 ] && declare -F mixos_cadangan >/dev/null && mixos_cadangan "$LOG"; do
        m bacon ${jobs:+-j"$jobs"} 2>&1 | tee "$LOG"
        rc=${PIPESTATUS[0]}
    done
    if [ "$rc" -eq 0 ]; then
        info "Cek keutuhan berkas vendor dan aplikasi hasil build"
        if buang_rusak; then
            err "Ada berkas yang rusak saat build. Sudah dibuang, build dilanjutkan sekali lagi (sebentar)"
            m bacon ${jobs:+-j"$jobs"} 2>&1 | tee "$LOG"
            rc=${PIPESTATUS[0]}
            if [ "$rc" -eq 0 ] && buang_rusak; then
                err "Berkas di atas MASIH rusak setelah dibuat ulang. JANGAN flash ROM ini, kirim screenshot ini (disk atau RAM server perlu dicek)"
            fi
        fi
    fi
    kill "$pantau" 2>/dev/null; wait "$pantau" 2>/dev/null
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
        tampil_soong
        echo "------------------------------------------------------------"
        echo "Setelah source ditambal, lanjutkan dengan: bash $SCRIPT build"
        exit 1
    fi

    local p="out/target/product/ingres" zip out
    # MIX OS menamai zipnya sendiri (MIXOS-<versi>-<tanggal>-ingres-GApps.zip); yang dipakai selalu yang terbaru
    zip=$(ls -t "$p"/lineage-24.0-*-ingres.zip ${MIXOS_DIR:+"$p"/MIXOS-*-ingres*.zip} 2>/dev/null | newest_zip)
    [ -n "$zip" ] || { err "Build selesai tapi zip tidak ditemukan"; exit 1; }
    out="$(basename "$zip")"
    [ -n "${MIXOS_DIR:-}" ] && out="$(mixos_zip "$out")"
    [ "$gms" = true ] && out="${out%.zip}-GApps.zip"
    [ "$gms" = true ] && cek_gapps "$p"
    clean_old_hasil
    salin_zip "$zip" "$out" || exit 1
    cp $p/boot.img $p/dtbo.img $p/vendor_boot.img $p/recovery.img "$HASIL_DIR"/ 2>/dev/null
    (cd "$HASIL_DIR" && sha256sum "$out" > "$out.sha256")
    ok "Selesai: $out"
}

# ------------------------------------------------------------- GoFile
gofile_put() {   # $1=file $2=folderId(opsional) $3=token(opsional) -> JSON
    # upload.gofile.io sering menjawab "Error selecting upload server"; kalau begitu
    # langsung ke server regional GoFile (Singapura, Hong Kong, Paris, Phoenix).
    # Server yang berhasil diingat dan dicoba lebih dulu, jadi server mati hanya ditunggu sekali.
    local args=(-sS --retry 1 --retry-delay 5 --connect-timeout 10 -F "file=@$1") h resp=""
    local ingat="${TMPDIR:-/tmp}/gofile-server-$(id -u)" dulu=""
    dulu=$(grep -xE 'upload(-[a-z]+-[a-z]+)?' "$ingat" 2>/dev/null)
    [ -n "$2" ] && args+=(-F "folderId=$2")
    [ -n "$3" ] && args+=(-H "Authorization: Bearer $3")
    for h in $dulu upload upload-ap-sgp upload-ap-hkg upload-eu-par upload-na-phx; do
        resp=$(curl "${args[@]}" "https://$h.gofile.io/uploadfile" 2>&1)
        case "$resp" in *'"status":"ok"'*) echo "$h" > "$ingat"; break ;; esac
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
    all)   logo_rom mulai; check_tools; sign_guard; do_sync; do_build ;;
    sync)  check_tools; do_sync ;;
    build) logo_rom mulai; check_tools; sign_guard; do_build ;;
    upload) do_upload ;;
    reset-ingres)
        cd "$SRC" 2>/dev/null || { err "Folder $SRC tidak ada"; exit 1; }
        for d in device/xiaomi/ingres device/xiaomi/sm8450-common hardware/xiaomi \
                 vendor/xiaomi/ingres vendor/xiaomi/sm8450-common \
                 kernel/xiaomi/sm8450 kernel/xiaomi/sm8450-modules kernel/xiaomi/sm8450-devicetrees; do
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
    *) err "Perintah tidak dikenal: $CMD (pakai: all | sync | build | upload | clean | status | bersih | reset-ingres)"; exit 1 ;;
esac
