#!/usr/bin/env bash
#
# Build AxionOS terbaru (branch lineage-23.2, Android 16 QPR2) untuk
# POCO F4 GT (ingres) - satu perintah.
#
#   bash build-axion.sh            # sync + build (otomatis jalan di byobu)
#   bash build-axion.sh sync       # hanya sync source
#   bash build-axion.sh build      # hanya build (lanjut dari build sebelumnya)
#   bash build-axion.sh status     # lihat progres build yang sedang jalan
#   bash build-axion.sh upload     # upload ulang isi ~/hasil-axion ke GoFile
#   bash build-axion.sh clean      # hapus hasil build lama (out/) lalu berhenti
#   bash build-axion.sh bersih ~/lunaris # hapus source ROM lain / folder lama
#   bash build-axion.sh reset-ingres     # hapus repo ingres/xiaomi lama lalu sync ulang
#
# Pengaturan (opsional, isi sebelum perintah, contoh: GAPPS=0 bash build-axion.sh):
#   SRC=~/axion        folder source
#   JOBS=<angka>       jumlah job build (default: tanpa batas, semua core)
#   VARIANT=user       user (rilis, default) / userdebug / eng
#   GAPPS=gms          GApps lengkap (default)
#   GAPPS=pico         GApps minimal / GAPPS=core  GApps inti / GAPPS=0  vanilla
#   DECRYPT=0          /data terenkripsi seperti biasa (default: decrypt)
#   DV_TMAX=800        batas terang Dolby Vision (nit) layar F4 GT (0 = setelan asli Sony)
#   SIGN=0             kunci acak AxionOS lama (default: kunci kingD2N yang sama dgn LineageOS, ~/.ingres-keys)
#   SIGN_NEW=1         sengaja kunci tanda tangan baru (penjaga kunci; pengguna wajib clean flash)
#   AOD_FADE_MS=500    lama AOD memudar sebelum layar mati, ms (0 = tanpa, perilaku asli)
#   GBOARD_STOCK=1    Gboard bawaan GApps (default: Gboard ingres = Gboard Patches + setelan bawaan)
#   DAX_STOCK=1       tuning Dolby Atmos bawaan (default: tuning speaker POCO F4 GT)
#   GOFILE=0           jangan upload hasil ke GoFile (default: upload otomatis)
#   GOFILE_TOKEN=xxx   token akun GoFile (opsional)

set -uo pipefail

ROM=axion
ROM_NAME="AxionOS (lineage-23.2)"
ROM_MANIFEST="https://github.com/AxionAOSP/android"; ROM_BRANCH="lineage-23.2"
SRC="${SRC:-$HOME/axion}"
VARIANT="${VARIANT:-user}"
SESSION="axion"
LOG="$HOME/build-axion.log"
MANIFEST_URL="https://raw.githubusercontent.com/kingD2N/android_device_xiaomi_ingres-old/axion-23.2/local_manifests/axion.xml"
HASIL_DIR="$HOME/hasil-axion"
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
    for d in "$HOME/los24" "$HOME/hasil-los24" "$HOME/build.log" \
             "$HOME/lunaris" "$HOME/hasil-lunaris" "$HOME/build-lunaris.log" \
             "$HOME/axion-sisa-lama" "$HOME/.ccache" "$@"; do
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
    echo "Simpan dulu zip ROM lama (mis. ~/hasil-los24, ~/hasil-lunaris) lewat SFTP kalau masih perlu."
    read -r -p "Ketik YA lalu Enter untuk menghapus: " jawab
    [ "$jawab" = "YA" ] || { info "Batal, tidak ada yang dihapus."; exit 0; }
    for s in los24 aospa lunaris axion; do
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
    envs="SRC='$SRC' VARIANT='$VARIANT' DAX_STOCK='${DAX_STOCK:-0}' GBOARD_STOCK='${GBOARD_STOCK:-0}' GAPPS='${GAPPS:-gms}' DECRYPT='${DECRYPT:-1}' AOD_FADE_MS='${AOD_FADE_MS:-500}' SIGN='${SIGN:-1}' SIGN_NEW='${SIGN_NEW:-0}' KEYS_DIR='${KEYS_DIR:-}' DV_TMAX='${DV_TMAX:-800}' GOFILE='${GOFILE:-1}' GOFILE_TOKEN='${GOFILE_TOKEN:-}' JOBS='${JOBS:-}'"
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
    local known d bak="$HOME/axion-sisa-lama"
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
    local known d bak="$HOME/axion-sisa-lama"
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

