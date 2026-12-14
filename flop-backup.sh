#!/usr/bin/env bash
# flop-backup.sh — buat file backup keystore wallet FLOP (14 Des 2026)
#
# Bos memilih password backup sendiri (diketik diam-diam, tidak tampil,
# tidak masuk history, tidak disimpan script). Script membuat file backup
# terenkripsi dari keystore HP, memverifikasi alamatnya persis wallet kita,
# lalu MEMBUKTIKAN backup bisa dibuka dengan password itu sebelum bilang
# beres. Keystore HP tidak diubah sama sekali.

set -uo pipefail

ADDR="5EZHiwMhEJc976bainudcyx34fRwA9zJHTBmQKpEoCFFrJ38"
KS="$HOME/flop-wallet.json"
STAMP="$(date +%Y%m%d)"
OUT="$HOME/flop-backup-$STAMP.json"
TMP="$HOME/.flop-backup-cek-$$.json"

C_GREEN='\033[1;32m'; C_RED='\033[1;31m'; C_CYAN='\033[1;36m'; C_YEL='\033[1;33m'; C_OFF='\033[0m'

if ! command -v flop >/dev/null 2>&1; then
  printf '%bCLI flop belum terpasang: pkg install nodejs && npm i -g @flop-labs/cli@0.12.1%b\n' "$C_RED" "$C_OFF"
  exit 1
fi
if [ ! -f "$KS" ]; then
  printf '%b%s tidak ditemukan — berhenti.%b\n' "$C_RED" "$KS" "$C_OFF"
  exit 1
fi

printf '%b=== BACKUP WALLET FLOP ===%b\n' "$C_CYAN" "$C_OFF"
printf 'Wallet: %s\n\n' "$ADDR"
printf 'Bos akan diminta 2 password:\n'
printf '  1) password keystore HP sekarang\n'
printf '  2) password BACKUP baru pilihan Bos (bebas, catat di tempat aman)\n\n'

read -rsp "1) Password keystore HP: " PW_HP; echo
read -rsp "2) Password backup baru pilihan Bos: " PW_BK; echo
read -rsp "   Ulangi password backup: " PW_BK2; echo
if [ -z "$PW_BK" ] || [ "$PW_BK" != "$PW_BK2" ]; then
  unset PW_HP PW_BK PW_BK2
  printf '%bPassword backup kosong / tidak sama — berhenti, tidak ada yang berubah.%b\n' "$C_RED" "$C_OFF"
  exit 1
fi
if [ "${#PW_BK}" -lt 10 ]; then
  unset PW_HP PW_BK PW_BK2
  printf '%bPassword backup kependekan (min 10 karakter) — berhenti.%b\n' "$C_RED" "$C_OFF"
  exit 1
fi
export PW_HP PW_BK
unset PW_BK2

# 1) buat file backup terenkripsi password pilihan Bos
flop keys export "$KS" --source-password-env PW_HP \
  --out "$OUT" --password-env PW_BK
rc=$?
if [ $rc -ne 0 ] || [ ! -f "$OUT" ]; then
  unset PW_HP PW_BK
  rm -f "$OUT"
  printf '%bBuat backup gagal (rc=%d) — cek password keystore HP. Keystore HP utuh.%b\n' "$C_RED" "$rc" "$C_OFF"
  exit 1
fi
chmod 600 "$OUT"

# 2) alamat backup harus persis wallet kita
if ! flop keys inspect "$OUT" --json 2>/dev/null | grep -q "$ADDR"; then
  unset PW_HP PW_BK
  rm -f "$OUT"
  printf '%bAlamat backup tidak cocok — file dihapus. Lapor ke Potato.%b\n' "$C_RED" "$C_OFF"
  exit 1
fi

# 3) BUKTIKAN backup bisa dibuka: ekspor ulang dari file backup pakai
#    password backup, cek alamat, lalu hapus file cek
flop keys export "$OUT" --source-password-env PW_BK \
  --out "$TMP" --password-env PW_BK >/dev/null 2>&1
rc=$?
unset PW_HP PW_BK
if [ $rc -ne 0 ] || ! flop keys inspect "$TMP" --json 2>/dev/null | grep -q "$ADDR"; then
  rm -f "$TMP" "$OUT"
  printf '%bVerifikasi buka backup GAGAL — file dihapus, jangan dipakai. Lapor ke Potato.%b\n' "$C_RED" "$C_OFF"
  exit 1
fi
rm -f "$TMP"

printf '\n%b*** BACKUP BERES DAN TERBUKTI BISA DIBUKA ***%b\n' "$C_GREEN" "$C_OFF"
printf 'File: %s (%s byte)\n' "$OUT" "$(stat -c%s "$OUT" 2>/dev/null || wc -c < "$OUT")"

# 4) salin ke Download HP bila akses storage sudah dibuka
if [ -d "$HOME/storage/downloads" ]; then
  cp "$OUT" "$HOME/storage/downloads/"
  printf 'Salinan juga di folder Download HP: flop-backup-%s.json\n' "$STAMP"
else
  printf '%bFolder Download belum bisa diakses (jalankan termux-setup-storage sekali).%b\n' "$C_YEL" "$C_OFF"
fi

printf '\n%bLangkah Bos berikutnya (penting):%b\n' "$C_CYAN" "$C_OFF"
printf '  1. CATAT password backup di tempat aman (bukan di chat, bukan di HP yang sama saja)\n'
printf '  2. Simpan file backup di DUA tempat terpisah, misal: Download HP + Google Drive\n'
printf '  3. Hapus ZIP backup lama yang password-nya sudah lemah, kalau masih ada\n'
printf '  4. Kabari Potato: "backup beres" — tanpa menyebut password-nya\n'
