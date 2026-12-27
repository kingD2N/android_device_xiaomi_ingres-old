#!/usr/bin/env bash
#
# Build Evolution X 12.4 (cnb, Android 17) untuk POCO F4 GT (ingres) - satu perintah.
#
#   bash build-evox.sh            # sync + build (otomatis jalan di byobu)
#   bash build-evox.sh sync       # hanya sync source (sisa percobaan kernel 6.6 ikut dibersihkan)
#   bash build-evox.sh build      # hanya build (lanjut dari build sebelumnya)
#   bash build-evox.sh status     # lihat progres build yang sedang jalan
#   (kernel hasil build dicek otomatis di akhir build; cek manual: menu server pilihan v)
#   bash build-evox.sh upload     # upload ulang isi ~/hasil-evox ke GoFile
#   bash build-evox.sh clean      # hapus hasil build lama (out/) lalu berhenti
#   bash build-evox.sh bersih ~/aospa   # hapus source ROM lain / folder lama
#   bash build-evox.sh reset-ingres     # hapus repo ingres/xiaomi lama lalu sync ulang
#
# Hanya satu build/sync yang boleh jalan. Kalau masih ada yang berjalan, perintah
# baru langsung ditolak sebelum source disentuh (lihat progres: status).
#
# Pengaturan (opsional, isi sebelum perintah, contoh: GAPPS=0 bash build-evox.sh):
#   SRC=~/evox         folder source
#   JOBS=<angka>       jumlah job build (default: tanpa batas, semua core)
#   VARIANT=user       user (rilis, default) / userdebug / eng
#   GAPPS=1            build dengan GApps (default)
#   GAPPS=0            build vanilla tanpa GApps
#   GAPPS=both         build dua-duanya berurutan (GApps lalu vanilla)
#   PIXEL_LAUNCHER=1   build GApps tetap pakai Pixel Launcher (default: Launcher3,
#                      supaya fitur geser ke atas -> gelembung aplikasi ikut)
#   RECENTS_SCREENSHOT=1  tombol Screenshot asli di Recents (default: diganti "Hapus semua";
#                      screenshot tetap ada di menu ikon aplikasi di atas kartu)
#   DECRYPT=0          /data terenkripsi seperti biasa (default: decrypt)
#   DV_TMAX=800        batas terang Dolby Vision (nit) layar F4 GT (0 = setelan asli Sony)
#   AOD_FADE_MS=500    lama AOD memudar sebelum layar mati, ms (0 = tanpa, perilaku asli)
#   GAMESPACE=1        tetap pasang Game Space bawaan EvoX (default: dibuang, mode game
#                      diurus Ingres Parts)
#   GAME_DASHBOARD=1   build GApps tetap memasang Game Dashboard Google (ikon stik di game;
#                      default: dibuang)
#   INSTALLER_BLUR=0   pemasang aplikasi (tampilan Lunaris) tanpa blur di belakang dialog
#   GLIMPSE=0          build GApps tanpa Glimpse (default: galeri EvoX Glimpse dipasang di
#                      samping Google Photos)
#   GBOARD_STOCK=1     build GApps pakai Gboard bawaan GMS (default: Gboard ingres = Gboard Patches
#                      + setelan bawaan kingD2N, dari rilis gboard-ingres di kingD2N/APK; Play Store
#                      tidak bisa menimpanya diam-diam, update manual perlu konfirmasi)
#   SIGN=0             kunci bawaan ROM (default: tanda tangan kingD2N = kunci LineageOS, ~/.ingres-keys)
#   SIGN_NEW=1         sengaja kunci tanda tangan baru (penjaga kunci; pengguna wajib clean flash)
#   KERNEL_LTS=1       PERCOBAAN: pakai branch kernel lineageOS-24-A17-LTS untuk menguji
#                      pembaruan LTS berikutnya sebelum digabung ke lineage-24.0-a17. Kernel
#                      bawaan (lineage-24.0-a17) sudah Linux 5.10.276 (rilis final 5.10), jadi build biasa tidak
#                      memerlukan opsi ini. Berlaku saat sync (perintah 1/4); zip diberi akhiran
#                      -KernelLTS-test. Sync berikutnya tanpa KERNEL_LTS=1 kembali ke kernel bawaan.
#   KERNEL66=1         kernel Linux 6.6 kingD2N (kernel, devicetree, modul vendor; kleaf) dibuild
#                      di dalam source ROM. Berlaku saat sync (perintah 1/4): device ingres branch
#                      evox-cnb-6.6, common lineage-24.0-6.6, kernel di kernel/platform/kernel-6.6
#                      (+~15 GB). Zip diberi akhiran -Kernel66-test. Sync berikutnya tanpa
#                      KERNEL66=1 kembali ke kernel 5.10 dan sisa 6.6 dihapus.
#   GPU_DRIVER=1       kernel 6.6, PERCOBAAN: ganti driver GPU ke Adreno V@0800.77. Bawaan build
#                      ini driver vendor V@0800.70 (V@0800.77 tidak stabil di ROM, dicabut 11/12/2026)
#   DAX_STOCK=1       tuning Dolby Atmos bawaan (default: tuning speaker POCO F4 GT)
#   KLIK_DOBEL=1       tanpa perbaikan ketukan daftar yang dihitung dua kali (default: diperbaiki)
#   DEVICE_LOCK=1      tetap menyertakan DeviceLockController (default: tidak ikut ROM, dulu terus berhenti)
#   CEK_DEX=0          tanpa cek keutuhan kode aplikasi hasil build (default: yang rusak dibuat ulang)
#   GOFILE=0           jangan upload hasil ke GoFile (default: upload otomatis)
#   GOFILE_TOKEN=xxx   token akun GoFile (opsional)

set -uo pipefail

ROM=evox
ROM_NAME="Evolution X 12.4"
ROM_MANIFEST="https://github.com/Evolution-X/manifest"; ROM_BRANCH="cnb"
SRC="${SRC:-$HOME/evox}"
VARIANT="${VARIANT:-user}"
SESSION="evox"
LOG="$HOME/build-evox.log"
MANIFEST_URL="https://raw.githubusercontent.com/kingD2N/android_device_xiaomi_ingres-old/evox-cnb/local_manifests/evox.xml"
HASIL_DIR="$HOME/hasil-evox"
KCEK_URL="https://raw.githubusercontent.com/kingD2N/Device_ingres_aospa/main/termius/cek-kernel.sh"
DEXCEK_URL="https://raw.githubusercontent.com/kingD2N/Device_ingres_aospa/main/termius/cek-dex.py"
KERNEL_PATH="kernel/xiaomi/sm8450"
KERNEL_LTS_BRANCH="lineageOS-24-A17-LTS"   # percobaan LTS berikutnya (KERNEL_LTS=1)
KERNEL_LTS_OLD="lineage-24.0-a17-lts"      # nama lama branch yang sama (sync sebelum 29/11/2026)
# kernel 6.6 kingD2N (KERNEL66=1): local manifest dari branch evox-cnb-6.6
MANIFEST66_URL="https://raw.githubusercontent.com/kingD2N/android_device_xiaomi_ingres-old/evox-cnb-6.6/local_manifests/evox.xml"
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
    for d in "$HOME/los24" "$HOME/lunaris" "$HOME/hasil-lunaris" "$HOME/build-lunaris.log" "$HOME/lunaris-sisa-lama" \
             "$HOME/uwu" "$HOME/infinity" "$HOME/ascp" "$HOME/aospa" "$HOME/axion" "$HOME/penguin" \
             "$HOME/.ccache" "$@"; do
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
    for s in los24 aospa lunaris uwu infinity ascp evox; do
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

# ------------------------------------- satu build/sync per source, tidak boleh dobel
# Menu kedua yang dijalankan saat build pertama masih jalan sempat mengembalikan
# source ke versi asli (unpatch + repo sync) tepat ketika build pertama membaca
# konfigurasi -> tambalan (Game Space / Game Dashboard dibuang) tidak ikut ke ROM.
# Cek sesi byobu di bawah tidak menolong kalau menu dibuka dari dalam byobu, jadi
# pengecekan ini dilakukan sebelum source atau out/ disentuh.
PIDFILE="$HOME/.build-$ROM.pid"

