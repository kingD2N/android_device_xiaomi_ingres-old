#!/usr/bin/env bash
#
# Build Lunaris-AOSP 16.2 (Android 16 QPR2, berbasis LineageOS 23.2) untuk
# POCO F4 GT (ingres) - satu perintah.
#
#   bash build-lunaris.sh            # sync + build (otomatis jalan di byobu)
#   bash build-lunaris.sh sync       # hanya sync source
#   bash build-lunaris.sh build      # hanya build (lanjut dari build sebelumnya)
#   bash build-lunaris.sh status     # lihat progres build yang sedang jalan
#   bash build-lunaris.sh upload     # upload ulang isi ~/hasil-lunaris ke GoFile
#   bash build-lunaris.sh clean      # hapus hasil build lama (out/) lalu berhenti
#   bash build-lunaris.sh bersih ~/aospa   # hapus source ROM lain / folder lama
#   bash build-lunaris.sh reset-ingres     # hapus repo ingres/xiaomi lama lalu sync ulang
#
# Pengaturan (opsional, isi sebelum perintah, contoh: GAPPS=0 bash build-lunaris.sh):
#   SRC=~/lunaris      folder source
#   JOBS=<angka>       jumlah job build (default: tanpa batas, semua core)
#   VARIANT=userdebug  userdebug (default, Bluetooth normal) / user / eng
#   VARIANT=both       build user lalu userdebug sekaligus (hasil userdebug diberi akhiran -userdebug)
#   GAPPS=1            build dengan GApps (default)
#   GAPPS=0            build vanilla tanpa GApps
#   GAPPS=both         build dua-duanya berurutan (GApps lalu vanilla)
#   DECRYPT=0          /data terenkripsi seperti biasa (default: decrypt)
#   DV_TMAX=800        batas terang Dolby Vision (nit) layar F4 GT (0 = setelan asli Sony)
#   AOD_FADE_MS=500    lama AOD memudar sebelum layar mati, ms (0 = tanpa, perilaku asli)
#   CERAH_GOOGLE=1     kurva kecerahan otomatis boleh diganti Kecerahan Adaptif Google (default: kurva ROM)
#   GLASS_FX=0         tanpa kaca & blur sistem Ingres Parts (default: terpasang, mati sampai dinyalakan)
#   SIGN=0             kunci bawaan ROM (default: tanda tangan kingD2N = kunci LineageOS, ~/.ingres-keys)
#   SIGN_NEW=1         sengaja kunci tanda tangan baru (penjaga kunci; pengguna wajib clean flash)
#   GBOARD_STOCK=1    Gboard bawaan GApps (default: Gboard ingres = Gboard Patches + setelan bawaan)
#   DAX_STOCK=1       tuning Dolby Atmos bawaan (default: tuning speaker POCO F4 GT)
#   DOLBY=1           pakai Dolby (Atmos + Audio Spasial). Bawaan (DOLBY=0): JamesDSP saja, tanpa
#                     Dolby dan tanpa Audio Spasial (Dolby DAP crash di Lunaris A16, 21/12/2026).
#                     Berlaku saat sync
#   DOLBY_A17=0       (dengan DOLBY=1) Dolby Ghosuto 16 (bawaan asli Lunaris, audio spasial stereo
#                     mati). Default: Dolby ROM A17 (Gurinbone sony-A17-test + aplikasi dari DolbyUI)
#                     dengan audio spasial stereo, seperti RROS/EvoX/LOS24. Berlaku saat sync
#   GOFILE=0           jangan upload hasil ke GoFile (default: upload otomatis)
#   GOFILE_TOKEN=xxx   token akun GoFile (opsional)

set -uo pipefail

ROM=lunaris
ROM_NAME="Lunaris-AOSP 16.2"
ROM_MANIFEST="https://github.com/Lunaris-AOSP/android"; ROM_BRANCH="16.2"
SRC="${SRC:-$HOME/lunaris}"
VARIANT="${VARIANT:-userdebug}"
SESSION="lunaris"
LOG="$HOME/build-lunaris.log"
MANIFEST_URL="https://raw.githubusercontent.com/kingD2N/android_device_xiaomi_ingres-old/lunaris-16.2/local_manifests/lunaris.xml"
PIN_URL="${MANIFEST_URL%/*}/lunaris-pin.xml"
HASIL_DIR="$HOME/hasil-lunaris"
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
    for d in "$HOME/los24" "$HOME/hasil-los24" "$HOME/build.log" "$HOME/los24-sisa-lama" \
             "$HOME/axion" "$HOME/hasil-axion" "$HOME/build-axion.log" "$HOME/axion-sisa-lama" \
             "$HOME/ascp" "$HOME/hasil-ascp" "$HOME/build-ascp.log" "$HOME/ascp-sisa-lama" \
             "$HOME/aospa" "$HOME/build-aospa.log" \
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
    echo "Simpan dulu zip ROM lama (mis. ~/hasil-los24, ~/hasil-aospa, ~/hasil-penguin) lewat SFTP kalau masih perlu."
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
    envs="SRC='$SRC' VARIANT='$VARIANT' DAX_STOCK='${DAX_STOCK:-0}' DOLBY='${DOLBY:-0}' DOLBY_A17='${DOLBY_A17:-1}' GBOARD_STOCK='${GBOARD_STOCK:-0}' GAPPS='${GAPPS:-1}' DECRYPT='${DECRYPT:-1}' SIGN='${SIGN:-1}' SIGN_NEW='${SIGN_NEW:-0}' KEYS_DIR='${KEYS_DIR:-}' AOD_FADE_MS='${AOD_FADE_MS:-500}' BUBBLES='${BUBBLES:-1}' CERAH_GOOGLE='${CERAH_GOOGLE:-0}' DV_TMAX='${DV_TMAX:-800}' GOFILE='${GOFILE:-1}' GOFILE_TOKEN='${GOFILE_TOKEN:-}' JOBS='${JOBS:-}'"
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
    local known d bak="$HOME/lunaris-sisa-lama"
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
    local known d bak="$HOME/lunaris-sisa-lama"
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

# (build-aospa.sh punya tambalan khusus AOSPA; Lunaris tidak butuh)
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

# Launcher3 Lunaris: gestur "geser ke atas dari aplikasi" bawaan (Setelan Launcher > Recents >
# Gestur) mendapat aksi ketiga "Gelembung aplikasi" selain Freeform dan Layar terpisah.
# Pilih aksinya di pengaturan itu, lalu geser ke atas melewati batas dan lepas -> aplikasi
# dibuka sebagai gelembung. Gaya Recents tidak disentuh. Patch disimpan di device tree.
# Getar gestur (sama dengan perbaikan RROS 11-12/12/2026): getar ambang Freeform berhenti di
# semua jalur batal (dulu bisa getar terus sampai getaran sentuh dimatikan), batas pengaman
# 3 detik, aksi gelembung tanpa getar, gelembung diluncurkan setelah animasi recents selesai.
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
        reset_patch_files "$L3_DIR" "$L3_PATCH"
        git -C "$L3_DIR" apply "$L3_PATCH" 2>/dev/null || {
            err "Tambalan Launcher3 gelembung tidak cocok lagi (Launcher3 Lunaris berubah), dilewati"
            return 0
        }
    fi
    info "Tambalan: Launcher3 gestur geser ke atas -> gelembung aplikasi, getar gestur tidak nyangkut"
}