# Gestur geser ke atas di recents -> buka aplikasi sebagai gelembung (app bubble), seperti
# Pixel Launcher Enhanced. Launcher3 bawaan AxionOS tetap dipakai (hanya ditambal). Aktifkan di
# Pengaturan Launcher > Overview > "Swipe up for app bubble" (jarak geser bisa diatur).
L3_DIR=packages/apps/Launcher3
L3_PATCH="$SRC/device/xiaomi/ingres/patches/launcher3/0001-recents-freeform-gesture.patch"
# Kembalikan berkas yang disentuh sebuah tambalan ke kondisi repo (dipakai kalau versi
# tambalan lama sudah terpasang dan tidak bisa di-reverse lagi dengan tambalan baru).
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
    if ! git -C "$L3_DIR" apply --check -R "$L3_PATCH" 2>/dev/null; then   # belum terpasang
        if ! git -C "$L3_DIR" apply "$L3_PATCH" 2>/dev/null; then
            # mungkin versi tambalan lama masih terpasang: bersihkan lalu pasang ulang
            reset_patch_files "$L3_DIR" "$L3_PATCH"
        fi
        if git -C "$L3_DIR" apply --check -R "$L3_PATCH" 2>/dev/null || git -C "$L3_DIR" apply "$L3_PATCH"; then
            info "Tambalan: Launcher3 geser ke atas -> gelembung aplikasi"
        else
            err "Tambalan Launcher3 gelembung tidak cocok lagi (Launcher3 AxionOS berubah), dilewati"
        fi
    fi
    # GApps yang membawa Pixel Launcher akan menimpa Launcher3 dan gestur ini tidak jalan
    if [ -d vendor/gms ] && grep -rqs 'NexusLauncher' vendor/gms --include=*.mk 2>/dev/null; then
        info "Catatan: vendor/gms memuat Pixel Launcher (NexusLauncher), gestur gelembung hanya jalan di Launcher3"
    fi
}

# Package Installer Style: tampilan pemasangan aplikasi ala Lunaris (dialog / bottom sheet,
# Compose Material3 Expressive; port dari Lunaris-AOSP/frameworks_base 16.2). Blurnya memakai
# ax_blur asli AxionOS (axion_sdk). Gaya bisa diganti tanpa build ulang:
#   settings put secure package_installer_style 2   (0 = AOSP, 1 = dialog, 2 = bottom sheet)
# Kalau GApps membawa GooglePackageInstaller (APK prebuilt), APK itu menimpa PackageInstaller
# dan harus dibuang dari vendor/gms. GOOGLE_INSTALLER=1 = tetap pakai pemasang Google.
PI_PATCH="$SRC/device/xiaomi/ingres/patches/frameworks_base/0001-PackageInstaller-Lunaris-expressive-UI.patch"
fix_package_installer() {
    [ -f "$PI_PATCH" ] && [ -d frameworks/base/packages/PackageInstaller ] || return 0
    if git -C frameworks/base apply --check -R "$PI_PATCH" 2>/dev/null; then   # sudah terpasang
        drop_google_installer
        return 0
    fi
    if git -C frameworks/base apply "$PI_PATCH"; then
        info "Tambalan: PackageInstaller tampilan Lunaris"
    else
        err "Tambalan PackageInstaller Lunaris tidak cocok lagi (frameworks/base AxionOS berubah), dilewati"
        return 0
    fi
    drop_google_installer
}
drop_google_installer() {
    [ "${GOOGLE_INSTALLER:-0}" = 1 ] && return 0
    [ -d vendor/gms ] || return 0
    local f changed=0
    while IFS= read -r f; do
        if grep -q '^[[:space:]]*GooglePackageInstaller[[:space:]]*\\$' "$f"; then
            sed -i '/^[[:space:]]*GooglePackageInstaller[[:space:]]*\\$/d' "$f"
            changed=1
        fi
        grep -q '^[[:space:]]*GooglePackageInstaller[[:space:]]*$' "$f" \
            && err "GooglePackageInstaller di $f tanpa backslash: tidak dibuang otomatis"
    done < <(find vendor/gms -maxdepth 3 -name '*.mk' 2>/dev/null)
    [ $changed = 1 ] && info "Tambalan: GooglePackageInstaller dibuang, GApps pakai PackageInstaller Lunaris"
    return 0
}