busy_reason() {   # cetak alasan & return 0 kalau ada build/sync lain yang masih jalan
    local pid
    pid=$(cat "$PIDFILE" 2>/dev/null)
    if [ -n "$pid" ] && [ "$pid" != "$$" ] && kill -0 "$pid" 2>/dev/null \
        && grep -qa "build-$ROM\.sh" "/proc/$pid/cmdline" 2>/dev/null; then
        echo "build-$ROM.sh masih berjalan (PID $pid)"
        return 0
    fi
    # build Android yang dimulai dengan cara lain tetap memegang out/.lock (flock Soong)
    if [ -e "$SRC/out/.lock" ] && command -v flock >/dev/null 2>&1 \
        && ! flock -n "$SRC/out/.lock" true 2>/dev/null; then
        echo "build Android masih berjalan (out/.lock sedang dipakai)"
        return 0
    fi
    return 1
}

ensure_idle() {
    local why
    why=$(busy_reason) || return 0
    err "Dibatalkan: $why."
    echo "   Source tidak disentuh, build yang sedang jalan tetap aman."
    echo "   Lihat progres: menu perintah 3 (atau: bash $SCRIPT status)"
    echo "   Jalankan lagi setelah build itu selesai."
    exit 1
}

claim_source() {
    ensure_idle
    echo $$ > "$PIDFILE"
    trap '[ "$(cat "$PIDFILE" 2>/dev/null)" = "$$" ] && rm -f "$PIDFILE"' EXIT
}

# ------------------------------------------- selalu jalan di dalam byobu
if [ -z "${TMUX:-}" ] && [ -z "${STY:-}" ] && [ "$CMD" != "clean" ] && [ "$CMD" != "reset-ingres" ] && [ "$CMD" != "cek66" ]; then
    command -v byobu >/dev/null || { err "byobu tidak ada di server"; exit 1; }
    case "$CMD" in all|sync|build) ensure_idle ;; esac
    if byobu ls 2>/dev/null | grep -q "^$SESSION"; then
        err "Sesi '$SESSION' sudah ada (satu build per akun). Masuk dengan: byobu attach -t $SESSION"
        exit 1
    fi
    envs="SRC='$SRC' VARIANT='$VARIANT' DAX_STOCK='${DAX_STOCK:-0}' GAPPS='${GAPPS:-1}' PIXEL_LAUNCHER='${PIXEL_LAUNCHER:-0}' RECENTS_SCREENSHOT='${RECENTS_SCREENSHOT:-0}' GOOGLE_INSTALLER='${GOOGLE_INSTALLER:-0}' GAMESPACE='${GAMESPACE:-0}' GAME_DASHBOARD='${GAME_DASHBOARD:-0}' INSTALLER_BLUR='${INSTALLER_BLUR:-1}' GLIMPSE='${GLIMPSE:-1}' GBOARD_STOCK='${GBOARD_STOCK:-0}' DECRYPT='${DECRYPT:-1}' SIGN='${SIGN:-1}' SIGN_NEW='${SIGN_NEW:-0}' KEYS_DIR='${KEYS_DIR:-}' AOD_FADE_MS='${AOD_FADE_MS:-500}' DV_TMAX='${DV_TMAX:-800}' GOFILE='${GOFILE:-1}' GOFILE_TOKEN='${GOFILE_TOKEN:-}' JOBS='${JOBS:-}' KERNEL_LTS='${KERNEL_LTS:-0}' KERNEL66='${KERNEL66:-0}' GPU_DRIVER='${GPU_DRIVER:-0}'"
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
    # Kalau ~/.gitconfig tidak terbaca (profil server), repo init gagal "Committer identity unknown".
    # Variabel ini selalu dipakai git, apa pun isi config-nya.
    export GIT_AUTHOR_NAME="${GIT_AUTHOR_NAME:-$(git config --global user.name 2>/dev/null || echo kingD2N)}"
    export GIT_AUTHOR_EMAIL="${GIT_AUTHOR_EMAIL:-$(git config --global user.email 2>/dev/null || echo 114895723+kingD2N@users.noreply.github.com)}"
    export GIT_COMMITTER_NAME="${GIT_COMMITTER_NAME:-$GIT_AUTHOR_NAME}" GIT_COMMITTER_EMAIL="${GIT_COMMITTER_EMAIL:-$GIT_AUTHOR_EMAIL}"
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
    local known d bak="$HOME/evox-sisa-lama"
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
    local known d bak="$HOME/evox-sisa-lama"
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
# Recents: tombol Screenshot di bawah kartu diganti "Hapus semua" (screenshot tetap ada di
# menu ikon aplikasi di atas kartu). RECENTS_SCREENSHOT=1 = tombol Screenshot asli.
# Patch disimpan di device tree.
L3_DIR=packages/apps/Launcher3
L3_PATCH_DIR="$SRC/device/xiaomi/ingres/patches/launcher3"
L3_PATCH="$L3_PATCH_DIR/0001-recents-freeform-gesture.patch"
L3_CLEARALL_PATCH="$L3_PATCH_DIR/0002-recents-clear-all-button.patch"
l3_apply() {     # $1 = file patch, $2 = keterangan
    [ -f "$1" ] || return 0
    git -C "$L3_DIR" apply --check -R "$1" 2>/dev/null && return 0   # sudah terpasang
    if git -C "$L3_DIR" apply "$1"; then
        info "Tambalan: $2"
    else
        err "Tambalan Launcher3 ($2) tidak cocok lagi (Launcher3 berubah), dilewati"
    fi
}
l3_unapply() {   # $1 = file patch
    [ -f "$1" ] || return 0
    git -C "$L3_DIR" apply --check -R "$1" 2>/dev/null || return 0
    git -C "$L3_DIR" apply -R "$1" || true
}
fix_launcher3() {
    [ -f "$L3_DIR/quickstep/src/com/android/quickstep/AbsSwipeUpHandler.java" ] || return 0
    l3_apply "$L3_PATCH" "Launcher3 geser ke atas -> gelembung aplikasi"
    if [ "${RECENTS_SCREENSHOT:-0}" = 1 ]; then
        l3_unapply "$L3_CLEARALL_PATCH"
    else
        l3_apply "$L3_CLEARALL_PATCH" "Recents: tombol Screenshot jadi Hapus semua (RECENTS_SCREENSHOT=1 = tetap Screenshot)"
    fi
}