# Beranda Setelan Lunaris (Compose, Settings.System compose_homepage_enabled=1 bawaan) memakai daftar
# kartu tetap: tile EXTRA_SETTINGS dari aplikasi lain (Ingres Parts) tidak pernah tampil. Pengguna
# yang mematikan beranda Compose masih melihat tile Ingres Parts, yang lain tidak. Kartu "Ingres
# Parts" ditambahkan tepat setelah Singularity dan membuka org.ingres.parts langsung. Tata letak yang
# sudah disimpan pengguna otomatis ikut mendapat kartu baru (HomepageLayout.mergedWith).
HP_ITEMS=packages/apps/Settings/src/com/android/settings/homepage/HomepageItems.kt
HP_CTRL=packages/apps/Settings/src/com/android/settings/homepage/ComposeHomepageController.kt
HP_MARK="ingres: Ingres Parts di beranda"
unpatch_homepage_parts() {
    local f
    for f in "$HP_ITEMS" "$HP_CTRL"; do
        grep -qs "$HP_MARK" "$f" && git -C packages/apps/Settings checkout -q -- "${f#packages/apps/Settings/}" 2>/dev/null
    done
    return 0
}
fix_homepage_parts() {
    [ -f "$HP_ITEMS" ] && [ -f "$HP_CTRL" ] || return 0   # bukan Settings Lunaris Compose
    unpatch_homepage_parts
    if python3 - "$HP_ITEMS" "$HP_CTRL" "$HP_MARK" <<'PY'
import sys
items, ctrl, mark = sys.argv[1:4]
s = open(items).read()
imp = "import androidx.compose.material.icons.outlined.Storage\n"
anchor = "        HomepageItem(\n            key = \"top_level_lunaris\","
if s.count(imp) != 1 or s.count(anchor) != 1:
    sys.exit("HomepageItems.kt tidak cocok")
s = s.replace(imp, imp + "import androidx.compose.material.icons.outlined.Tune\n")
i = s.find(anchor)
j = s.find("\n    )\n", i)
if j < 0:
    sys.exit("HomepageItems.kt: akhir item Singularity tidak ketemu")
j += len("\n    )\n")
card = ("    // %s: tile EXTRA_SETTINGS tidak tampil di beranda Compose.\n"
        "    builder.add(\n"
        "        HomepageItem(\n"
        "            key = \"top_level_ingres_parts\",\n"
        "            title = \"Ingres Parts\",\n"
        "            summary = \"Battery, game, display & tools\",\n"
        "            icon = Icons.Outlined.Tune,\n"
        "        )\n"
        "    )\n") % mark
s = s[:j] + card + s[j:]
c = open(ctrl).read()
old = "            KEY_GOOGLE -> { launchExternalSettings(GOOGLE_PKG, GOOGLE_ACTIVITY); return }\n"
if c.count(old) != 1:
    sys.exit("ComposeHomepageController.kt tidak cocok")
c = c.replace(old, old +
    "            // %s\n"
    "            \"top_level_ingres_parts\" -> { launchExternalSettings(\"org.ingres.parts\", \"org.ingres.parts.ui.PartsActivity\"); return }\n" % mark)
open(items, "w").write(s)
open(ctrl, "w").write(c)
PY
    then
        info "Tambalan: kartu Ingres Parts di beranda Setelan Lunaris"
    else
        unpatch_homepage_parts
        err "Beranda Setelan berubah, kartu Ingres Parts dilewati (ROM tetap bisa di-build)"
    fi
    return 0
}
# JamesDSP ditandatangani sertifikat platform, jadi Android 16 memberi izin notifikasinya
# SYSTEM_FIXED (DefaultPermissionGrantPolicy.grantSignatureAppsNotificationPermissions) dan semua
# kanalnya dikunci (fixedImportance). Akibatnya notifikasi tetap "Pemroses audio aktif" tidak bisa
# dimatikan, baik dari Setelan maupun oleh Ingres Parts. Pengecualian kecil: izin notifikasi
# james.dsp tidak dianggap terkunci, sehingga kanal itu bisa dimatikan seperti aplikasi biasa.
JDSP_PH=frameworks/base/services/core/java/com/android/server/notification/PermissionHelper.java
JDSP_MARK="ingres: notifikasi JamesDSP boleh dimatikan"
unpatch_jdsp_notif_fixed() {
    grep -qs "$JDSP_MARK" "$JDSP_PH" && git -C frameworks/base checkout -q -- "${JDSP_PH#frameworks/base/}" 2>/dev/null
    return 0
}
fix_jdsp_notif_fixed() {
    [ -f "$JDSP_PH" ] || return 0
    unpatch_jdsp_notif_fixed
    if python3 - "$JDSP_PH" "$JDSP_MARK" <<'PY'
import sys
p, mark = sys.argv[1:3]
s = open(p).read()
a = "    public boolean isPermissionFixed(String packageName, @UserIdInt int userId) {\n"
if s.count(a) != 1:
    sys.exit("PermissionHelper.isPermissionFixed tidak cocok")
s = s.replace(a, a + "        // %s (bertanda tangan platform, izinnya SYSTEM_FIXED).\n"
                     "        if (\"james.dsp\".equals(packageName)) {\n"
                     "            return false;\n"
                     "        }\n" % mark)
open(p, "w").write(s)
PY
    then
        info "Tambalan: notifikasi JamesDSP tidak dikunci sistem (bisa disembunyikan Ingres Parts)"
    else
        unpatch_jdsp_notif_fixed
        err "PermissionHelper berubah, tambalan notifikasi JamesDSP dilewati (ROM tetap bisa di-build)"
    fi
    return 0
}
# ---------- Status bar 2 baris (Ingres Parts) ----------
# Tambalannya ada di repo Ingres Parts (statusbar/patch.py): hanya mengganti kelas tiga LinearLayout
# status bar. Selama setelannya mati, status bar sama dengan bawaan Lunaris.
SB_ROWS_PATCH="packages/apps/IngresParts/statusbar/patch.py"
SB_ROWS_UI="frameworks/base/packages/SystemUI"

unpatch_status_bar_rows() {
    [ -f "$SB_ROWS_PATCH" ] && [ -d "$SB_ROWS_UI" ] || return 0
    python3 "$SB_ROWS_PATCH" lepas "$SB_ROWS_UI" >/dev/null 2>&1 || true
}

fix_status_bar_rows() {
    [ -f "$SB_ROWS_PATCH" ] && [ -d "$SB_ROWS_UI" ] || return 0
    if python3 "$SB_ROWS_PATCH" pasang "$SB_ROWS_UI"; then
        info "Tambalan: status bar 2 baris (atur di Ingres Parts > Layar & sentuhan)"
    else
        err "Status bar Lunaris berubah, status bar 2 baris dilewati (ROM tetap bisa di-build)"
    fi
    return 0
}

# ---------- DPI per aplikasi (Ingres Parts) ----------
# Tambalannya ada di repo Ingres Parts (perappdpi/patch.py): density, lebar-dp minimal, dan skala
# font per aplikasi. Aplikasi yang tidak diatur sama dengan bawaan Lunaris.
DPI_PATCH="packages/apps/IngresParts/perappdpi/patch.py"
DPI_FW="frameworks/base"

unpatch_per_app_dpi() {
    [ -f "$DPI_PATCH" ] && [ -d "$DPI_FW" ] || return 0
    python3 "$DPI_PATCH" lepas "$DPI_FW" >/dev/null 2>&1 || true
}

fix_per_app_dpi() {
    [ -f "$DPI_PATCH" ] && [ -d "$DPI_FW" ] || return 0
    if python3 "$DPI_PATCH" pasang "$DPI_FW"; then
        info "Tambalan: DPI per aplikasi (atur di Ingres Parts > Layar & sentuhan)"
    else
        err "frameworks/base Lunaris berubah, DPI per aplikasi dilewati (ROM tetap bisa di-build)"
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

# ---------- Kaca & blur sistem (Ingres Parts) ----------
# Dialog dan pop-up berkaca, aplikasi mode gelap transparan, dan animasi layar hidup (Ingres Parts >
# Layar & sentuhan > Kaca & blur sistem, dan Animasi layar mati). Semuanya mati sampai dinyalakan.
# Dipasang paling akhir dan dilepas paling awal, karena menyentuh berkas yang sama dengan tambalan lain.
# GLASS_FX=0 = bangun tanpa tambalan ini.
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
        err "frameworks/base Lunaris berubah, tambalan kaca & blur dilewati (ROM tetap bisa di-build)"
    fi
    return 0
}

# ---------- Telepon menjeda musik walau multi audio menyala ----------
# Dengan "multi audio" menyala, requestAudioFocus Lunaris langsung menjawab "diberikan" tanpa mencatat
# apa pun. Akibatnya saat ada telepon tidak ada aplikasi yang diberi tahu untuk berhenti: musik terus
# berbunyi dan ikut pindah ke earpiece bersama suara penelepon. Kini permintaan fokus dicatat, telepon
# (seluler, WhatsApp, dll.) menjedanya, lalu mengembalikannya sesudah telepon ditutup. Antar aplikasi
# tetap boleh berbunyi bersamaan. Multi audio mati = sama dengan bawaan.
FOCUS_FILE="services/core/java/com/android/server/audio/MediaFocusControl.java"
FOCUS_MARK="ingres: telepon tetap menjeda multi audio"

unpatch_call_multi_audio() {
    grep -qs "$FOCUS_MARK" "frameworks/base/$FOCUS_FILE" || return 0
    git -C frameworks/base checkout -q -- "$FOCUS_FILE" 2>/dev/null || true
}