# FPS per aplikasi (seperti RROS/Lunaris): Pengaturan > Tampilan > "Refresh rate per aplikasi".
# Framework (RefreshRatePolicy + PerAppRefreshRateStore) membaca Settings.System per_app_refresh_rate
# ("paket=rate,paket=rate"); app Settings menyediakan layar pemilihannya. Rate yang dipilih
# diabaikan untuk aplikasi kamera (rentang kamera Android 16 tidak diubah).
FW_PERAPP_PATCH="$SRC/device/xiaomi/ingres/patches/frameworks_base/0002-per-app-refresh-rate.patch"
SET_PERAPP_PATCH="$SRC/device/xiaomi/ingres/patches/settings/0001-per-app-refresh-rate.patch"
apply_tree_patch() {
    local dir="$1" patch="$2" marker="$3" name="$4"
    [ -f "$patch" ] && [ -f "$dir/$marker" ] || return 0
    git -C "$dir" apply --check -R "$patch" 2>/dev/null && return 0   # sudah terpasang
    if ! git -C "$dir" apply "$patch" 2>/dev/null; then
        reset_patch_files "$dir" "$patch"
        git -C "$dir" apply "$patch" 2>/dev/null || {
            err "Tambalan $name tidak cocok lagi (source AxionOS berubah), dilewati"
            return 0
        }
    fi
    info "Tambalan: $name"
}
# AOD memudar halus sebelum layar mati (gaya HyperOS), mis. saat batas waktu AOD habis.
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
# Mesin audio spasial tetap aktif selama Audio spasial menyala. Spatializer AOSP mematikan mesin
# efek setiap kali tidak ada track aktif, lalu menyalakannya lagi saat track baru mulai. Saat ganti
# lagu, pemutar menghentikan lagu lama sebelum memulai yang baru, jadi mesin Dolby mati-nyala dan
# memulai ulang dengan senyap ±2 detik lalu fade-in (terdengar seperti kaset rusak). Tanpa track
# aktif, thread tetap masuk standby seperti biasa, jadi tidak ada beban tambahan.
SPAT_ENGINE=frameworks/av/services/audiopolicy/service/Spatializer.cpp
unpatch_spatializer_engine() {
    git -C frameworks/av checkout -q -- "${SPAT_ENGINE#frameworks/av/}" 2>/dev/null || true
}
fix_spatializer_engine() {
    [ -f "$SPAT_ENGINE" ] || return 0   # source belum disinkron
    unpatch_spatializer_engine
    local out
    if out=$(python3 - "$SPAT_ENGINE" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
old = "        if (mLevel != Spatialization::Level::NONE && mActiveTracksMasks.size() > 0) {\n"
new = ("        // ingres: mesin tidak dimatikan saat sesaat tidak ada track aktif (ganti lagu);\n"
       "        // mesin Dolby yang dinyalakan ulang senyap ±2 detik lalu fade-in.\n"
       "        if (mLevel != Spatialization::Level::NONE) {\n")
if s.count(old) != 1 or "void Spatializer::checkEngineState_l()" not in s:
    sys.exit("checkEngineState_l tidak cocok")
s = s.replace(old, new)
# Ganti lagu: dengan mesin selalu aktif, LEVEL dan pose kepala yang dikirim ulang tiap track
# berubah selalu sama. Tiap kiriman membuat Dolby menerapkan ulang ±30 parameter spasial (dua kali
# per next), terdengar seperti kaset rusak. Kirim ulang hanya bila kebutuhan head tracking berubah.
told = ("        mActiveTracksMasks = activeTracksMasks;\n"
        "        checkEngineState_l();\n"
        "        checkSensorsState_l();\n"
        "    }\n")
tnew = ("        // ingres: mesin tidak bergantung jumlah track; parameter efek dikirim ulang hanya bila\n"
        "        // kebutuhan head tracking berubah (Dolby menerapkan ulang semua parameter tiap kiriman).\n"
        "        const bool headTrackingBefore = shouldUseHeadTracking_l();\n"
        "        mActiveTracksMasks = activeTracksMasks;\n"
        "        if (shouldUseHeadTracking_l() != headTrackingBefore) {\n"
        "            checkEngineState_l();\n"
        "            checkSensorsState_l();\n"
        "        }\n"
        "    }\n")
i = s.find("void Spatializer::updateActiveTracks(")
if i >= 0 and s.count(told) == 1 and s.find(told) > i and "bool Spatializer::shouldUseHeadTracking_l()" in s:
    s = s.replace(told, tnew)
    print("ingres-tracks")
open(p, "w").write(s)
PY
    )
    then
        info "Tambalan: audio spasial tanpa jeda saat ganti lagu (mesin spasial tetap aktif)"
        case "$out" in
            *ingres-tracks*) info "Tambalan: next lagu tanpa mengirim ulang parameter audio spasial ke Dolby" ;;
            *) err "Audio spasial: updateActiveTracks berubah, tambalan next lagu dilewati (ROM tetap bisa di-build)" ;;
        esac
    else
        unpatch_spatializer_engine
        err "Audio spasial: Spatializer.cpp berubah, tambalan ganti lagu dilewati (ROM tetap bisa di-build)"
    fi
    return 0
}
# Efek Dolby global (DAP, sesi 0) tidak dipindah-pindah saat ganti lagu. Saat lagu lama berhenti
# dan lagu baru belum mulai, tidak ada output musik yang aktif; AudioPolicy lalu memindahkan efek
# musik global dari output audio spasial ke output utama, dan langsung kembali saat lagu baru
# mulai. Setiap pindah, Dolby mematikan, mengatur ulang (stereo/speaker <-> 7.1.4/BT), dan
# menyalakan efek dengan crossfade, terdengar seperti kaset rusak 1-2 detik (log: moveEffectChain_ll
# sesi 0 bolak-balik dalam ±130 ms). Tanpa musik aktif, efek kini tetap di output terakhir selama
# output itu masih terbuka; begitu musik mulai, pemilihan output tetap seperti AOSP.
APM_FX=frameworks/av/services/audiopolicy/managerdefault/AudioPolicyManager.cpp
unpatch_music_effect_output() {
    git -C frameworks/av checkout -q -- "${APM_FX#frameworks/av/}" 2>/dev/null || true
}
fix_music_effect_output() {
    [ -f "$APM_FX" ] || return 0   # source belum disinkron
    unpatch_music_effect_output
    if python3 - "$APM_FX" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
i = s.find("audio_io_handle_t AudioPolicyManager::selectOutputForMusicEffects()")
old = ("    while (output == AUDIO_IO_HANDLE_NONE) {\n"
       "        audio_io_handle_t outputOffloaded = AUDIO_IO_HANDLE_NONE;\n")
new = ("    while (output == AUDIO_IO_HANDLE_NONE) {\n"
       "        // ingres: tanpa musik aktif (mis. jeda ganti lagu) efek musik global tetap di output\n"
       "        // terakhir selama masih terbuka; efek Dolby yang dipindah bolak-balik ber-crossfade.\n"
       "        if (!activeOnly && mMusicEffectOutput != AUDIO_IO_HANDLE_NONE\n"
       "                && mOutputs.indexOfKey(mMusicEffectOutput) >= 0) {\n"
       "            output = mMusicEffectOutput;\n"
       "            break;\n"
       "        }\n"
       "        audio_io_handle_t outputOffloaded = AUDIO_IO_HANDLE_NONE;\n")
if i < 0 or s.count(old) != 1 or s.find(old) < i:
    sys.exit("selectOutputForMusicEffects tidak cocok")
open(p, "w").write(s.replace(old, new))
PY
    then
        info "Tambalan: efek Dolby tidak berpindah output saat ganti lagu (tanpa crossfade)"
    else
        unpatch_music_effect_output
        err "Efek musik global: AudioPolicyManager.cpp berubah, tambalan ganti lagu dilewati (ROM tetap bisa di-build)"
    fi
    return 0
}
# Track baru di audio spasial tanpa jeda di thread mixer. Mixer audio spasial 7.1.4, lagu stereo
# perlu di-upmix. AudioMixer mencoba efek Downmix dua kali (float lalu int16) di thread mixer;
# efek itu hanya bisa keluaran stereo jadi selalu gagal ("Downmix_Configure error: invalid
# config"), baru jatuh ke ChannelMix. Tiap percobaan membuat efek lewat HAL (±13 ms), jadi thread
# mixer audio spasial macet ±25 ms tepat saat lagu baru mulai, di atas proses Dolby. Mixer
# non-stereo kini langsung memakai ChannelMix (hasil suara sama). Mixer stereo tetap seperti AOSP.
AMIX=frameworks/av/media/libaudioprocessing/AudioMixer.cpp
unpatch_spatial_upmix() {
    git -C frameworks/av checkout -q -- "${AMIX#frameworks/av/}" 2>/dev/null || true
}
fix_spatial_upmix() {
    [ -f "$AMIX" ] || return 0   # source belum disinkron
    unpatch_spatial_upmix
    if python3 - "$AMIX" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
old = ("    // DownmixerBufferProvider is only used for position masks.\n"
       "    if (audio_channel_mask_get_representation(channelMask)\n"
       "                == AUDIO_CHANNEL_REPRESENTATION_POSITION\n"
       "            && DownmixerBufferProvider::isMultichannelCapable()) {\n")
new = ("    // DownmixerBufferProvider is only used for position masks.\n"
       "    // ingres: efek Downmix hanya keluaran stereo; di mixer non-stereo (audio spasial 7.1.4)\n"
       "    // selalu gagal setelah dua kali membuat efek di thread mixer. Langsung ke ChannelMix.\n"
       "    if (audio_channel_mask_get_representation(channelMask)\n"
       "                == AUDIO_CHANNEL_REPRESENTATION_POSITION\n"
       "            && mMixerChannelMask == AUDIO_CHANNEL_OUT_STEREO\n"
       "            && DownmixerBufferProvider::isMultichannelCapable()) {\n")
if s.count(old) != 1 or "ChannelMixBufferProvider" not in s:
    sys.exit("prepareForDownmix tidak cocok")
open(p, "w").write(s.replace(old, new))
PY
    then
        info "Tambalan: lagu baru di audio spasial langsung ChannelMix (thread mixer tidak macet)"
    else
        unpatch_spatial_upmix
        err "Upmix audio spasial: AudioMixer.cpp berubah, tambalan dilewati (ROM tetap bisa di-build)"
    fi
    return 0
}