# Build GApps EvoX memasang Pixel Launcher (APK prebuilt) yang menimpa Launcher3,
# jadi fitur Launcher3 di atas tidak ikut. Default: Pixel Launcher dibuang dan
# overlay Pixel (recents/home) diarahkan balik ke Launcher3. PIXEL_LAUNCHER=1 = tetap.
# Overlay dicari dari ISI-nya, bukan dari nama foldernya: EvoX pernah mengganti nama
# PixelConfigOverlayCommon jadi PixelConfigOverlayCommonGMS tanpa kabar, tambalan diam-diam
# tidak kena, dan Launcher3 crash terus karena recents menunjuk ke Pixel Launcher yang dibuang.
PIXEL_SCAN_DIRS="vendor/pixel-style vendor/gms vendor/evolution"
PIXEL_RECENTS_RE='name="config_(recentsComponentName|secondaryHomePackage)">com\.google\.android\.apps\.nexuslauncher'
GMS_NEXUS_RE='^[[:space:]]*NexusLauncherRelease[[:space:]]*\\$'
# file xml yang masih mengarahkan recents/home ke Pixel Launcher
pixel_launcher_refs() {
    local d dirs=""
    for d in $PIXEL_SCAN_DIRS; do [ -d "$d" ] && dirs="$dirs $d"; done
    [ -n "$dirs" ] || return 0
    grep -rlIE --include='*.xml' "$PIXEL_RECENTS_RE" $dirs 2>/dev/null || true
}
fix_pixel_launcher() {
    [ "${PIXEL_LAUNCHER:-0}" = 1 ] && return 0
    [ -d vendor/gms ] || return 0
    local f changed=0
    for f in vendor/gms/gms*.mk; do
        [ -f "$f" ] || continue
        if grep -q "$GMS_NEXUS_RE" "$f"; then
            sed -i "/$GMS_NEXUS_RE/d" "$f"
            changed=1
        fi
    done
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        sed -i \
            -e 's|\(name="config_recentsComponentName">\)com\.google\.android\.apps\.nexuslauncher/|\1com.android.launcher3/|' \
            -e 's|\(name="config_secondaryHomePackage">\)com\.google\.android\.apps\.nexuslauncher<|\1com.android.launcher3<|' \
            "$f"
        changed=1
    done < <(pixel_launcher_refs)
    [ $changed = 1 ] && info "Tambalan: Pixel Launcher dibuang, GApps pakai Launcher3 (PIXEL_LAUNCHER=1 untuk tetap)"
    return 0
}
# Pengaman: kalau setelah ditambal recents/home masih menunjuk ke Pixel Launcher, ROM-nya
# pasti bermasalah di launcher. Lebih baik berhenti di sini daripada build berjam-jam.
verify_launcher_overlay() {
    [ "${PIXEL_LAUNCHER:-0}" = 1 ] && return 0
    [ -d vendor/gms ] || return 0
    local left f
    left=$(pixel_launcher_refs)
    if [ -n "$left" ]; then
        err "Recents/home masih menunjuk ke Pixel Launcher setelah ditambal:"
        echo "$left" | sed 's/^/   /' >&2
        err "Launcher3 akan crash. Perbaiki fix_pixel_launcher (struktur overlay EvoX berubah) atau build dengan PIXEL_LAUNCHER=1."
        return 1
    fi
    for f in vendor/gms/gms*.mk; do
        [ -f "$f" ] || continue
        grep -q "$GMS_NEXUS_RE" "$f" && info "Peringatan: $f masih memasang NexusLauncherRelease (Pixel Launcher ikut terpasang)"
    done
    return 0
}

# vendor/gms (16/11/2026) memasukkan lagi AmbientStreaming, tapi APK-nya tidak
# terdaftar di .gitattributes, jadi yang ter-checkout cuma pointer Git LFS (130 byte)
# dan build GApps gagal. Unduh isinya lewat git lfs; kalau gagal, lewati aplikasinya.
AMBIENT_DIR=vendor/gms/product/packages/privileged_apps/AmbientStreaming
fix_ambient_streaming() {
    local apk=product/packages/privileged_apps/AmbientStreaming/AmbientStreaming.apk
    [ -f "vendor/gms/$apk" ] || return 0
    if head -c 40 "vendor/gms/$apk" | grep -q '^version https://git-lfs'; then
        if (cd vendor/gms && git lfs smudge "$apk" < "$apk" > "$apk.lfs") 2>/dev/null \
                && [ "$(head -c 2 "vendor/gms/$apk.lfs")" = PK ]; then
            mv -f "vendor/gms/$apk.lfs" "vendor/gms/$apk"
            info "Tambalan: AmbientStreaming.apk diunduh dari LFS (vendor/gms cuma berisi pointer)"
        else
            rm -f "vendor/gms/$apk.lfs"
            sed -i '/^[[:space:]]*AmbientStreaming[[:space:]]*\\$/d' vendor/gms/gms*.mk
            info "Tambalan: AmbientStreaming dilewati (APK dari LFS tidak bisa diunduh)"
            return 0
        fi
    fi
    grep -q 'LOCAL_ENFORCE_USES_LIBRARIES' "$AMBIENT_DIR/Android.mk" 2>/dev/null && return 0
    sed -i 's|^include \$(BUILD_PREBUILT)|LOCAL_ENFORCE_USES_LIBRARIES := false\n&|' "$AMBIENT_DIR/Android.mk"
}

# PackageInstaller: tampilan pemasang aplikasi Lunaris (Compose Material 3 Expressive,
# port dari Lunaris-AOSP/frameworks_base 16.2). Gaya bisa diganti tanpa build ulang:
#   settings put secure package_installer_style 2   (0 = AOSP, 1 = dialog, 2 = bottom sheet)
# Build GApps memasang GooglePackageInstaller (APK prebuilt) yang menimpa PackageInstaller,
# jadi APK itu dibuang dari vendor/gms. GOOGLE_INSTALLER=1 = tetap pakai pemasang Google.
PI_PATCH="$SRC/device/xiaomi/ingres/patches/frameworks_base/0001-PackageInstaller-Lunaris-expressive-UI.patch"
# Blur di belakang dialog pemasang (dialog Compose, bottom sheet, dan dialog AOSP), pengganti
# backdrop ax_blur yang di Lunaris datang dari AxionOS. Butuh tampilan Lunaris di atas.
# Tanpa dukungan blur antar-jendela (mis. hemat baterai) dialog hanya meredup seperti biasa.
# INSTALLER_BLUR=0 = tanpa blur.
PI_BLUR_PATCH="$SRC/device/xiaomi/ingres/patches/frameworks_base/0002-PackageInstaller-blur-behind-dialogs.patch"
fix_package_installer() {
    [ -f "$PI_PATCH" ] && [ -d frameworks/base/packages/PackageInstaller ] || return 0
    if git -C frameworks/base apply --check -R "$PI_PATCH" 2>/dev/null; then   # sudah terpasang
        :
    elif git -C frameworks/base apply --check -R "$PI_BLUR_PATCH" 2>/dev/null; then
        :   # blur terpasang di atasnya: Lunaris pasti sudah ada
    elif git -C frameworks/base apply "$PI_PATCH"; then
        info "Tambalan: PackageInstaller tampilan Lunaris"
    else
        err "Tambalan PackageInstaller Lunaris tidak cocok lagi (frameworks/base EvoX berubah), dilewati"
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
    local f changed=0
    for f in vendor/gms/gms*.mk; do
        [ -f "$f" ] || continue
        if grep -q '^[[:space:]]*GooglePackageInstaller[[:space:]]*\\$' "$f"; then
            sed -i '/^[[:space:]]*GooglePackageInstaller[[:space:]]*\\$/d' "$f"
            changed=1
        fi
    done
    [ $changed = 1 ] && info "Tambalan: GooglePackageInstaller dibuang, GApps pakai PackageInstaller Lunaris"
    return 0
}

# Glimpse (galeri EvoX vanilla, dari LineageOS) di samping Google Photos. device.mk memasang
# Glimpse, tapi modul Photos di vendor/gms menimpanya (LOCAL_OVERRIDES_PACKAGES / overrides
# berisi Glimpse) sehingga Glimpse dibuang dari build GApps. Tambalan: Glimpse dicabut dari
# daftar override Photos. GLIMPSE=0 = tanpa Glimpse (perilaku asli EvoX GApps).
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
    [ $changed = 1 ] && info "Tambalan: Glimpse (galeri EvoX) dipasang di samping Google Photos (GLIMPSE=0 = tanpa)"
    return 0
}