fix_call_multi_audio() {
    local f="frameworks/base/$FOCUS_FILE"
    [ -f "$f" ] || return 0
    unpatch_call_multi_audio
    if python3 - "$f" "$FOCUS_MARK" <<'PY'
import sys

p, mark = sys.argv[1], sys.argv[2]
s = open(p, encoding="utf-8").read()


def ganti(lama, baru):
    global s
    if s.count(lama) != 1:
        sys.exit("MediaFocusControl tidak cocok: " + lama.strip().splitlines()[0])
    s = s.replace(lama, baru)


ganti("""        if (mMultiAudioFocusEnabled) {
            return AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
        }
        new MediaMetrics.Item(mMetricsId)
""", """        // %s
        final boolean ingresCall = ingresIsCallFocus(aa, clientId);
        if (mMultiAudioFocusEnabled && !ingresCall) {
            final int multiResult = ingresMultiFocus(aa, focusChangeHint, cb, fd, clientId,
                    callingPackageName, flags, sdk, testUid);
            if (multiResult != INGRES_FOCUS_NOT_HANDLED) {
                return multiResult;
            }
        }
        new MediaMetrics.Item(mMetricsId)
""" % mark)

ganti("""            if (mMultiAudioFocusEnabled
                    && (focusChangeHint == AudioManager.AUDIOFOCUS_GAIN)) {
""", """            if (mMultiAudioFocusEnabled && !ingresCall && !focusGrantDelayed
                    && (focusChangeHint == AudioManager.AUDIOFOCUS_GAIN)) {
""")

ganti("""                    if (isLockedFocusOwner(multifr) || mFocusStack.empty()) {
                        multifr.handleFocusGain(AudioManager.AUDIOFOCUS_GAIN);
""", """                    // Hanya yang tadi dijeda telepon, supaya aplikasi yang dijeda sendiri oleh
                    // pengguna tidak ikut berbunyi.
                    if (multifr.toAudioFocusInfo().getLossReceived() != AudioManager.AUDIOFOCUS_NONE
                            && (isLockedFocusOwner(multifr) || !ingresCallFocusHeld())) {
                        multifr.handleFocusGain(AudioManager.AUDIOFOCUS_GAIN);
""")

ganti("""            Log.i(TAG, "Multi audio focus " + (mMultiAudioFocusEnabled ? "enabled" : "disabled"));
""", """            Log.i(TAG, "Multi audio focus " + (mMultiAudioFocusEnabled ? "enabled" : "disabled"));
            if (!mMultiAudioFocusEnabled) {
                // Catatan lama tidak dipakai lagi, jangan sampai hidup kembali saat dinyalakan.
                synchronized (mAudioFocusLock) {
                    for (FocusRequester fr : mMultiAudioFocusList) {
                        fr.release();
                    }
                    mMultiAudioFocusList.clear();
                }
            }
""")

awal = s.index("    protected int requestAudioFocus(@NonNull AudioAttributes aa, int focusChangeHint")
komentar = s.rfind("\n    /**", 0, awal)
if komentar < 0 or s[komentar:awal].count("*/") != 1 or "}" in s[s.index("*/", komentar):awal]:
    komentar = s.rfind("\n", 0, awal)
s = s[:komentar] + """
    private static final int INGRES_FOCUS_NOT_HANDLED = -1;

    /** Dering dan percakapan: Telecom, atau aplikasi telepon internet yang meminta sendiri. */
    private static boolean ingresIsCallFocus(AudioAttributes aa, String clientId) {
        if (AudioSystem.IN_VOICE_COMM_FOCUS_ID.equals(clientId)) {
            return true;
        }
        final int usage = aa.getUsage();
        return usage == AudioAttributes.USAGE_VOICE_COMMUNICATION
                || usage == AudioAttributes.USAGE_NOTIFICATION_RINGTONE;
    }

    @GuardedBy("mAudioFocusLock")
    private boolean ingresCallFocusHeld() {
        for (FocusRequester fr : mFocusStack) {
            if (ingresIsCallFocus(fr.toAudioFocusInfo().getAttributes(), fr.getClientId())) {
                return true;
            }
        }
        return false;
    }

    /**
     * Multi audio: semua aplikasi boleh berbunyi bersamaan, tetapi dicatat supaya telepon bisa
     * menjedanya. Selama telepon berlangsung aturan Android biasa yang berlaku.
     */
    private int ingresMultiFocus(AudioAttributes aa, int focusChangeHint, IBinder cb,
            IAudioFocusDispatcher fd, String clientId, String callingPackageName, int flags,
            int sdk, int testUid) {
        synchronized (mAudioFocusLock) {
            if (mFocusPolicy != null) {
                return AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
            }
            if (!canReassignAudioFocus()) {
                return INGRES_FOCUS_NOT_HANDLED;
            }
            final AudioFocusDeathHandler afdh = new AudioFocusDeathHandler(cb);
            try {
                cb.linkToDeath(afdh, 0);
            } catch (RemoteException e) {
                return AudioManager.AUDIOFOCUS_REQUEST_FAILED;
            }
            removeFocusStackEntry(clientId, false /* signal */, false /*notifyFocusFollowers*/);

            final int uid = (flags == AudioManager.AUDIOFOCUS_FLAG_TEST)
                    ? testUid : Binder.getCallingUid();
            // Dalam satu aplikasi, permintaan tetap yang baru menggantikan yang lama.
            final Iterator<FocusRequester> it = mMultiAudioFocusList.iterator();
            while (it.hasNext()) {
                final FocusRequester old = it.next();
                if ((focusChangeHint == AudioManager.AUDIOFOCUS_GAIN && old.getClientUid() == uid)
                        || mMultiAudioFocusList.size() >= MAX_STACK_SIZE) {
                    it.remove();
                    old.release();
                }
            }
            final FocusRequester nfr = new FocusRequester(aa, focusChangeHint, flags, fd, cb,
                    clientId, afdh, callingPackageName, uid, this, sdk, mEventLogger);
            mMultiAudioFocusList.add(nfr);
            nfr.handleFocusGainFromRequest(AudioManager.AUDIOFOCUS_REQUEST_GRANTED);
            return AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
        }
    }
""" + s[komentar:]
open(p, "w", encoding="utf-8").write(s)
PY
    then
        info "Tambalan: telepon menjeda musik walau multi audio menyala"
    else
        err "MediaFocusControl Lunaris berubah, jeda musik saat telepon dilewati (ROM tetap bisa di-build)"
    fi
    return 0
}

# ---------- Kecerahan otomatis tidak melompat saat naik ----------
# Lunaris memasang "Don't animate screen brightness when turning the screen on" (2017): transisi
# dilewati bila kecerahan sekarang tepat 0. Niatnya untuk layar yang baru menyala, tapi 0 juga berarti
# kecerahan paling redup, jadi di ruang gelap layar langsung melompat terang begitu kena cahaya (naik
# saja; turunnya tetap halus). Kembali ke syarat AOSP, sama dengan LineageOS. Layar yang baru menyala
# tetap langsung terang karena transisi memang dilewati selama layar masih tertutup.
RAMP_FILE="services/core/java/com/android/server/display/RampAnimator.java"

unpatch_brightness_ramp() {
    grep -qs 'ingres: tidak melompat' "frameworks/base/$RAMP_FILE" || return 0
    git -C frameworks/base checkout -q -- "$RAMP_FILE" 2>/dev/null || true
}

