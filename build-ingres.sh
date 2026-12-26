#!/usr/bin/env bash
#
# Build LineageOS 24 untuk POCO F4 GT (ingres) - satu perintah.
#
#   bash build-ingres.sh            # sync + build (otomatis jalan di byobu)
#   bash build-ingres.sh sync       # hanya sync source
#   bash build-ingres.sh build      # hanya build (lanjut dari build sebelumnya)
#   bash build-ingres.sh clean      # hapus hasil build lama (out/) lalu berhenti
#   bash build-ingres.sh status     # lihat progres build yang sedang jalan
#
# Pengaturan (opsional, isi sebelum perintah, contoh: GOFILE=0 bash build-ingres.sh):
#   SRC=~/los24        folder source
#   JOBS=<angka>       jumlah job build (default: tanpa batas, semua core)
#   VARIANT=userdebug  userdebug / user / eng

set -uo pipefail

SRC="${SRC:-$HOME/los24}"
VARIANT="${VARIANT:-userdebug}"
SESSION="los24"
LOG="$HOME/build.log"
OUT_DIR="$HOME/hasil-los24"
MANIFEST_URL="https://raw.githubusercontent.com/kingD2N/android_device_xiaomi_ingres-old/lineage-24.0/local_manifests/ingres.xml"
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

# ------------------------------------------- selalu jalan di dalam byobu
if [ -z "${TMUX:-}" ] && [ -z "${STY:-}" ] && [ "$CMD" != "clean" ]; then
    command -v byobu >/dev/null || { err "byobu tidak ada di server"; exit 1; }
    if byobu ls 2>/dev/null | grep -q "^$SESSION"; then
        err "Sesi '$SESSION' sudah ada (satu build per akun). Masuk dengan: byobu attach -t $SESSION"
        exit 1
    fi
    byobu new-session -d -s "$SESSION" "bash '$SCRIPT' $CMD; echo; echo 'Selesai. Tekan Enter untuk menutup.'; read"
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
unpatch_source() {
    git -C vendor/xiaomi/gamekey checkout -q -- third_party/rust 2>/dev/null || true
}
patch_source() {
    fix_gamekey
}

# ------------------------------------------------------------------ sync
do_sync() {
    mkdir -p "$SRC" && cd "$SRC" || exit 1
    if [ ! -d .repo ]; then
        check_disk 300
        info "repo init LineageOS 24"
        repo init -u https://github.com/LineageOS/android.git -b lineage-24.0 \
            --git-lfs --no-clone-bundle --depth=1 || { err "repo init gagal"; exit 1; }
    fi
    mkdir -p .repo/local_manifests
    curl -fsSL -o .repo/local_manifests/ingres.xml "$MANIFEST_URL" || { err "Gagal unduh local manifest"; exit 1; }

    unpatch_source
    local n
    for n in 1 2 3; do
        info "repo sync (percobaan $n/3)"
        if repo sync -c --force-sync --no-clone-bundle --no-tags --optimized-fetch --prune; then
            break
        fi
        [ "$n" -eq 3 ] && { err "repo sync gagal 3 kali. Coba lagi nanti: bash $SCRIPT sync"; exit 1; }
        sleep 30
    done

    # pastikan bagian penting ingres benar-benar lengkap
    if ! ls vendor/xiaomi/ingres/modem/modem.img.part00 >/dev/null 2>&1 \
        || ! [ -f kernel/xiaomi/sm8450/arch/arm64/configs/vendor/ingres_GKI.config ]; then
        info "Mengulang sync repo ingres yang belum lengkap"
        repo sync -c --force-sync device/xiaomi/ingres vendor/xiaomi/ingres kernel/xiaomi/sm8450 || true
    fi
    patch_source
    ok "Source siap di $SRC"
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

    patch_source
    set +u   # envsetup.sh / breakfast memakai variabel yang belum diisi
    # shellcheck disable=SC1091
    source build/envsetup.sh >/dev/null
    breakfast ingres "$VARIANT" || { err "breakfast ingres gagal (cek local manifest / sync)"; exit 1; }

    local start rc
    start=$(date +%s)
    m bacon ${jobs:+-j"$jobs"} 2>&1 | tee "$LOG"
    rc=${PIPESTATUS[0]}
    echo "Durasi: $(( ($(date +%s) - start) / 60 )) menit"

    if [ "$rc" -ne 0 ]; then
        err "Build gagal. Ini penyebabnya (kirim screenshot bagian ini):"
        echo "------------------------------------------------------------"
        grep -n 'FAILED: \|error:\|ninja: build stopped' "$LOG" | grep -v 'warning:' | head -n 30 | grep . || tail -n 60 "$LOG"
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
    zip=$(ls -t $p/lineage-24.0-*-ingres.zip 2>/dev/null | head -n 1)
    [ -n "$zip" ] || { err "Build selesai tapi zip tidak ditemukan"; exit 1; }
    mkdir -p "$OUT_DIR"
    cp "$zip" $p/boot.img $p/dtbo.img $p/vendor_boot.img $p/recovery.img "$OUT_DIR"/ 2>/dev/null
    (cd "$OUT_DIR" && sha256sum "$(basename "$zip")" > "$(basename "$zip").sha256")
    ok "BUILD BERHASIL"
    ls -lh "$OUT_DIR"
    echo "Ambil file di folder ~/hasil-los24 lewat SFTP Termius."
}

# ------------------------------------------------------------------ main
case "$CMD" in
    all)   check_tools; do_sync; do_build ;;
    sync)  check_tools; do_sync ;;
    build) check_tools; do_build ;;
    clean)
        info "Menghapus $SRC/out dan $OUT_DIR"
        rm -rf "${SRC:?}/out" "$OUT_DIR"
        ok "Bersih. Ruang disk kosong: $(df -h --output=avail "$HOME" | tail -n 1)"
        ;;
    *) err "Perintah tidak dikenal: $CMD (pakai: all | sync | build | clean | status)"; exit 1 ;;
esac