# Repo upstream EvoX/crDroid yang sedang rusak dikunci ke commit terakhir yang jalan. Tiap kunci
# hanya dipakai selama kerusakannya masih ada di source; kalau upstream sudah normal lagi, tidak
# melakukan apa pun. repo sync berikutnya otomatis kembali ke commit upstream.
# 1. frameworks/av (cnb) di-force-push 13 Des 2026 dengan basis lama (lineage-22.2/Android 15):
#    "libcodec2-aidl-V2-defaults" hilang (dipakai device/generic/goldfish LineageOS 24) dan
#    libcameraservice memakai "camera_package_name_defaults" yang belum ada definisinya.
EVOX_AV_URL="https://github.com/Evolution-X/frameworks_av"
EVOX_AV_GOOD="6d54ac6f25eb04632d3de68fe91599302ef63ebd"   # cnb 11 Des
# 2. system/security (cnb) 13 Des: keystore2 memakai crate libopenssl, tapi visibility
#    external/rust/crates/openssl (AOSP android-17.0.0_r1) tidak mengizinkan keystore2.
EVOX_KS_URL="https://github.com/Evolution-X/system_security"
EVOX_KS_GOOD="0cd9c26f4deae3063e511ed5860a4b77c59c9237"   # cnb 11 Des
# 3. LMOFreeform (crDroid 17.0) 13 Des memindahkan string sidebar ke packages/resources/apps
#    crDroid 17.0, sedangkan EvoX masih memakai resources/apps 16.0: aapt2 gagal
#    (string/sidebar_label tidak ada).
EVOX_LMO_URL="https://github.com/crdroidandroid/android_packages_apps_LMOFreeform"
EVOX_LMO_GOOD="47edd9f09abadaeb67a82e7a4829e4de16183670"  # 17.0 12 Des
evox_pin() {   # $1=path $2=url $3=commit $4=keterangan
    local p=$1 url=$2 good=$3 why=$4
    if ! git -C "$p" cat-file -e "$good^{commit}" 2>/dev/null \
            && ! git -C "$p" fetch -q --depth=1 "$url" "$good"; then
        err "$p upstream rusak ($why) dan commit ${good:0:9} gagal diunduh: build akan gagal"
        return 0
    fi
    if git -C "$p" checkout -q -f --detach "$good"; then
        info "Tambalan: $p upstream rusak ($why), pakai commit ${good:0:9}"
    else
        err "$p gagal dikunci ke ${good:0:9}"
    fi
}
fix_evox_upstream() {
    local f=frameworks/av/media/codec2/hal/aidl/Android.bp
    if [ -f "$f" ] && ! grep -q '"libcodec2-aidl-V2-defaults"' "$f"; then
        evox_pin frameworks/av "$EVOX_AV_URL" "$EVOX_AV_GOOD" "basis Android 15"
    fi
    local ks=system/security/keystore2/Android.bp ossl=external/rust/crates/openssl/Android.bp
    if [ -f "$ks" ] && [ -f "$ossl" ] && grep -q '"libopenssl"' "$ks" \
            && ! grep -qE '"//system/security/keystore2(:__subpackages__)?"' "$ossl"; then
        evox_pin system/security "$EVOX_KS_URL" "$EVOX_KS_GOOD" "keystore2 butuh libopenssl yang tidak terlihat"
    fi
    f=packages/apps/LMOFreeform/sidebar/app/src/main/res/values/strings.xml
    if [ -f "$f" ] && ! grep -q 'name="sidebar_label"' "$f" \
            && ! grep -rqs 'name="sidebar_label"' packages/resources/apps; then
        evox_pin packages/apps/LMOFreeform "$EVOX_LMO_URL" "$EVOX_LMO_GOOD" "string sidebar pindah ke resources crDroid 17.0"
    fi
}

# DeviceLockController = kunci HP cicilan milik AOSP, tidak dipakai di HP biasa. Kodenya sampai di HP
# dalam keadaan rusak (Bad checksum, 27 dan 28/12/2026), jadi muncul "terus berhenti" setiap boot.
# Aplikasinya tidak diikutkan ke apex com.android.devicelock (sama dengan CalyxOS, e5f5160). Penanda
# fitur android.software.device_lock ikut hilang bersama aplikasinya, jadi layanannya tidak dijalankan.
# Kalau penanda itu masih ditulis di tempat lain, layanan mencari aplikasi yang tidak ada dan HP
# BOOTLOOP: karena itu dicek dulu, dan bila ada, tambalan dilewati. DEVICE_LOCK=1 = tanpa tambalan ini.
DEVICELOCK_BP=packages/modules/DeviceLock/apex/Android.bp
unpatch_devicelock() {
    git -C packages/modules/DeviceLock checkout -q -- apex/Android.bp 2>/dev/null || true
}
fix_devicelock() {
    [ -f "$DEVICELOCK_BP" ] || return 0   # source belum disinkron
    unpatch_devicelock
    [ "${DEVICE_LOCK:-0}" = 1 ] && return 0
    local f lain sistem=frameworks/base/services/java/com/android/server/SystemServer.java
    local -a tempat=()
    for f in frameworks/native/data/etc frameworks/base/data/etc device/xiaomi vendor/xiaomi \
             vendor/lineage vendor/evolution vendor/gms vendor/google vendor/ingres; do
        [ -d "$f" ] && tempat+=("$f")
    done
    lain=$(grep -rlsE 'android\.software\.device_lock|com\.android\.devicelock[^"]*\.(apex|capex)' \
        --include='*.xml' --include='*.mk' --include='*.bp' "${tempat[@]}" 2>/dev/null | head -n 1)
    if [ -n "$lain" ] || ! grep -q 'hasSystemFeature(PackageManager.FEATURE_DEVICE_LOCK)' "$sistem"; then
        err "DeviceLockController tetap disertakan supaya tidak bootloop (${lain:-SystemServer berubah})"
        return 0
    fi
    if python3 - "$DEVICELOCK_BP" <<'PY'
import re, sys
p = sys.argv[1]
s = open(p).read()
blok = [m for m in re.finditer(r"^apex \{\n.*?^\}\n", s, re.S | re.M) if '    name: "com.android.devicelock",\n' in m[0]]
apps = '    apps: [\n        "DeviceLockController",\n    ],\n'
if len(blok) != 1 or blok[0][0].count(apps) != 1: sys.exit(1)
m = blok[0]
open(p, "w").write(s[:m.start()] + m[0].replace(apps, "") + s[m.end():])
PY
    then
        info "Tambalan: DeviceLockController (kunci HP cicilan) tidak ikut ROM, jadi tidak ada lagi \"terus berhenti\""
    else
        err "Susunan DeviceLock berubah, tambalannya dilewati (ROM tetap bisa di-build)"
    fi
    return 0
}

# Bug EvoX (26/12/2026, frameworks_base 20200340): klik daftar (ListView/GridView) dibuat langsung saat
# jari diangkat, tapi klik lamanya yang tertunda 64 ms tidak ikut dihapus. Akibatnya satu ketukan
# dihitung dua kali di semua aplikasi yang memakai daftar itu, mis. MT Manager: file terpilih lalu batal
# lagi. Klik yang tertunda dibuang (sama dengan crDroid, asal kodenya). Berhenti sendiri setelah
# diperbaiki EvoX. KLIK_DOBEL=1 = tanpa tambalan ini.
KLIK_SRC=frameworks/base/core/java/android/widget/AbsListView.java
unpatch_klik_dobel() {
    git -C frameworks/base checkout -q -- "${KLIK_SRC#frameworks/base/}" 2>/dev/null || true
}
fix_klik_dobel() {
    [ -f "$KLIK_SRC" ] || return 0   # source belum disinkron
    unpatch_klik_dobel
    [ "${KLIK_DOBEL:-0}" = 1 ] && return 0
    python3 - "$KLIK_SRC" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
def bagian(awal, akhir, dari):
    i = s.find(awal, dari)
    j = s.find(akhir, i) if i >= 0 else -1
    if j < 0: sys.exit(2)
    return i, j
a = s.find("    private void onTouchUp(MotionEvent ev) {\n")
if a < 0: sys.exit(2)
i, j = bagian("mTouchModeReset = new Runnable() {\n", "};\n", a)
k = s.find("} else {\n", j)
KLIK = """                                        if (!mDataChanged && !mIsDetaching
                                                && isAttachedToWindow()) {
                                            performClick.run();
                                        }
"""
tertunda = s[i:j].count("performClick.run()")
langsung = s[a:i].count("performClick.run()") + s[j:k].count("performClick.run()")
if tertunda == 0 or langsung == 0: sys.exit(3)      # hanya satu klik: tidak ada bug
if s[i:j].count(KLIK) != 1: sys.exit(2)
open(p, "w").write(s[:i] + s[i:j].replace(KLIK, "") + s[j:])
PY
    case $? in
        0) info "Tambalan: ketukan di daftar tidak lagi dihitung dua kali (bug EvoX, mis. MT Manager)" ;;
        3) ;;   # sudah benar di EvoX
        *) err "Kode daftar EvoX berubah, tambalan klik dobel dilewati (ROM tetap bisa di-build)" ;;
    esac
    return 0
}