fix_brightness_ramp() {
    local f="frameworks/base/$RAMP_FILE"
    [ -f "$f" ] || return 0
    grep -q 'ingres: tidak melompat' "$f" && return 0
    # Sudah dihapus di source Lunaris: tidak ada yang perlu ditambal.
    grep -q 'mCurrentValue == 0) {' "$f" || return 0
    sed -i 's/if (mFirstTime || rate <= 0 || mCurrentValue == 0) {/if (mFirstTime || rate <= 0) { \/\/ ingres: tidak melompat dari kecerahan paling redup/' "$f"
    if grep -q 'ingres: tidak melompat' "$f"; then
        info "Tambalan: kecerahan otomatis naik bertahap, tidak melompat dari paling redup"
    else
        err "RampAnimator berubah, tambalan kecerahan otomatis dilewati (ROM tetap bisa di-build)"
    fi
    return 0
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

unpatch_source() {
    unpatch_glass_fx
    unpatch_dax
    unpatch_spatial_audio
    unpatch_spatializer_engine
    unpatch_music_effect_output
    unpatch_spatial_upmix
    unpatch_paused_session_fx
    unpatch_homepage_parts
    unpatch_jdsp_notif_fixed
    unpatch_status_bar_rows
    unpatch_per_app_dpi
    unpatch_bubbles
    unpatch_brightness_ramp
    unpatch_brightness_curve
    unpatch_call_multi_audio
    unpatch_dolby_spatial_switch
    unpatch_dolby_a17_sepolicy
    unpatch_gboard
    unpatch_dv_cfg
    unpatch_aod_fade
    unpatch_slider_haptics
    unpatch_gamespace
    unpatch_dolby_entries
    unpatch_jamesdsp
    unpatch_signing
    git -C hardware/qcom-caf/sm8450/display checkout -q -- composer/hwc_display.cpp 2>/dev/null || true
    git -C vendor/xiaomi/gamekey checkout -q -- third_party/rust 2>/dev/null || true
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
# Versi 20/12/2026 malam: tambalan pertama (di putaran activeOnly=false) tidak pernah berjalan,
# karena putaran pertama AOSP selalu memilih *outputs.begin() bila tak ada output musik aktif
# (log next6: moveEffectChain 12 kali dalam 6x next, tiap next pindah ke output stereo lalu kembali
# ke output spasial, masing-masing DISABLE/ENABLE + ±25 doOnDapParamUpdate). Kini di cabang itu.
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
j = s.find("\n}\n", i)
if i < 0 or j < 0:
    sys.exit("selectOutputForMusicEffects tidak ditemukan")
body = s[i:j]
old = ("        } else {\n"
       "            output = *outputs.begin();\n"
       "        }\n")
new = ("        } else if (activeOnly && mMusicEffectOutput != AUDIO_IO_HANDLE_NONE\n"
       "                && outputs.count(mMusicEffectOutput) != 0) {\n"
       "            // ingres: tidak ada musik aktif (jeda ganti lagu): efek musik global tetap di\n"
       "            // output terakhir. AOSP memindahnya ke output pertama lalu kembali saat lagu baru\n"
       "            // mulai; efek Dolby yang dipindah bolak-balik ber-crossfade (kaset rusak).\n"
       "            output = mMusicEffectOutput;\n"
       "        } else {\n"
       "            output = *outputs.begin();\n"
       "        }\n")
if body.count(old) != 1 or "outputSpatializer" not in body:
    sys.exit("selectOutputForMusicEffects tidak cocok")
open(p, "w").write(s[:i] + body.replace(old, new) + s[j:])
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
# Efek per aplikasi (JamesDSP) di aplikasi yang dijeda membisukan aplikasi lain (log hdrsuara
# 21/12/2026: YouTube Music dijeda, video YouTube bisu; YouTube Music ditutup, video bersuara).
# Rantai efek sesi aplikasi tetap diproses selama track-nya masih ada walau dijeda. Efek terakhir
# di rantai itu harus MENAMBAHKAN hasilnya ke buffer campuran (EFFECT_BUFFER_ACCESS_ACCUMULATE),
# tetapi JamesDSP selalu MENIMPA. Saat aplikasi dijeda, efek volume Qualcomm ikut dilepas sehingga
# JamesDSP jadi efek terakhir, lalu tiap siklus menimpa campuran dengan keheningan; sesi dengan
# nomor lebih kecil diproses paling akhir, jadi aplikasi lain ikut bisu. Rantai efek sesi yang
# semua track-nya dijeda/berhenti kini tidak diproses (tidak ada suara yang perlu diolah). Ekor efek
# setelah track dilepas tetap seperti AOSP.
AF_FX=frameworks/av/services/audioflinger/Effects.cpp
AF_FX_MARK="ingres: sesi dijeda"
unpatch_paused_session_fx() {
    grep -qs "$AF_FX_MARK" "$AF_FX" && git -C frameworks/av checkout -q -- "${AF_FX#frameworks/av/}" 2>/dev/null
    return 0
}
fix_paused_session_fx() {
    [ -f "$AF_FX" ] || return 0   # source belum disinkron
    unpatch_paused_session_fx
    if python3 - "$AF_FX" "$AF_FX_MARK" <<'PY'
import sys
p, mark = sys.argv[1], sys.argv[2]
s = open(p).read()
old = ("        if (!tracksOnSession && mTailBufferCount == 0) {\n"
       "            doProcess = false;\n"
       "        }\n")
new = old + (
       "        // %s: semua track sesi ini dijeda/berhenti, tidak ada yang diolah. Efek\n"
       "        // terakhir yang mengabaikan EFFECT_BUFFER_ACCESS_ACCUMULATE (JamesDSP) akan\n"
       "        // menimpa campuran thread dengan keheningan dan membisukan aplikasi lain.\n"
       "        if (tracksOnSession && activeTrackCnt() == 0) {\n"
       "            doProcess = false;\n"
       "        }\n") % mark
i = s.find("void EffectChain::process_l()")
j = s.find("\n}\n", i)
if i < 0 or j < 0 or s[i:j].count(old) != 1:
    sys.exit("EffectChain::process_l tidak cocok")
open(p, "w").write(s[:i] + s[i:j].replace(old, new) + s[j:])
PY
    then
        info "Tambalan: efek aplikasi yang dijeda tidak lagi membisukan aplikasi lain (JamesDSP)"
    else
        unpatch_paused_session_fx
        err "Efek sesi dijeda: Effects.cpp berubah, tambalan dilewati (ROM tetap bisa di-build)"
    fi
    return 0
}
# Sakelar Audio Spasial (Setelan > Suara > Audio Spasial: Speaker ponsel, Headphone berkabel, dan
# sakelar di detail perangkat Bluetooth) dipakai sebagai pemilih profil Dolby. Audio spasial stereo
# dimatikan (ro.audio.stereo_spatialization_enabled=false, bunyi kaset rusak saat next lagu), jadi
# sakelar ini tidak terasa untuk lagu stereo. Aplikasi Dolby (DolbyEffectService) kini mengikuti
# status audio spasial perangkat keluaran yang aktif: ON = profil Dynamic + bass penuh, OFF = profil
# Music (profil dax-default.xml). Hanya saat status berubah (sakelar digeser atau ganti keluaran),
# jadi pilihan profil manual di aplikasi Dolby tetap dipakai sampai sakelar/keluaran berubah.
DOLBY_SW_SVC="hardware/dolby/LunarisDolby/src/org/lunaris/dolby/service/DolbyEffectService.kt"
unpatch_dolby_spatial_switch() {
    git -C hardware/dolby checkout -q -- "${DOLBY_SW_SVC#hardware/dolby/}" 2>/dev/null || true
}
fix_dolby_spatial_switch() {
    [ -f "$DOLBY_SW_SVC" ] || return 0   # bukan Dolby Lunaris
    unpatch_dolby_spatial_switch
    if python3 - "$DOLBY_SW_SVC" <<'PY'
import sys
p = sys.argv[1]
# Source Dolby memakai akhir baris CRLF: dibaca apa adanya, ditulis kembali dengan akhir baris asli.
raw = open(p, newline="").read()
eol = "\r\n" if "\r\n" in raw else "\n"
s = raw.replace("\r\n", "\n")
if "syncSpatialProfile" in s:
    sys.exit(0)
edits = [
    ("import android.media.AudioPlaybackConfiguration\n",
     "import android.media.AudioPlaybackConfiguration\n"
     "import android.media.Spatializer\n"),
    ("    private var previousActiveDevice: AudioDeviceInfo? = null\n",
     "    private var previousActiveDevice: AudioDeviceInfo? = null\n"
     "\n"
     "    // ingres: sakelar Audio Spasial (Setelan > Suara) dipakai sebagai pemilih profil Dolby.\n"
     "    // Audio spasial stereo dimatikan (kaset rusak saat next lagu), jadi sakelar ini kini memilih\n"
     "    // profil: ON = Dynamic + bass penuh, OFF = Music. Hanya saat status berubah.\n"
     "    private val spatialPrefs: SharedPreferences by lazy {\n"
     "        getSharedPreferences(\"ingres_spatial_switch\", Context.MODE_PRIVATE)\n"
     "    }\n"
     "    private var spatializer: Spatializer? = null\n"
     "    private val spatialSyncRunnable = Runnable { syncSpatialProfile() }\n"
     "    private val spatialListener = object : Spatializer.OnSpatializerStateChangedListener {\n"
     "        override fun onSpatializerEnabledChanged(spat: Spatializer, enabled: Boolean) {\n"
     "            scheduleSpatialSync()\n"
     "        }\n"
     "\n"
     "        override fun onSpatializerAvailableChanged(spat: Spatializer, available: Boolean) {\n"
     "            scheduleSpatialSync()\n"
     "        }\n"
     "    }\n"),
    ("        audioManager.registerAudioPlaybackCallback(playbackCallback, handler)\n",
     "        audioManager.registerAudioPlaybackCallback(playbackCallback, handler)\n"
     "        try {\n"
     "            spatializer = audioManager.spatializer.also {\n"
     "                it.addOnSpatializerStateChangedListener(mainExecutor, spatialListener)\n"
     "            }\n"
     "            scheduleSpatialSync()\n"
     "        } catch (e: Exception) {\n"
     "            Log.w(TAG, \"Audio Spasial tidak tersedia untuk profil Dolby\", e)\n"
     "        }\n"),
    ("    private fun getCurrentOutputDevice(): AudioDeviceInfo? {\n",
     "    private fun scheduleSpatialSync() {\n"
     "        handler.removeCallbacks(spatialSyncRunnable)\n"
     "        handler.postDelayed(spatialSyncRunnable, SPATIAL_SYNC_DELAY_MS)\n"
     "    }\n"
     "\n"
     "    private fun syncSpatialProfile() {\n"
     "        val spat = spatializer ?: return\n"
     "        val on = try {\n"
     "            if (spat.immersiveAudioLevel == Spatializer.SPATIALIZER_IMMERSIVE_LEVEL_NONE) return\n"
     "            spat.isEnabled && spat.isAvailable\n"
     "        } catch (e: Exception) {\n"
     "            Log.w(TAG, \"Gagal membaca status Audio Spasial\", e)\n"
     "            return\n"
     "        }\n"
     "        val state = if (on) 1 else 0\n"
     "        if (spatialPrefs.getInt(KEY_SPATIAL_STATE, -1) == state) return\n"
     "        try {\n"
     "            if (on) {\n"
     "                repository.setCurrentProfile(PROFILE_DYNAMIC)\n"
     "                repository.setBassLevel(PROFILE_DYNAMIC, FULL_BASS_LEVEL)\n"
     "            } else {\n"
     "                repository.setCurrentProfile(PROFILE_MUSIC)\n"
     "            }\n"
     "            repository.applySavedState()\n"
     "            spatialPrefs.edit().putInt(KEY_SPATIAL_STATE, state).apply()\n"
     "            Log.i(TAG, if (on) \"Audio Spasial ON: profil Dynamic + bass penuh\"\n"
     "                else \"Audio Spasial OFF: profil Music\")\n"
     "        } catch (e: Exception) {\n"
     "            Log.w(TAG, \"Gagal mengatur profil Dolby dari Audio Spasial\", e)\n"
     "        }\n"
     "    }\n"
     "\n"
     "    private fun getCurrentOutputDevice(): AudioDeviceInfo? {\n"),
    ("        audioManager.unregisterAudioPlaybackCallback(playbackCallback)\n",
     "        audioManager.unregisterAudioPlaybackCallback(playbackCallback)\n"
     "        try {\n"
     "            spatializer?.removeOnSpatializerStateChangedListener(spatialListener)\n"
     "        } catch (e: Exception) {\n"
     "            Log.w(TAG, \"Gagal melepas listener Audio Spasial\", e)\n"
     "        }\n"),
    ("        private const val TAG = \"DolbyEffectService\"\n",
     "        private const val TAG = \"DolbyEffectService\"\n"
     "        private const val KEY_SPATIAL_STATE = \"spatial_state\"\n"
     "        private const val SPATIAL_SYNC_DELAY_MS = 800L\n"
     "        private const val PROFILE_DYNAMIC = 0\n"
     "        private const val PROFILE_MUSIC = 2\n"
     "        private const val FULL_BASS_LEVEL = 100\n"),
]
for old, new in edits:
    if s.count(old) != 1:
        sys.exit("DolbyEffectService tidak cocok: " + old.strip())
    s = s.replace(old, new)
open(p, "w", newline="").write(s.replace("\n", eol))
PY
    then
        info "Tambalan: sakelar Audio Spasial memilih profil Dolby (ON Dynamic + bass penuh, OFF Music)"
    else
        unpatch_dolby_spatial_switch
        err "Sakelar Audio Spasial: source aplikasi Dolby berubah, tambalan dilewati (ROM tetap bisa di-build)"
    fi
    return 0
}
# Dolby ROM A17 (bawaan, DOLBY_A17=1) di Lunaris A16: sepolicy hardware/dolby Gurinbone sony-A17-test juga
# memberi izin ke platform_app_36, domain baru Android 17 untuk aplikasi platform bertarget SDK < 37.
# Android 16 tidak punya domain itu -> checkpolicy gagal "unknown type platform_app_36" (log build
# 20/12/2026). Baris platform_app_36 dibuang bila system/sepolicy ROM ini tidak mengenalnya; izin
# yang sama untuk platform_app tetap ada (Dolby A16 memakai domain itu).
DOLBY_SEP_DIR=hardware/dolby/sepolicy
unpatch_dolby_a17_sepolicy() {
    [ -d "$DOLBY_SEP_DIR" ] || return 0
    grep -rqs 'ingres: platform_app_36' "$DOLBY_SEP_DIR" \
        && git -C hardware/dolby checkout -q -- sepolicy 2>/dev/null
    return 0
}
fix_dolby_a17_sepolicy() {
    unpatch_dolby_a17_sepolicy
    [ -d "$DOLBY_SEP_DIR" ] || return 0
    grep -rqsw platform_app_36 "$DOLBY_SEP_DIR" || return 0
    grep -rqsw platform_app_36 system/sepolicy/public system/sepolicy/private && return 0
    local f n=0
    while IFS= read -r f; do
        sed -i 's|^\([^#]*\bplatform_app_36\b.*\)$|# ingres: platform_app_36 tidak ada di Android 16: \1|' "$f"
        n=$((n + 1))
    done < <(grep -rlw platform_app_36 "$DOLBY_SEP_DIR" --include='*.te')
    if grep -rhv '^#' "$DOLBY_SEP_DIR" --include='*.te' | grep -qw platform_app_36; then
        err "Dolby A17: platform_app_36 masih ada di sepolicy hardware/dolby (build akan gagal)"
    else
        info "Tambalan: sepolicy Dolby A17 tanpa platform_app_36 (domain Android 17), $n file"
    fi
    return 0
}
# JamesDSP (bawaan Lunaris sejak 21/12/2026, DOLBY=0): hardware/dolby tidak disinkron, device.mk
# memasang JamesDSP (vendor/JamesDSP) tanpa Dolby dan tanpa Audio Spasial.
# - audio_effects.xml sm8450-common: entri Dolby (libswdap/libdlbvol tidak ada) dibuang, supaya
#   tidak ada efek musik Dolby yang gagal dibuat di setiap lagu.
# - Aplikasi JamesDSP (APK prebuilt): ikon di layar aplikasi disembunyikan (dibuka dari Ingres Parts >
#   Fitur lain): kategori LAUNCHER di AndroidManifest diganti nama dengan panjang sama. File preset
#   ingres (convolver Dolby Surround, DDC MONSTER DNA) ditanam sebagai aset; JamesDSP menyalinnya
#   sendiri ke foldernya setiap dibuka bila belum ada. Build menandatangani ulang APK (platform).
# Folder project bisa kosong/berkurang walau git-nya masih ada; repo sync tidak memulihkan berkas
# yang terhapus (HEAD sudah benar). Pulihkan dari git, bila masih kurang hapus lalu sync ulang.
repair_checkout() {   # repair_checkout <folder project> <berkas wajib>
    local dir="$1" need="$2"
    [ -f "$need" ] && return 0
    if [ -e "$dir/.git" ]; then
        git -C "$dir" checkout -f -q HEAD -- . 2>/dev/null || true
        [ -f "$need" ] && { info "Berkas $dir yang hilang dipulihkan dari git"; return 0; }
    fi
    info "Mengambil ulang $dir"
    rm -rf "${dir:?}"
    repo sync -c --force-sync "$dir" || true
    [ -f "$need" ]
}
JDSP_APK=vendor/JamesDSP/proprietary/system/app/JamesDSPManager/JamesDSPManagerThePBone.apk
JDSP_ASSETS=device/xiaomi/ingres/configs/jamesdsp/assets
JDSP_FX_MARK="ingres: Dolby dibuang (JamesDSP)"
unpatch_jamesdsp() {
    local d
    [ -f "$JDSP_APK" ] && git -C vendor/JamesDSP checkout -q -- "${JDSP_APK#vendor/JamesDSP/}" 2>/dev/null
    rm -f "$JDSP_APK.tmp"
    for d in $SPATIAL_CFG_DIRS; do
        grep -qs "$JDSP_FX_MARK" "$d/audio_effects.xml" \
            && git -C "$d" checkout -q -- audio_effects.xml 2>/dev/null
    done
    return 0
}
fix_jamesdsp() {
    unpatch_jamesdsp
    [ -f hardware/dolby/dolby.mk ] && return 0     # mode Dolby (DOLBY=1)
    repair_checkout vendor/JamesDSP "$JDSP_APK" || { err "JamesDSP: vendor/JamesDSP belum disinkron, dilewati"; return 0; }
    local d fx=""
    for d in $SPATIAL_CFG_DIRS; do
        [ -f "$d/audio_effects.xml" ] && { fx="$d/audio_effects.xml"; break; }
    done
    if [ -n "$fx" ] && python3 - "$fx" "$JDSP_FX_MARK" <<'PY'
import re
import sys
import xml.dom.minidom

p, mark = sys.argv[1], sys.argv[2]
s = open(p).read()
n = len(re.findall(r"<!--\s*DOLBY[^>]*-->", s))
s = re.sub(r"[ \t]*<!--\s*DOLBY DAP[^>]*-->.*?<!--\s*DOLBY END\s*-->[ \t]*\n", "", s, flags=re.S)
s = re.sub(r"[^\n]*<!--\s*DOLBY ADD\s*-->[^\n]*\n", "", s)
if n == 0 or re.search(r"libswdap|libdlbvol|dlb_music_listener", s):
    sys.exit("entri Dolby di audio_effects.xml tidak dikenali")
s = s.replace("<libraries>", "<!-- %s -->\n    <libraries>" % mark, 1)
xml.dom.minidom.parseString(s.encode())
open(p, "w").write(s)
PY
    then
        info "Tambalan: entri Dolby dibuang dari ${fx#device/xiaomi/} (JamesDSP)"
    else
        err "JamesDSP: entri Dolby di audio_effects.xml tidak bisa dibuang (efek Dolby gagal dibuat, suara tetap jalan)"
    fi
    if [ -d "$JDSP_ASSETS" ] && python3 - "$JDSP_APK" "$JDSP_ASSETS" <<'PY'
import hashlib
import os
import re
import struct
import sys
import zipfile
import zlib

apk, assets = sys.argv[1], sys.argv[2]
OLD = "android.intent.category.LAUNCHER".encode("utf-16-le")
NEW = "android.intent.category.NOLAUNCH".encode("utf-16-le")  # panjang sama: string pool tetap
src = zipfile.ZipFile(apk)
man = src.read("AndroidManifest.xml")
if man.count(OLD) != 1:
    sys.exit("AndroidManifest JamesDSP tidak dikenali (kategori LAUNCHER)")
man = man.replace(OLD, NEW)


def quiet_toast(dex):
    """Buang toast debug "JDSP load fail (session=...)" di RootSessionDatabase.createSession.

    Track jalur cepat/direct (suara game, mis. Mobile Legends) memang ditolak AudioFlinger untuk
    efek software; suaranya tetap keluar tanpa efek. Panggilan toast$default (void) diganti nop.
    """
    u4 = lambda o: struct.unpack_from("<I", dex, o)[0]

    def string(i):
        o = u4(u4(0x3C) + 4 * i)
        while dex[o] & 0x80:             # panjang utf16 (uleb128)
            o += 1
        return dex[o + 1:dex.index(b"\0", o + 1)]

    want = b"JDSP load fail (session="
    ids = [i for i in range(u4(0x38)) if string(i) == want]
    if len(ids) != 1 or ids[0] > 0xFFFF:
        return None
    hits = []
    call = re.compile(rb"\x77\x06(..)\x03\x00\x11\x02", re.S)   # invoke-static/range {v3..v8}; return-object v2
    load = b"\x1a\x00" + struct.pack("<H", ids[0])               # const-string v0
    at = dex.find(load, u4(0x6C))
    while at >= 0:
        for m in call.finditer(dex, at, at + 80):
            meth = u4(0x5C) + 8 * struct.unpack("<H", m.group(1))[0]
            if (at - m.start()) % 2 == 0 and string(u4(meth + 4)) == b"toast$default":
                hits.append(m.start())
        at = dex.find(load, at + 2)
    if len(hits) != 1:
        return None
    out = bytearray(dex)
    out[hits[0]:hits[0] + 6] = bytes(6)
    out[12:32] = hashlib.sha1(out[32:]).digest()
    out[8:12] = struct.pack("<I", zlib.adler32(out[12:]))
    return bytes(out)


quiet = {}
for n in src.namelist():
    if re.fullmatch(r"classes\d*\.dex", n):
        d = src.read(n)
        if b"JDSP load fail (session=" in d:
            d = quiet_toast(d)
            if d:
                quiet[n] = d
if len(quiet) != 1:
    quiet = {}
    print("[GAGAL] JamesDSP: toast 'JDSP load fail' tidak dikenali, dibiarkan (APK tetap dipakai)", file=sys.stderr)
extra = {}
for root, _, files in os.walk(assets):
    for f in sorted(files):
        full = os.path.join(root, f)
        extra["assets/" + os.path.relpath(full, assets).replace(os.sep, "/")] = open(full, "rb").read()
tmp = apk + ".tmp"
with zipfile.ZipFile(tmp, "w") as out:
    for info in src.infolist():
        if info.filename in extra:
            continue
        data = man if info.filename == "AndroidManifest.xml" else quiet.get(info.filename) or src.read(info)
        zi = zipfile.ZipInfo(info.filename, info.date_time)
        zi.compress_type = info.compress_type        # .so tetap tidak dikompres (extractNativeLibs=false)
        zi.external_attr = info.external_attr
        out.writestr(zi, data)
    for name, data in extra.items():
        zi = zipfile.ZipInfo(name, (2026, 11, 1, 22, 20, 0))
        zi.compress_type = zipfile.ZIP_DEFLATED
        out.writestr(zi, data)
src.close()
os.replace(tmp, apk)
PY
    then
        info "Tambalan: JamesDSP tanpa ikon di layar aplikasi (buka dari Ingres Parts), tanpa toast 'JDSP load fail' di game + file preset ingres"
    else
        err "JamesDSP: APK tidak bisa ditambal (ikon tetap muncul di layar aplikasi)"
        unpatch_jamesdsp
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
# Game Space bawaan Lunaris ("Ruang Game", io.chaldeaprjkt.gamespace) dibuang: mode game, crosshair,
# dan Game Toolbox sudah diurus Ingres Parts, jadi tidak ada dua aplikasi game yang bertumpuk. Entri
# "Gaming mode" di Setelan Lunaris (Singularity) yang membuka Game Space ikut dibuang supaya Setelan
# tidak force close saat diketuk. GAMESPACE=1 = Game Space tetap dipasang.
LUN_PKGS_MK=vendor/lineage/config/lunaris.mk
LUN_MISC_XML=packages/apps/Singularity/res/xml/lunaris_settings_miscellaneous.xml
unpatch_gamespace() {
    git -C vendor/lineage checkout -q -- config/lunaris.mk 2>/dev/null || true
    git -C packages/apps/Singularity checkout -q -- res/xml/lunaris_settings_miscellaneous.xml 2>/dev/null || true
}
drop_gamespace() {
    unpatch_gamespace
    [ "${GAMESPACE:-0}" = 1 ] && return 0
    [ -f "$LUN_PKGS_MK" ] || return 0   # source belum disinkron
    if ! grep -q '^[[:space:]]*GameSpace[[:space:]]*\\$' "$LUN_PKGS_MK"; then
        if grep -qw 'GameSpace' "$LUN_PKGS_MK"; then
            err "Game Space tidak bisa dibuang otomatis (susunan $LUN_PKGS_MK berubah), dilewati"
        fi
        return 0
    fi
    if [ -f "$LUN_MISC_XML" ] && grep -q 'io.chaldeaprjkt.gamespace' "$LUN_MISC_XML"; then
        if ! python3 - "$LUN_MISC_XML" <<'PY'
import re, sys
p = sys.argv[1]
s = open(p).read()
new, n = re.subn(r'\n *<!-- Gaming mode -->\n *<Preference\s+android:key="gaming_mode".*?</Preference>\n',
                 "\n", s, flags=re.S)
if n != 1 or "io.chaldeaprjkt.gamespace" in new:
    sys.exit(1)
open(p, "w").write(new)
PY
        then
            unpatch_gamespace
            err "Game Space tidak dibuang: entri Gaming mode di Setelan Lunaris tidak dikenali"
            return 0
        fi
    fi
    sed -i '/^[[:space:]]*GameSpace[[:space:]]*\\$/d' "$LUN_PKGS_MK"
    info "Tambalan: Game Space bawaan (Ruang Game) dibuang, mode game diurus Ingres Parts"
    return 0
}
# Dolby rapi di Ingres Parts: ikon peluncur dan entri Setelan > Suara aplikasi Dolby dipindah ke
# activity-alias LauncherEntry/SettingsEntry yang disembunyikan Ingres Parts (EntryPoints). Dolby
# dibuka dari Ingres Parts > Fitur lain atau tekan lama ubin Dolby di QS. DOLBY_ICON=1 = seperti asli.
DOLBY_MANIFESTS="LunarisDolby/AndroidManifest.xml dolby/AndroidManifest.xml"
unpatch_dolby_entries() {
    local f
    for f in $DOLBY_MANIFESTS; do
        git -C hardware/dolby checkout -q -- "$f" 2>/dev/null || true
    done
}
fix_dolby_entries() {
    unpatch_dolby_entries
    [ "${DOLBY_ICON:-0}" = 1 ] && return 0
    local f patched=0
    for f in $DOLBY_MANIFESTS; do
        [ -f "hardware/dolby/$f" ] || continue
        if python3 - "hardware/dolby/$f" <<'PY'
import re
import sys
import xml.dom.minidom

# Ikon peluncur dan entri Setelan > Suara milik aplikasi Dolby (org.lunaris.dolby) dipindah ke
# activity-alias LauncherEntry / SettingsEntry. Ingres Parts menyembunyikan alias itu (EntryPoints)
# sehingga Dolby dibuka dari Ingres Parts > Fitur lain, tanpa ikon ganda di layar utama.
p = sys.argv[1]
s = open(p).read()
if "org.lunaris.dolby" not in s:
    sys.exit("bukan manifest Dolby org.lunaris.dolby")
if ".ui.LauncherEntry" in s:
    sys.exit(0)  # sudah memakai alias

m = re.search(r'( *)<activity\s+android:name="\.ui\.DolbyActivity".*?</activity>\n', s, re.S)
if not m:
    sys.exit("DolbyActivity tidak ditemukan")
act = m.group(0)
ind = m.group(1)

launcher = re.search(r' *<intent-filter>\s*<action android:name="android\.intent\.action\.MAIN"\s*/>\s*'
                     r'<category android:name="android\.intent\.category\.LAUNCHER"\s*/>\s*</intent-filter>\n', act)
ia = re.search(r' *<action android:name="com\.android\.settings\.action\.IA_SETTINGS"\s*/>\n', act)
metas = re.findall(r' *<meta-data\s+android:name="com\.android\.settings\.[^"]+"\s+android:value="[^"]*"\s*/>\n', act)
if not launcher or not ia or not metas:
    sys.exit("susunan DolbyActivity berubah")

new_act = act.replace(launcher.group(0), "").replace(ia.group(0), "")
for meta in metas:
    new_act = new_act.replace(meta, "")
# intent-filter yang jadi kosong (hanya berisi IA_SETTINGS) dibuang
new_act = re.sub(r' *<intent-filter>\s*</intent-filter>\n', "", new_act)

inner = ind + "    "
meta_lines = "".join(inner + re.sub(r'\s+', ' ', mt.strip()) + "\n" for mt in metas)
aliases = (
    f"{ind}<!-- ingres: ikon peluncur dan entri Setelan dipindah ke alias; Ingres Parts menyembunyikannya\n"
    f"{ind}     dan membuka Dolby dari menu Fitur lain. -->\n"
    f'{ind}<activity-alias\n'
    f'{inner}android:name=".ui.SettingsEntry"\n'
    f'{inner}android:targetActivity=".ui.DolbyActivity"\n'
    f'{inner}android:label="@string/dolby_title"\n'
    f'{inner}android:exported="true">\n'
    f'{inner}<intent-filter>\n'
    f'{inner}    <action android:name="com.android.settings.action.IA_SETTINGS" />\n'
    f'{inner}</intent-filter>\n'
    f'{meta_lines}'
    f'{ind}</activity-alias>\n'
    f'{ind}<activity-alias\n'
    f'{inner}android:name=".ui.LauncherEntry"\n'
    f'{inner}android:targetActivity=".ui.DolbyActivity"\n'
    f'{inner}android:label="@string/dolby_title"\n'
    f'{inner}android:exported="true">\n'
    f'{inner}<intent-filter>\n'
    f'{inner}    <action android:name="android.intent.action.MAIN" />\n'
    f'{inner}    <category android:name="android.intent.category.LAUNCHER" />\n'
    f'{inner}</intent-filter>\n'
    f'{ind}</activity-alias>\n'
)
s = s.replace(act, new_act + aliases)
xml.dom.minidom.parseString(s.encode())  # harus tetap XML yang sah
open(p, "w").write(s)
PY
        then
            patched=1
        else
            git -C hardware/dolby checkout -q -- "$f" 2>/dev/null || true
            err "Dolby: susunan $f berubah, ikon Dolby dibiarkan"
        fi
    done
    [ "$patched" = 1 ] && info "Tambalan: ikon dan entri Setelan Dolby dirapikan ke Ingres Parts"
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
    # audio_effects.xml dipakai bersama audio spasial (Dolby) dan JamesDSP: kembalikan dulu
    # tambalan JamesDSP sebelum audio spasial menambal, supaya berganti mode tidak saling hapus.
    unpatch_jamesdsp
    fix_dv_cfg
    fix_aod_fade
    fix_slider_haptics
    drop_gamespace
    fix_dolby_entries
    fix_dolby_vision
    fix_gamekey
    fix_launcher3_bubble
    fix_gboard
    fix_dax
    fix_spatial_audio
    fix_spatializer_engine
    fix_music_effect_output
    fix_spatial_upmix
    fix_paused_session_fx
    fix_homepage_parts
    fix_jdsp_notif_fixed
    fix_status_bar_rows
    fix_per_app_dpi
    fix_bubbles
    fix_brightness_ramp
    fix_brightness_curve
    fix_call_multi_audio
    fix_dolby_spatial_switch
    fix_dolby_a17_sepolicy
    fix_jamesdsp
    fix_glass_fx
}

# ------------------------------------------------------------------ sync
# Bawaan (DOLBY_A17=1): hardware/dolby Gurinbone sony-A17-test + aplikasi LunarisDolby dari
# packages/apps/DolbyUI (sama dengan RROS/EvoX/LOS24): audio spasial stereo menyala dan next lagu
# tanpa kaset rusak (diuji 20/12/2026). device.mk mengenali mode ini dari adanya DolbyUI.
# DOLBY_A17=0: local manifest tetap Ghosuto 16 dan DolbyUI dibuang oleh repo sync.
set_dolby_manifest() {   # set_dolby_manifest <lunaris.xml>
    if [ "${DOLBY:-0}" != 1 ]; then
        python3 - "$1" <<'PY' || return 1
import re
import sys
import xml.dom.minidom

p = sys.argv[1]
s = open(p).read()
pat = re.compile(r'^[ \t]*<project path="hardware/dolby"[^>]*/>\n', re.M)
if len(pat.findall(s)) != 1:
    sys.exit("baris hardware/dolby di local manifest tidak dikenali")
s = pat.sub(lambda m: '  <!-- JamesDSP (bawaan): tanpa Dolby dan Audio Spasial. DOLBY=1 = pakai Dolby -->\n', s)
xml.dom.minidom.parseString(s.encode())
open(p, "w").write(s)
PY
        info "JamesDSP: Dolby dan Audio Spasial tidak dipasang (DOLBY=1 = pakai Dolby)"
        return 0
    fi
    if [ "${DOLBY_A17:-1}" != 1 ]; then
        info "DOLBY_A17=0: Dolby Ghosuto 16 (bawaan asli Lunaris), audio spasial stereo mati"
        return 0
    fi
    python3 - "$1" <<'PY' || return 1
import re
import sys
import xml.dom.minidom

p = sys.argv[1]
s = open(p).read()
pat = re.compile(r'^[ \t]*<project path="hardware/dolby"[^>]*/>\n', re.M)
if len(pat.findall(s)) != 1 or 'path="packages/apps/DolbyUI"' in s:
    sys.exit("baris hardware/dolby di local manifest tidak dikenali")
new = ('  <!-- Dolby ROM A17 (RROS/EvoX/LOS24): audio spasial stereo (DOLBY_A17=0 = Ghosuto 16) -->\n'
       '  <project path="hardware/dolby" name="Gurinbone/hardware_dolby" remote="gh" revision="sony-A17-test" />\n'
       '  <project path="packages/apps/DolbyUI" name="kingD2N/packages_apps_DolbyUI" remote="gh" revision="main" />\n')
s = pat.sub(lambda m: new, s)
xml.dom.minidom.parseString(s.encode())
open(p, "w").write(s)
PY
    info "Dolby ROM A17 (Gurinbone sony-A17-test + DolbyUI), audio spasial stereo menyala (DOLBY_A17=0 = Ghosuto 16)"
}

# Kunci sementara (local_manifests/lunaris-pin.xml): dipakai hanya selama frameworks/base Lunaris
# masih di commit yang tertulis di berkas itu. Begitu Lunaris menyusul, kuncinya dilepas sendiri.
# PIN=0 = jangan dipakai.
pin_lunaris() {
    local dst=.repo/local_manifests/lunaris-pin.xml tmp want now n
    rm -f "$dst"
    [ "${PIN:-1}" = 1 ] || return 0
    tmp=$(mktemp) || return 0
    curl -fsSL -o "$tmp" "$PIN_URL" 2>/dev/null || { rm -f "$tmp"; return 0; }
    want=$(sed -n 's/^ *frameworks_base: \([0-9a-f]\{40\}\) *$/\1/p' "$tmp" | head -n 1)
    for n in 1 2 3; do
        now=$(git ls-remote https://github.com/Lunaris-AOSP/frameworks_base "refs/heads/$ROM_BRANCH" 2>/dev/null | cut -f1)
        [ -n "$now" ] && break
        sleep 5
    done
    if [ -n "$want" ] && [ "$now" = "$want" ]; then
        cp -f "$tmp" "$dst"
        info "frameworks/base Lunaris belum disusul: $(grep -c '<extend-project' "$dst") repo ditahan di versi yang cocok"
    fi
    rm -f "$tmp"
    return 0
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
        [ -e "$f" ] && [ "$(basename "$f")" != lunaris.xml ] && [ "$(basename "$f")" != lunaris-pin.xml ] && mv -f "$f" "$f.bak" && info "Menyingkirkan $(basename "$f")"
    done
    curl -fsSL -o .repo/local_manifests/lunaris.xml "$MANIFEST_URL" || { err "Gagal unduh local manifest"; exit 1; }
    set_dolby_manifest .repo/local_manifests/lunaris.xml || { err "Gagal mengatur Dolby/JamesDSP di local manifest"; exit 1; }
    pin_lunaris

    # sisa percobaan lama: folder ingres/xiaomi yang bukan hasil repo ini bikin
    # "unsupported checkout state" dan Android.bp lama (vendor common salah versi)
    reset_project() {
        local rel="${1#"$SRC"/}"; rel="${rel%/.git}"; rel="${rel%/}"
        case "$rel" in ""|/*|*..*) return ;; esac
        info "Menghapus checkout lama: $rel"
        rm -rf "${SRC:?}/$rel" "${SRC:?}/.repo/projects/$rel.git"
    }

    unpatch_source
    # hardware/dolby berganti repo (Ghosuto <-> Gurinbone, DOLBY_A17): checkout dan gitdir
    # lama dibuat ulang dulu supaya sync tidak gagal "is different in" (objek git tetap dipakai).
    local want_dolby=Ghosuto/hardware_dolby
    [ "${DOLBY_A17:-1}" = 1 ] && want_dolby=Gurinbone/hardware_dolby
    if [ "${DOLBY:-0}" = 1 ] && [ -d .repo/projects/hardware/dolby.git ] \
        && ! git --git-dir=.repo/projects/hardware/dolby.git config --get-regexp '^remote\..*\.url$' 2>/dev/null | grep -q "$want_dolby"; then
        info "Dolby berganti ke $want_dolby"
        reset_project hardware/dolby
    fi
    local n rc synced=0 cfail d slog="$HOME/sync-lunaris.log"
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
    fix_kernel_headers
    local variant_list v
    case "$VARIANT" in
        both|2|semua) variant_list="user userdebug" ;;
        user|userdebug|eng) variant_list="$VARIANT" ;;
        *) err "VARIANT tidak dikenal: $VARIANT (pakai: user | userdebug | eng | both)"; exit 1 ;;
    esac
    info "Varian build: $variant_list"
    setup_signing
    set +u   # envsetup.sh / lunch memakai variabel yang belum diisi
    local start rc
    start=$(date +%s)
    info "ROM: $ROM_NAME"
    if [ "${DECRYPT:-1}" = 0 ]; then export TARGET_DECRYPTED_DATA=false; info "/data terenkripsi"; else export TARGET_DECRYPTED_DATA=true; info "/data tanpa enkripsi (decrypt)"; fi
    # shellcheck disable=SC1091
    source build/envsetup.sh >/dev/null

    local gms_list g
    case "${GAPPS:-1}" in
        both|2|semua) gms_list="true false" ;;
        0|vanilla)    gms_list="false" ;;
        *)            gms_list="true" ;;
    esac
    mkdir -p "$HASIL_DIR"
    for v in $variant_list; do
        for g in $gms_list; do
            build_variant "$g" "$jobs" "$v"
        done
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

# Build satu varian: $1 = true (GApps) / false (vanilla), $2 = jumlah job,
# $3 = user / userdebug / eng
build_variant() {
    local gms="$1" jobs="$2" variant="$3" rc vstart name
    vstart=$(date +%s)
    export WITH_GMS="$gms"
    if [ "$gms" = true ]; then name="GApps (GMS)"; else name="vanilla (tanpa GApps)"; fi
    name="$name $variant"
    info "Build $name"
    lunch "lineage_ingres-bp4a-$variant" || { err "lunch lineage_ingres-bp4a-$variant gagal (cek local manifest / sync)"; exit 1; }
    # GApps <-> vanilla atau user <-> userdebug: file varian lama masih tertinggal
    # di out/ dan ikut masuk zip kalau tidak dibersihkan -> installclean saat berganti
    if [ -f .gms-ingres ] && [ "$(cat .gms-ingres)" != "$gms $variant" ]; then
        info "Varian berganti ($(cat .gms-ingres) -> $gms $variant): installclean dulu"
        m installclean >/dev/null 2>&1 || true
    fi
    echo "$gms $variant" > .gms-ingres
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
        echo "Setelah source ditambal, lanjutkan dengan: bash $SCRIPT"
        exit 1
    fi

    local p="out/target/product/ingres" zip tag
    if [ "$gms" = true ]; then tag=GMS; else tag=VANILLA; fi
    zip=$(ls -t "$p"/Lunaris-AOSP-*-"$tag"-*.zip 2>/dev/null | newest_zip)
    [ -n "$zip" ] || zip=$(ls -t "$p"/*.zip 2>/dev/null | grep -v -e target_files -e '-ota' | newest_zip)
    [ -n "$zip" ] || { err "Build selesai tapi zip tidak ditemukan"; exit 1; }
    # nama zip/img user dan userdebug bisa sama -> selain user diberi akhiran varian
    local sfx="" out img
    [ "$variant" = user ] || sfx="-$variant"
    out="$(basename "$zip")"
    case "$out" in *"$variant"*|*"${variant^^}"*) ;; *) out="${out%.zip}$sfx.zip" ;; esac
    clean_old_hasil
    cp "$zip" "$HASIL_DIR/$out" || { err "Gagal menyalin zip ke $HASIL_DIR"; exit 1; }
    for img in boot dtbo vendor_boot recovery; do
        [ -f "$p/$img.img" ] && cp "$p/$img.img" "$HASIL_DIR/$img$sfx.img"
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