fix_per_app_refresh_rate() {
    apply_tree_patch frameworks/base "$FW_PERAPP_PATCH" \
        services/core/java/com/android/server/wm/RefreshRatePolicy.java \
        "refresh rate per aplikasi (framework)"
    apply_tree_patch packages/apps/Settings "$SET_PERAPP_PATCH" \
        res/xml/display_settings.xml "refresh rate per aplikasi (Settings)"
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

unpatch_source() {
    unpatch_status_bar_rows
    unpatch_per_app_dpi
    unpatch_bubbles
    unpatch_dax
    unpatch_spatial_audio
    unpatch_spatializer_engine
    unpatch_music_effect_output
    unpatch_spatial_upmix
    unpatch_gboard
    unpatch_dv_cfg
    if [ -f "$PI_PATCH" ] && git -C frameworks/base apply --check -R "$PI_PATCH" 2>/dev/null; then
        git -C frameworks/base apply -R "$PI_PATCH" || true
    fi
    git -C vendor/gms checkout -q -- '*.mk' 2>/dev/null || true
    if [ -f "$FW_PERAPP_PATCH" ] && git -C frameworks/base apply --check -R "$FW_PERAPP_PATCH" 2>/dev/null; then
        git -C frameworks/base apply -R "$FW_PERAPP_PATCH" || true
    fi
    if [ -f "$SET_PERAPP_PATCH" ] && git -C packages/apps/Settings apply --check -R "$SET_PERAPP_PATCH" 2>/dev/null; then
        git -C packages/apps/Settings apply -R "$SET_PERAPP_PATCH" || true
    fi
    if [ -f "$L3_PATCH" ] && [ -d "$L3_DIR/.git" -o -f "$L3_DIR/.git" ]; then
        if git -C "$L3_DIR" apply --check -R "$L3_PATCH" 2>/dev/null; then
            git -C "$L3_DIR" apply -R "$L3_PATCH" || true
        else
            reset_patch_files "$L3_DIR" "$L3_PATCH"   # versi tambalan lama
        fi
    fi
    git -C hardware/qcom-caf/sm8450/display checkout -q -- composer/hwc_display.cpp 2>/dev/null || true
    git -C vendor/xiaomi/gamekey checkout -q -- third_party/rust 2>/dev/null || true
    unpatch_aod_fade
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
        err "Gboard ingres: rilis gboard-ingres tidak bisa dibaca, pakai Gboard bawaan GApps"
        unpatch_gboard
        return 0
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

patch_source() {
    fix_dv_cfg
    fix_dolby_vision
    fix_gamekey
    fix_launcher3_bubble
    fix_package_installer
    fix_per_app_refresh_rate
    fix_aod_fade
    fix_gboard
    fix_dax
    fix_spatial_audio
    fix_spatializer_engine
    fix_music_effect_output
    fix_spatial_upmix
    fix_status_bar_rows
    fix_per_app_dpi
    fix_bubbles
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
        [ -e "$f" ] && [ "$(basename "$f")" != axion.xml ] && mv -f "$f" "$f.bak" && info "Menyingkirkan $(basename "$f")"
    done
    curl -fsSL -o .repo/local_manifests/axion.xml "$MANIFEST_URL" || { err "Gagal unduh local manifest"; exit 1; }

    # sisa percobaan lama: folder ingres/xiaomi yang bukan hasil repo ini bikin
    # "unsupported checkout state" dan Android.bp lama (vendor common salah versi)
    reset_project() {
        local rel="${1#"$SRC"/}"; rel="${rel%/.git}"; rel="${rel%/}"
        case "$rel" in ""|/*|*..*) return ;; esac
        info "Menghapus checkout lama: $rel"
        rm -rf "${SRC:?}/$rel" "${SRC:?}/.repo/projects/$rel.git"
    }

    unpatch_source
    local n rc synced=0 cfail d slog="$HOME/sync-axion.log"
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
        || ! [ -f kernel/xiaomi/sm8450/arch/arm64/configs/vendor/ingres_GKI.config ]; then
        info "Mengulang sync repo ingres yang belum lengkap"
        repo sync -c --force-sync device/xiaomi/ingres vendor/xiaomi/ingres kernel/xiaomi/sm8450 || true
    fi
    restore_leftovers
    move_leftovers
    patch_source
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

# ----------------------------------------------------------------- build
# --------------------------------------------- tanda tangan kingD2N
# AxionOS ditandatangani kunci pribadi yang SAMA dengan LineageOS 24 (~/.ingres-keys), disimpan
# di luar source supaya tidak hilang saat sync ulang dan tidak pernah masuk GitHub.
# Kunci yang belum ada (mis. verifiedboot khusus AxionOS) dibuat sekali di folder yang sama.
# SIGN=0 = cara lama: kunci acak AxionOS (gk -s) di dalam source.
KEYS_DIR="${KEYS_DIR:-$HOME/.ingres-keys}"
AX_KEY_NAMES="releasekey platform shared media networkstack sdk_sandbox bluetooth nfc verity testkey cyngn-app testcert verifiedboot"
KEY_SUBJECT="/C=ID/ST=Indonesia/L=Indonesia/O=kingD2N/OU=kingD2N/CN=kingD2N"
use_ingres_keys() {
    local k made=0 top="$PWD" priv="$PWD/vendor/lineage-priv/keys"
    mkdir -p "$KEYS_DIR" && chmod 700 "$KEYS_DIR"
    for k in $AX_KEY_NAMES; do
        [ -s "$KEYS_DIR/$k.pk8" ] && [ -s "$KEYS_DIR/$k.x509.pem" ] && continue
        rm -f "$KEYS_DIR/$k.pk8" "$KEYS_DIR/$k.x509.pem"
        # make_key menolak path bertitik (".ingres-keys"): jalankan dari dalam folder kunci
        (cd "$KEYS_DIR" && echo | "$top/development/tools/make_key" "$k" "$KEY_SUBJECT") >/dev/null 2>&1
        [ -s "$KEYS_DIR/$k.pk8" ] && [ -s "$KEYS_DIR/$k.x509.pem" ] \
            || { err "Gagal membuat kunci $k di $KEYS_DIR"; exit 1; }
        made=$((made+1))
    done
    chmod 600 "$KEYS_DIR"/* 2>/dev/null
    rm -rf "$priv" && mkdir -p "$priv"
    for k in $AX_KEY_NAMES; do
        cp -f "$KEYS_DIR/$k.pk8" "$KEYS_DIR/$k.x509.pem" "$priv/"
    done
    {
        echo 'PRODUCT_DEFAULT_DEV_CERTIFICATE := vendor/lineage-priv/keys/releasekey'
        echo 'PRODUCT_MAINLINE_SEPOLICY_DEV_CERTIFICATES := $(dir $(PRODUCT_DEFAULT_DEV_CERTIFICATE))'
        echo 'PRODUCT_MAINLINE_BLUETOOTH_SEPOLICY_DEV_CERTIFICATES := $(dir $(PRODUCT_DEFAULT_DEV_CERTIFICATE))'
    } > "$priv/keys.mk"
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
        info "Tanda tangan kingD2N: $made kunci baru dibuat di $KEYS_DIR (backup ulang folder ini!)"
    else
        info "Tanda tangan kingD2N: pakai kunci LineageOS dari $KEYS_DIR"
    fi
}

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
    fix_kernel_headers
    info "Varian build: $VARIANT"
    set +u   # envsetup.sh / lunch memakai variabel yang belum diisi
    local start rc
    start=$(date +%s)
    info "ROM: $ROM_NAME"
    local gms
    case "${GAPPS:-gms}" in
        0|va|vanilla) gms=va;   info "Build vanilla (tanpa GApps)" ;;
        pico)         gms=pico; info "Build dengan GApps pico (minimal)" ;;
        core)         gms=core; info "Build dengan GApps core" ;;
        *)            gms=gms;  info "Build dengan GApps lengkap" ;;
    esac
    if [ "${DECRYPT:-1}" = 0 ]; then export TARGET_DECRYPTED_DATA=false; info "/data terenkripsi"; else export TARGET_DECRYPTED_DATA=true; info "/data tanpa enkripsi (decrypt)"; fi
    # shellcheck disable=SC1091
    source build/envsetup.sh >/dev/null
    # kunci tanda tangan sendiri (sekali saja; simpan, jangan dibuat ulang tiap build)
    # gk membaca ANDROID_KEY_PATH; kalau kosong, kunci ditulis ke "/nfc.pk8" dst (Permission denied).
    # Hanya diisi kalau belum ada (variabel server tidak ditimpa).
    export ANDROID_KEY_PATH="${ANDROID_KEY_PATH:-$PWD/vendor/lineage-priv/keys}"
    if [ "${SIGN:-1}" != 0 ]; then
        use_ingres_keys
    elif [ ! -f "$ANDROID_KEY_PATH/releasekey.pk8" ]; then
        info "Membuat kunci tanda tangan (gk -s) di $ANDROID_KEY_PATH"
        mkdir -p "$ANDROID_KEY_PATH"
        gk -s >/dev/null || { err "gk -s gagal membuat kunci"; exit 1; }
        [ -f "$ANDROID_KEY_PATH/releasekey.pk8" ] || { err "kunci tanda tangan tidak terbentuk di $ANDROID_KEY_PATH"; exit 1; }
    fi
    # axion = lunch versi AxionOS (mengatur WITH_GMS & varian GApps)
    axion ingres "$VARIANT" "$gms"
    [ "$TARGET_PRODUCT" = lineage_ingres ] || { err "axion ingres $VARIANT $gms gagal (cek local manifest / sync)"; exit 1; }
    # langsung m bacon (perintah 'ax' selalu installclean dulu = build ulang lebih lama)
    m bacon ${jobs:+-j"$jobs"} 2>&1 | tee "$LOG"
    rc=${PIPESTATUS[0]}
    echo "Durasi: $(( ($(date +%s) - start) / 60 )) menit"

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
        echo "Setelah source ditambal, lanjutkan dengan: bash $SCRIPT"
        exit 1
    fi

    local p="out/target/product/ingres" zip
    zip=$(ls -t "$p"/axion-*.zip 2>/dev/null | newest_zip)
    [ -n "$zip" ] || { err "Build selesai tapi zip tidak ditemukan"; exit 1; }
    mkdir -p "$HASIL_DIR"
    clean_old_hasil
    cp "$zip" $p/boot.img $p/dtbo.img $p/vendor_boot.img $p/recovery.img "$HASIL_DIR"/ 2>/dev/null
    (cd "$HASIL_DIR" && sha256sum "$(basename "$zip")" > "$(basename "$zip").sha256")
    ok "BUILD BERHASIL"
    ls -lh "$HASIL_DIR"
    if [ "${GOFILE:-1}" != 0 ]; then
        do_upload || echo "Upload GoFile gagal. Ulangi dengan: bash $SCRIPT upload"
    else
        echo "Ambil file di folder $HASIL_DIR lewat SFTP Termius."
    fi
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