# Gboard ingres: Gboard Patches (jasonwu1994/Gboard-patches) + "Ingres default settings"
# (setelan Gboard Patches bawaan dipulihkan sekali saat Gboard pertama dibuka; setelan pengguna
# tidak pernah ditimpa). Dibuat workflow gboard-ingres.yml di kingD2N/APK, rilis tetap
# "gboard-ingres". APK-nya menggantikan Gboard GMS (modul LatinIMEGooglePrebuilt yang sama,
# PRESIGNED): tanda tangan Google tetap, dan sebagai aplikasi sistem tidak perlu CorePatch.
# Gagal unduh atau sha256 tidak cocok -> Gboard bawaan GMS tetap dipakai. GBOARD_STOCK=1 = bawaan.
GBOARD_URL="https://github.com/kingD2N/APK/releases/download/gboard-ingres/Gboard-ingres.apk"
GBOARD_CACHE="$HOME/.cache/ingres-gboard"
GBOARD_APK=product/packages/apps/LatinIMEGooglePrebuilt/LatinIMEGooglePrebuilt.apk
# Anti update otomatis Play Store: penanda ini membuat device.mk memasang sysconfig
# <update-ownership> (pemilik update Gboard = "android"), sehingga Play Store butuh
# konfirmasi pengguna untuk menimpa Gboard ingres. Tambalan 0003 frameworks/base membuat
# aturan itu juga berlaku setelah dirty flash dan "Copot update" (AOSP: hanya clean flash).
GBOARD_MARK=vendor/gms/.ingres-gboard-mod
GBOARD_OWNER_PATCH="$SRC/device/xiaomi/ingres/patches/frameworks_base/0003-pm-sysconfig-update-owner-existing-system-apps.patch"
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
    [ -f "vendor/gms/$GBOARD_APK" ] || return 0   # build vanilla / susunan GMS berubah
    if [ "${GBOARD_STOCK:-0}" = 1 ]; then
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

# Game Space bawaan EvoX (io.chaldeaprjkt.gamespace) dibuang supaya mode game hanya diurus
# Ingres Parts: keduanya mematikan notifikasi pop-up & kecerahan otomatis untuk game yang sama,
# dan urutan pengembaliannya bisa meninggalkan nilai 0. Aman tanpa aplikasinya: GameSpaceService
# di framework EvoX hanya mencatat peringatan bila layanan Game Space tidak ada, dan menu Game Space
# di Setelan tersembunyi sendiri (GameSpaceController -> UNSUPPORTED_ON_DEVICE).
# GAMESPACE=1 = tetap dipasang.
# vendor_evolution di-checkout ke vendor/lineage (manifest EvoX), bukan vendor/evolution.
EVO_VENDOR_DIR=vendor/lineage
EVO_PKGS_MK=$EVO_VENDOR_DIR/config/evolution.mk
drop_gamespace() {
    [ "${GAMESPACE:-0}" = 1 ] && return 0
    if ! [ -f "$EVO_PKGS_MK" ]; then
        err "Game Space tidak dibuang: $EVO_PKGS_MK tidak ada (susunan source EvoX berubah)"
        return 0
    fi
    if grep -q '^[[:space:]]*GameSpace[[:space:]]*\\$' "$EVO_PKGS_MK"; then
        sed -i '/^[[:space:]]*GameSpace[[:space:]]*\\$/d' "$EVO_PKGS_MK"
        info "Tambalan: Game Space bawaan dibuang, mode game diurus Ingres Parts"
    elif grep -qw 'GameSpace' "$EVO_PKGS_MK"; then
        err "Game Space tidak bisa dibuang otomatis (susunan $EVO_PKGS_MK berubah), dilewati"
    fi
    return 0
}

