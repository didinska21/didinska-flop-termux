#!/usr/bin/env bash
# flop-buat-keystore.sh — buat keystore terenkripsi di HP dari backup wallet Bos
#
# Prasyarat: backup ZIP sudah di-unzip di folder home (~) sehingga ada
# ~/wallet.json. Script ini mengambil mnemonic dari file itu secara
# programatis (tidak ditampilkan, tidak diketik, tidak masuk history),
# membuat ~/flop-wallet.json terenkripsi dengan password pilihan Bos,
# memverifikasi alamatnya, lalu menghapus file polos hasil unzip.
# Mnemonic TIDAK PERNAH dicetak script ini. Jangan tempel mnemonic ke chat.

set -uo pipefail

ADDR="5EZHiwMhEJc976bainudcyx34fRwA9zJHTBmQKpEoCFFrJ38"
PLAIN="$HOME/wallet.json"
OUT="$HOME/flop-wallet.json"

C_GREEN='\033[1;32m'; C_YELLOW='\033[1;33m'; C_RED='\033[1;31m'
C_CYAN='\033[1;36m'; C_DIM='\033[2m'; C_OFF='\033[0m'

if ! command -v flop >/dev/null 2>&1; then
  printf '%bCLI flop belum terpasang. Jalankan sekali:%b\n  pkg install nodejs && npm i -g @flop-labs/cli@0.11.2\n' "$C_RED" "$C_OFF"
  exit 1
fi
if [ ! -f "$PLAIN" ]; then
  printf '%b%s tidak ditemukan.%b\nEkstrak dulu backup ZIP wallet di folder home (ZIP-nya AES, unzip biasa tidak bisa):\n  pkg install p7zip\n  cd ~ && 7z x flop-backup.zip\nlalu jalankan script ini lagi.\n' "$C_RED" "$PLAIN" "$C_OFF"
  exit 1
fi
if [ -e "$OUT" ]; then
  printf '%b%s sudah ada — script berhenti biar tidak menimpa.%b\nKalau memang mau buat ulang: rm %s lalu jalankan lagi.\n' "$C_YELLOW" "$OUT" "$C_OFF" "$OUT"
  exit 1
fi

# Ambil mnemonic tanpa menampilkannya ke layar
FLOP_SURI="$(node -e 'const fs=require("fs");try{const j=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));process.stdout.write(j.mnemonic||"")}catch{}' "$PLAIN")"
if [ -z "$FLOP_SURI" ]; then
  printf '%bMnemonic tidak terbaca dari %s — berhenti, lapor ke Potato.%b\n' "$C_RED" "$PLAIN" "$C_OFF"
  exit 1
fi
export FLOP_SURI

printf '%bBuat password keystore baru (pilihan Bos, catat di tempat aman).%b\n' "$C_CYAN" "$C_OFF"
read -rsp "Password baru: " FLOP_NEW_PW; echo
read -rsp "Ulangi password: " FLOP_NEW_PW2; echo
if [ -z "$FLOP_NEW_PW" ] || [ "$FLOP_NEW_PW" != "$FLOP_NEW_PW2" ]; then
  unset FLOP_SURI
  printf '%bPassword kosong / tidak sama — berhenti, ulangi scriptnya.%b\n' "$C_RED" "$C_OFF"
  exit 1
fi
export FLOP_NEW_PW
unset FLOP_NEW_PW2

printf '%bMembuat keystore terenkripsi...%b\n' "$C_CYAN" "$C_OFF"
flop keys import --secret-env FLOP_SURI --out "$OUT" \
  --password-env FLOP_NEW_PW --type sr25519 --name flop-agent
rc=$?
unset FLOP_SURI FLOP_NEW_PW

if [ $rc -ne 0 ] || [ ! -f "$OUT" ]; then
  printf '%bImport gagal (rc=%d). File polos TIDAK dihapus. Lapor ke Potato.%b\n' "$C_RED" "$rc" "$C_OFF"
  exit 1
fi

# Verifikasi alamat keystore baru harus persis wallet kita
if flop keys inspect "$OUT" --json 2>/dev/null | grep -q "$ADDR"; then
  printf '%b*** ALAMAT COCOK: %s ***%b\n' "$C_GREEN" "$ADDR" "$C_OFF"
  rm -f "$PLAIN" "$HOME/DATA.txt"
  printf '%bFile polos hasil unzip sudah dihapus. ZIP backup tetap utuh sebagai cadangan.%b\n' "$C_DIM" "$C_OFF"
  printf '%bKeystore siap di %s. Lanjut:%b\n  cd ~/didinska-flop-termux && termux-wake-lock && bash flop-sesi.sh\n' "$C_GREEN" "$OUT" "$C_OFF"
else
  rm -f "$OUT"
  printf '%bALAMAT TIDAK COCOK — keystore baru dihapus, file polos dipertahankan.%b\nBerhenti di sini dan lapor ke Potato. Jangan jalankan sesi.\n' "$C_RED" "$C_OFF"
  exit 1
fi