# Game Dashboard Google (ikon stik di kanan atas saat main game, dari GMS). Pengaturnya
# (GameServiceController di GameManagerService) hanya dibuat bila ada fitur sistem
# android.software.game_service, yang dipasang modul game_service dari vendor/gms. Modul itu dibuang,
# mode game diurus Ingres Parts (Game Toolbox). GAME_DASHBOARD=1 = tetap dipasang.
GMS_PRODUCT_MK=vendor/gms/product/blobs/product_blobs.mk
drop_game_dashboard() {
    [ "${GAME_DASHBOARD:-0}" = 1 ] && return 0
    [ -f "$GMS_PRODUCT_MK" ] || return 0   # build vanilla: tidak ada GMS
    if grep -q '^[[:space:]]*game_service[[:space:]]*\\$' "$GMS_PRODUCT_MK"; then
        sed -i '/^[[:space:]]*game_service[[:space:]]*\\$/d' "$GMS_PRODUCT_MK"
        info "Tambalan: Game Dashboard Google dibuang (ikon stik di game)"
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

# Efek kaca Ingres Parts: dialog dan pop-up blur, aplikasi mode gelap transparan, dan animasi layar
# hidup (Ingres Parts > Layar & sentuhan > Kaca & blur sistem, dan Animasi layar mati). Semuanya
# mati sampai dinyalakan. GLASS_FX=0 = bangun tanpa tambalan ini.
GLASS_PATCH="packages/apps/IngresParts/glass/patch.py"
GLASS_FW="frameworks/base"

unpatch_glass_fx() {
    [ -f "$GLASS_PATCH" ] && [ -d "$GLASS_FW" ] || return 0
    python3 "$GLASS_PATCH" lepas "$GLASS_FW" >/dev/null 2>&1 || true
}

fix_glass_fx() {
    [ -f "$GLASS_PATCH" ] && [ -d "$GLASS_FW" ] || return 0
    if [ "${GLASS_FX:-1}" = 0 ]; then
        unpatch_glass_fx
        return 0
    fi
    if python3 "$GLASS_PATCH" pasang "$GLASS_FW"; then
        info "Tambalan: kaca & blur sistem, animasi layar hidup (atur di Ingres Parts, GLASS_FX=0 = tanpa)"
    else
        unpatch_glass_fx
        err "frameworks/base EvoX berubah, tambalan kaca & blur dilewati (ROM tetap bisa di-build)"
    fi
    return 0
}

unpatch_source() {
    unpatch_klik_dobel
    unpatch_devicelock
    unpatch_glass_fx
    unpatch_status_bar_rows
    unpatch_per_app_dpi
    unpatch_bubbles
    unpatch_dax
    unpatch_remote_buttons
    unpatch_spatial_audio
    unpatch_displayqos
    unpatch_gpu_driver
    unpatch_dv_cfg
    unpatch_aod_fade
    unpatch_slider_haptics
    unpatch_charge_anim_switch
    unpatch_signing
    unpatch_installer_blur
    unpatch_gboard
    unpatch_glimpse
    if [ -f "$PI_PATCH" ] && git -C frameworks/base apply --check -R "$PI_PATCH" 2>/dev/null; then
        git -C frameworks/base apply -R "$PI_PATCH" || true
    fi
    git -C vendor/gms checkout -q -- 'gms*.mk' product/packages/privileged_apps/AmbientStreaming 2>/dev/null || true
    local d
    for d in $PIXEL_SCAN_DIRS; do
        git -C "$d" checkout -q -- '*.xml' 2>/dev/null || true
    done
    git -C hardware/qcom-caf/sm8450/display checkout -q -- composer/hwc_display.cpp 2>/dev/null || true
    git -C vendor/xiaomi/gamekey checkout -q -- third_party/rust daemon/src 2>/dev/null || true
    git -C packages/resources/apps checkout -q -- res/values/strings.xml 2>/dev/null || true
    git -C "$EVO_VENDOR_DIR" checkout -q -- config/evolution.mk 2>/dev/null || true
    git -C vendor/gms checkout -q -- product/blobs/product_blobs.mk 2>/dev/null || true
    l3_unapply "$L3_CLEARALL_PATCH"
    l3_unapply "$L3_PATCH"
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
# Saklar animasi cas ROM, sama dengan Lunaris: Settings.System charging_animation=0 = riak/animasi
# cas SystemUI tidak diputar saat charger dicolok. Diisi Ingres Parts saat animasi chargernya sendiri
# (atau "Mati") dipilih, supaya dua animasi tidak bertumpuk. Kunci kosong/1 = perilaku asli EvoX.
CHG_RIPPLE=frameworks/base/packages/SystemUI/src/com/android/systemui/charging/WiredChargingRippleController.kt
unpatch_charge_anim_switch() {
    git -C frameworks/base checkout -q -- "${CHG_RIPPLE#frameworks/base/}" 2>/dev/null || true
}
fix_charge_anim_switch() {
    [ -f "$CHG_RIPPLE" ] || return 0   # source belum disinkron
    unpatch_charge_anim_switch
    if python3 - "$CHG_RIPPLE" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
old = "    fun startRipple() {\n"
new = old + """        // ingres: Settings.System charging_animation=0 mematikan animasi cas ROM (Ingres Parts)
        if (android.provider.Settings.System.getIntForUser(context.contentResolver,
                "charging_animation", 1, android.os.UserHandle.USER_CURRENT) == 0) {
            return
        }
"""
if s.count(old) != 1: sys.exit("startRipple tidak cocok")
open(p, "w").write(s.replace(old, new))
PY
    then
        info "Tambalan: animasi cas ROM bisa dimatikan dari Ingres Parts (charging_animation)"
    else
        unpatch_charge_anim_switch
        err "Saklar animasi cas: source SystemUI berubah, tambalan dilewati (ROM tetap bisa di-build)"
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
# OmniJaws (cuaca) EvoX kadang lebih dulu memakai string baru daripada packages/resources/apps.
# 28 Nov 2026: tab per jam, notifikasi prakiraan, galat API key -> build gagal "unresolved
# reference R.string.omnijaws_...". String yang belum ada ditambahkan ke resources (teks Inggris
# dari crDroid, asal commit-nya); dilewati otomatis bila EvoX sudah memperbaikinya.
OJ_DIR=packages/services/OmniJaws
OJ_RES_DIR=packages/resources/apps/res/values
omnijaws_string_lines() {
    cat <<'OJEOF'
    <string name="omnijaws_category_notifications">Notifications</string>
    <string name="omnijaws_channel_forecast">Daily forecast</string>
    <string name="omnijaws_channel_ongoing">Current weather</string>
    <string name="omnijaws_error_api_key_invalid">The API key was rejected</string>
    <string name="omnijaws_error_api_key_invalid_summary">Check the API key and its plan in Settings, or choose another provider.</string>
    <string name="omnijaws_error_rate_limited">Too many weather requests</string>
    <string name="omnijaws_error_rate_limited_summary">The weather provider is limiting requests. Try again later.</string>
    <string name="omnijaws_hourly_tab_precipitation">Precipitation</string>
    <string name="omnijaws_hourly_tab_temperature">Temperature</string>
    <string name="omnijaws_notification_precip_chance">%1$d%% chance of precipitation</string>
    <string name="omnijaws_notify_forecast_summary">Today\'s forecast in the morning and tomorrow\'s in the evening</string>
    <string name="omnijaws_notify_forecast_title">Daily forecast</string>
    <string name="omnijaws_notify_ongoing_summary">Show the current weather in the notification shade</string>
    <string name="omnijaws_notify_ongoing_title">Persistent notification</string>
OJEOF
}
fix_omnijaws_strings() {
    [ -d "$OJ_DIR" ] && [ -f "$OJ_RES_DIR/strings.xml" ] || return 0
    local k line add="" names="" f="$OJ_RES_DIR/strings.xml" tmp
    for k in $(grep -rhoE 'R\.string\.omnijaws_[a-z0-9_]+' "$OJ_DIR" --include=*.kt --include=*.java | sed 's/^R\.string\.//' | sort -u); do
        grep -rqs "name=\"$k\"" "$OJ_RES_DIR" "$OJ_DIR/app/src/main/res/values" && continue
        line=$(omnijaws_string_lines | grep -F "name=\"$k\"")
        # string baru lain yang belum dikenal: teks dari namanya, supaya build tetap jalan
        [ -n "$line" ] || line="    <string name=\"$k\">$(echo "${k#omnijaws_}" | tr '_' ' ')</string>"
        add="$add$line"$'\n'
        names="$names ${k#omnijaws_}"
    done
    [ -n "$add" ] || return 0
    tmp=$(mktemp)
    grep -v '^</resources>' "$f" > "$tmp"
    printf '%s' "$add" >> "$tmp"
    echo '</resources>' >> "$tmp"
    cat "$tmp" > "$f"
    rm -f "$tmp"
    info "Tambalan: string OmniJaws yang belum ada di resources EvoX:$names"
}

# Percobaan kernel Linux 6.6 lama (kernel-6.6.0) dihentikan 5/12/2026, diganti kernel 6.6
# kingD2N di bawah. Sisa sync lama (+~15 GB) dibersihkan otomatis saat sync: folder kernel kleaf
# (berikut output bazel di dalamnya), git proyek 6.6 di .repo, salinan KernelSU-Next, dan
# hasil uji 6.6 di ~/hasil-evox (kalau dibiarkan ikut terupload ulang tiap build).
K66_PATH="kernel/platform/kernel-6.6.0"
# Nama proyek manifest kernel 6.6. Objek git-nya hanya dihapus kalau tidak dipakai manifest
# sekarang (beberapa nama, mis. prebuilts AOSP, bisa juga dipakai ROM).
K66_NAMES="kernel/build platform/build/bazel_common_rules kernel/common kernel/configs
 kernel/common-modules/wonder kernel/common-modules/trusty kernel/common-modules/virtual-device
 platform/external/virtio-media platform/prebuilts/clang/host/linux-x86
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
 kingD2N/Linux_6.6 Linux_6.6
 android_kernel_xiaomi_sm8450-6.6 cupid-development/android_kernel_xiaomi_sm8450-modules-6.6
 android_kernel_xiaomi_sm8450-modules-6.6
 cupid-development/android_kernel_xiaomi_sm8450-build-6.6 cupid-development/proprietary_vendor_xiaomi_sm8450-common"
# source masih hasil sync kernel 6.6 percobaan lama (kernel-6.6.0)? (dari local manifest sync terakhir)
kernel66_left() {
    grep -q "path=\"$K66_PATH/" "$SRC/.repo/local_manifests/evox.xml" 2>/dev/null
}
# source sekarang kernel 6.6 kingD2N (KERNEL66=1)?
kernel66_synced() {
    grep -q "path=\"$KERNEL66_DIR/sm8450-kernel\"" "$SRC/.repo/local_manifests/evox.xml" 2>/dev/null
}
# dipanggil dari do_sync, setelah local manifest 5.10 terpasang
clean_kernel66() {
    local used name f p paths="$K66_PATH" gone=""
    [ -d "$SRC/.repo" ] || return 0
    # kernel 6.6 kingD2N hanya dihapus kalau sync ini kembali ke 5.10
    [ "${KERNEL66:-0}" = 1 ] || paths="$paths $KERNEL66_PATH"
    for p in $paths; do
        [ -e "$SRC/$p" ] || [ -e "$SRC/.repo/projects/$p" ] || continue
        info "Menghapus sisa kernel 6.6: $p (berikut output bazel)"
        rm -rf "${SRC:?}/$p" "${SRC:?}/.repo/projects/$p"
        gone=1
    done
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
    if [ -d "$HOME/.cache/KernelSU-Next" ]; then
        rm -rf "${HOME:?}/.cache/KernelSU-Next"
        gone=1
    fi
    for f in "$HASIL_DIR"/*Kernel66* "$HASIL_DIR"/KernelSU_Next_*.apk; do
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
    local p h m bad=""
    for p in vendor/xiaomi/sm8450-common hardware/dolby; do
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

patch_source() {
    fix_evox_upstream
    fix_displayqos
    fix_gpu_driver
    fix_dv_cfg
    fix_aod_fade
    fix_slider_haptics
    fix_charge_anim_switch
    fix_dolby_vision
    fix_gamekey
    fix_launcher3
    fix_package_installer
    fix_pixel_launcher
    fix_ambient_streaming
    fix_gboard
    fix_glimpse
    fix_omnijaws_strings
    drop_gamespace
    drop_game_dashboard
    fix_dax
    fix_remote_buttons
    fix_spatial_audio
    fix_status_bar_rows
    fix_per_app_dpi
    fix_bubbles
    fix_glass_fx
    fix_klik_dobel
    fix_devicelock
}

# Branch kernel yang dipakai sync terakhir (dari local manifest di source).
kernel_branch() {
    sed -n 's#.*path="'"$KERNEL_PATH"'"[^>]*revision="\([^"]*\)".*#\1#p' "$SRC/.repo/local_manifests/evox.xml" 2>/dev/null | head -n 1
}

# ------------------------------------------------------------------ sync
# Daftar commit source kernel 6.6 + cek perbaikan penting (hanya membaca).
# Tiap baris: path di source ; repo GitHub ; branch
SRC66_REPOS=(
    "$KERNEL66_DIR/sm8450-kernel;kingD2N/android_kernel_xiaomi_sm8450-6.6;lineage-24.0-6.6;kernel"
    "$KERNEL66_DIR/sm8450-devicetrees;kingD2N/android_kernel_xiaomi_sm8450-devicetrees;lineage-24.0-6.6;devicetree"
    "$KERNEL66_DIR/sm8450-modules;kingD2N/android_kernel_xiaomi_sm8450-modules-6.6;lineage-24.0-6.6;modul vendor"
    "device/xiaomi/sm8450-common;kingD2N/Ingres_device_xiaomi_sm8450-common;lineage-24.0-6.6;sm8450-common"
    "device/xiaomi/ingres;kingD2N/android_device_xiaomi_ingres-old;evox-cnb-6.6;device ingres"
    "vendor/xiaomi/ingres;kingD2N/proprietary_vendor_xiaomi_ingres;lineage-24.0-6.6;vendor ingres"
)
cek_source66() {
    kernel66_synced || return 0
    local e path repo br label loc rem subj lama=0 fsbad=0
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
            err "fstab_decrypt.qcom masih versi lama -> ROM akan bootloop. Jalankan sync dulu"; lama=1; fsbad=1
        fi
    fi
    [ "$lama" = 0 ] || info "Ada source yang belum terbaru: pilih 1) sync + build atau 4) sync saja"
    echo
    return "$fsbad"
}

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
        [ -e "$f" ] && [ "$(basename "$f")" != evox.xml ] && mv -f "$f" "$f.bak" && info "Menyingkirkan $(basename "$f")"
    done
    if [ "${KERNEL66:-0}" = 1 ] && [ "${KERNEL_LTS:-0}" = 1 ]; then
        err "KERNEL66=1 dan KERNEL_LTS=1 tidak bisa dipakai bersamaan"; exit 1
    fi
    if [ "${KERNEL66:-0}" = 1 ]; then
        check_disk 60
        curl -fsSL -o .repo/local_manifests/evox.xml "$MANIFEST66_URL?$(date +%s)" || { err "Gagal unduh local manifest kernel 6.6"; exit 1; }
        kernel66_synced || { err "Local manifest kernel 6.6 tidak valid"; exit 1; }
        info "Kernel Linux 6.6 kingD2N di $KERNEL66_PATH"
    else
        curl -fsSL -o .repo/local_manifests/evox.xml "$MANIFEST_URL?$(date +%s)" || { err "Gagal unduh local manifest"; exit 1; }
    fi
    if [ "${KERNEL_LTS:-0}" = 1 ]; then
        sed -i 's#\(path="'"$KERNEL_PATH"'"[^>]*revision="\)[^"]*"#\1'"$KERNEL_LTS_BRANCH"'"#' .repo/local_manifests/evox.xml
        [ "$(kernel_branch)" = "$KERNEL_LTS_BRANCH" ] || { err "Gagal memilih kernel LTS di local manifest"; exit 1; }
        info "PERCOBAAN: kernel LTS ($KERNEL_LTS_BRANCH)"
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
    local n rc synced=0 slog="$HOME/sync-evox.log"
    for n in 1 2 3; do
        info "repo sync (percobaan $n/3)"
        repo sync -c --force-sync --no-clone-bundle --no-tags --optimized-fetch --prune --force-remove-dirty 2>&1 | tee "$slog"
        rc=${PIPESTATUS[0]}
        if [ "$rc" -eq 0 ]; then synced=1; break; fi
        # Checkout gagal (mis. prebuilts/clang/host/linux-x86 sesudah sync terputus: index.lock
        # tertinggal / checkout setengah jadi). Tampilkan pesan aslinya sebagai bukti, lalu
        # checkout + gitdir proyek itu dibuat ulang di percobaan berikutnya (objek git tetap).
        local cfail d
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
        if grep -q 'unsupported checkout state\|not a git repository\|already exists and is not\|is different in .*/\.repo/projects/' "$slog"; then
            grep -o '/[^ :]*\.git: unsupported checkout state' "$slog" | sed 's/: unsupported checkout state//' \
                | sort -u | while read -r d; do reset_project "$d"; done
            # path sama tapi repo asal berganti (mis. hardware/dolby: sony-A17 di 5.10 <-> cnb-aidl
            # di 6.6) -> "hooks is different in .repo/projects/X.git vs .repo/project-objects/Y.git"
            sed -n 's#.* is different in .*/\.repo/projects/\(.*\)\.git vs .*#\1#p' "$slog" \
                | sort -u | while read -r d; do reset_project "$d"; done
            # path sama tapi repo asal berganti dan gitdir proyeknya hilang (mis.
            # vendor/xiaomi/sm8450-common: Gurinbone di 5.10 <-> cupid-development di 6.6)
            # -> "fatal: not a git repository: '<src>/.repo/projects/X.git'"
            sed -n "s#.*not a git repository: '[^']*/\.repo/projects/\(.*\)\.git'.*#\1#p" "$slog" \
                | sort -u | while read -r d; do reset_project "$d"; done
            continue
        fi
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
    verify_launcher_overlay || err "Periksa tambalan launcher sebelum build"
    cek_source66 || { err "Sync selesai tapi fstab 6.6 masih lama, build dihentikan. Ulangi sync"; exit 1; }
    ok "Source siap di $SRC"
}

# Header kernel hasil generate (generated_kernel_includes) hanya dibuat ulang kalau
# Makefile/include kernel berubah. Kalau header UAPI vendor (audio/display) tidak
# lengkap, hapus supaya dibuat ulang dari kernel yang sekarang.
fix_kernel_headers() {
    local g=out/soong/.intermediates/vendor/lineage/build/soong/generated_kernel_includes
    local stamp=out/.ingres-kernel-headers want
    # Header kernel dibuat soong sekali dan tidak ikut berubah kalau source kernel berubah
    # (juga setelah percobaan kernel 6.6): buat ulang kalau versi source beda.
    if kernel66_synced; then
        want="6.6 $(git -C "$KERNEL66_DIR/sm8450-kernel" rev-parse HEAD 2>/dev/null) $(git -C "$KERNEL66_DIR/sm8450-modules" rev-parse HEAD 2>/dev/null)"
    else
        want="5.10 $(git -C "$KERNEL_PATH" rev-parse HEAD 2>/dev/null)"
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
    cek_checkout || exit 1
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
    local kb ksub
    kb=$(kernel_branch)
    ksub=$(sed -n 's/^SUBLEVEL = //p' "$KERNEL_PATH/Makefile" 2>/dev/null)
    if [ "${KERNEL_LTS:-0}" = 1 ] && [ "$kb" != "$KERNEL_LTS_BRANCH" ]; then
        err "KERNEL_LTS=1 tapi source kernel belum branch LTS ($kb). Sync dulu (perintah 1 atau 4) dengan KERNEL_LTS=1"
        exit 1
    fi
    if kernel66_left; then
        err "Source masih kernel 6.6 percobaan lama. Sync dulu (perintah 1 atau 4): sisa kernel-6.6.0 dihapus"
        exit 1
    fi
    if [ "${KERNEL66:-0}" = 1 ] && ! kernel66_synced; then
        err "KERNEL66=1 tapi source belum kernel 6.6. Sync dulu (perintah 1 atau 4) dengan KERNEL66=1"
        exit 1
    fi
    if kernel66_synced; then
        LTS_TAG="-Kernel66-test"
        ksub=$(sed -n 's/^SUBLEVEL = //p' "$KERNEL66_DIR/sm8450-kernel/Makefile" 2>/dev/null)
        info "Kernel: Linux 6.6.$ksub kingD2N ($(git -C "$KERNEL66_DIR/sm8450-kernel" log -1 --format='%h' 2>/dev/null)), hasil diberi akhiran $LTS_TAG"
        if [ "$CMD" = build ] && ! cek_source66; then err "Build dihentikan supaya tidak membuang waktu"; exit 1; fi
        [ "${KERNEL66:-0}" = 1 ] || info "Source masih kernel 6.6 dari sync sebelumnya; kembali ke 5.10: sync (perintah 4) tanpa KERNEL66=1"
    elif [ "$kb" = "$KERNEL_LTS_BRANCH" ] || [ "$kb" = "$KERNEL_LTS_OLD" ]; then
        LTS_TAG="-KernelLTS-test"
        info "Kernel: PERCOBAAN LineageOS + LTS 5.10.$ksub ($kb), hasil diberi akhiran $LTS_TAG"
        [ "${KERNEL_LTS:-0}" = 1 ] || info "Source kernel masih branch LTS dari sync sebelumnya; kembali ke kernel biasa: sync (perintah 4) tanpa KERNEL_LTS=1"
    else
        LTS_TAG=""
        info "Kernel: LineageOS 5.10.$ksub ($kb)"
    fi
    # shellcheck disable=SC1091
    source build/envsetup.sh >/dev/null
    local gms_list g
    case "${GAPPS:-1}" in
        both|2|semua) gms_list="true false" ;;
        0|vanilla)    gms_list="false" ;;
        *)            gms_list="true" ;;
    esac
    mkdir -p "$HASIL_DIR"
    for g in $gms_list; do
        build_variant "$g" "$jobs"
    done
    echo "Durasi total: $(( ($(date +%s) - start) / 60 )) menit"
    ok "BUILD BERHASIL"
    ls -lh "$HASIL_DIR"
    # Cek kernel hasil build (5.10 maupun 6.6): versi, commit source, teks compiler,
    # kunci FCC, mode Flat, zip (hanya membaca; kalau gagal diunduh, build tetap selesai).
    echo
    info "Cek kernel hasil build"
    bash <(curl -fsSL "$KCEK_URL?$(date +%s)") "$SRC" || true
    if [ "${GOFILE:-1}" != 0 ]; then
        do_upload || echo "Upload GoFile gagal. Ulangi dengan: bash $SCRIPT upload"
    else
        echo "Ambil file di folder $HASIL_DIR lewat SFTP Termius."
    fi
}

# Aplikasi yang kodenya rusak di out/ (disk/RAM server, build terputus) tidak menggagalkan build, tapi
# berhenti terus di HP, dan build berikutnya memakai lagi berkas rusak itu. Hasil build modulnya
# dibuang supaya dibuat ulang. Berhasil (0) = ada yang dibuang, jadi perlu build lagi. CEK_DEX=0 = lewati.
buang_dex_rusak() {
    [ "${CEK_DEX:-1}" != 0 ] && [ -d "$SRC/out/target/product/ingres" ] || return 1
    local t rc
    t=$(mktemp) || return 1
    if ! curl -fsSL "$DEXCEK_URL?$(date +%s)" -o "$t"; then
        echo "Pemeriksa keutuhan aplikasi tidak bisa diunduh, dilewati."
        rm -f "$t"; return 1
    fi
    python3 "$t" bersih "$SRC"; rc=$?
    rm -f "$t"
    [ "$rc" = 3 ]
}

# Build satu varian: $1 = true (GApps) / false (vanilla), $2 = jumlah job
build_variant() {
    local gms="$1" jobs="$2" rc vstart name
    vstart=$(date +%s)
    export WITH_GMS="$gms"
    if [ "$gms" = true ]; then name="GApps"; else name="vanilla (tanpa GApps)"; fi
    info "Build $name"
    lunch "lineage_ingres-cp2a-$VARIANT" || { err "lunch lineage_ingres-cp2a-$VARIANT gagal (cek local manifest / sync)"; exit 1; }
    # GApps <-> vanilla: file GApps lama masih tertinggal di out/ -> installclean
    if [ -f .gms-ingres ] && [ "$(cat .gms-ingres)" != "$gms" ]; then
        info "Varian GApps berganti: installclean dulu"
        m installclean >/dev/null 2>&1 || true
    fi
    echo "$gms" > .gms-ingres
    info "Cek keutuhan aplikasi sisa build sebelumnya"
    buang_dex_rusak && info "Aplikasi yang rusak dibuang, dibuat ulang di build ini"
    m evolution ${jobs:+-j"$jobs"} 2>&1 | tee "$LOG"
    rc=${PIPESTATUS[0]}
    if [ "$rc" -eq 0 ]; then
        info "Cek keutuhan aplikasi hasil build"
        if buang_dex_rusak; then
            err "Ada aplikasi yang rusak saat build. Sudah dibuang, build dilanjutkan sekali lagi (sebentar)"
            m evolution ${jobs:+-j"$jobs"} 2>&1 | tee "$LOG"
            rc=${PIPESTATUS[0]}
            if [ "$rc" -eq 0 ] && buang_dex_rusak; then
                err "Aplikasi di atas MASIH rusak setelah dibuat ulang: disk atau RAM server perlu dicek. Kirim screenshot ini"
            fi
        fi
    fi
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

    local p="out/target/product/ingres" zip
    if [ "$gms" = true ]; then
        zip=$(ls -t "$p"/EvolutionX-*-ingres-*.zip 2>/dev/null | grep -v -e '-Vanilla-' -e target_files | newest_zip)
    else
        zip=$(ls -t "$p"/EvolutionX-*-ingres-*-Vanilla-*.zip 2>/dev/null | newest_zip)
    fi
    [ -n "$zip" ] || { err "Build selesai tapi zip tidak ditemukan"; exit 1; }
    local out img
    out="$(basename "${zip%.zip}")${LTS_TAG:-}.zip"
    clean_old_hasil
    cp "$zip" "$HASIL_DIR/$out"
    for img in boot dtbo vendor_boot recovery system_dlkm vendor_dlkm; do
        cp "$p/$img.img" "$HASIL_DIR/$img${LTS_TAG:-}.img" 2>/dev/null
    done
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
    all|sync|build|reset-ingres|clean) claim_source ;;
esac
case "$CMD" in
    all)   check_tools; sign_guard; do_sync; do_build ;;
    sync)  check_tools; do_sync ;;
    build) check_tools; sign_guard; do_build ;;
    upload) do_upload ;;
    cek66)
        kernel66_synced || { info "Source EvoX di $SRC belum kernel 6.6 (pilih EvoX + kernel 6.6 -> sync)"; exit 0; }
        cek_source66 ;;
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
    *) err "Perintah tidak dikenal: $CMD (pakai: all | sync | build | upload | clean | status | bersih | reset-ingres | cek66)"; exit 1 ;;
esac
