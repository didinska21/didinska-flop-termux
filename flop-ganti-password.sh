#!/usr/bin/env bash
# flop-ganti-password.sh — ganti password keystore di HP dengan pilihan Bos
#
# Password lama dan baru diminta diam-diam (tidak tampil, tidak masuk
# history, tidak disimpan). Keystore lama hanya diganti sesudah keystore
# baru terverifikasi alamatnya persis wallet kita.

set -uo pipefail

ADDR="5EZHiwMhEJc976bainudcyx34fRwA9zJHTBmQKpEoCFFrJ38"
KS="$HOME/flop-wallet.json"
NEW="$HOME/flop-wallet-baru.json"

C_GREEN='\033[1;32m'; C_RED='\033[1;31m'; C_CYAN='\033[1;36m'; C_OFF='\033[0m'

if ! command -v flop >/dev/null 2>&1; then
  printf '%bCLI flop belum terpasang: pkg install nodejs && npm i -g @flop-labs/cli@0.11.2%b\n' "$C_RED" "$C_OFF"
  exit 1
fi
if [ ! -f "$KS" ]; then
  printf '%b%s tidak ditemukan — berhenti.%b\n' "$C_RED" "$KS" "$C_OFF"
  exit 1
fi

read -rsp "Password lama: " PW_LAMA; echo
read -rsp "Password baru pilihan Bos: " PW_BARU; echo
read -rsp "Ulangi password baru: " PW_BARU2; echo
if [ -z "$PW_BARU" ] || [ "$PW_BARU" != "$PW_BARU2" ]; then
  unset PW_LAMA PW_BARU PW_BARU2
  printf '%bPassword baru kosong / tidak sama — berhenti, tidak ada yang berubah.%b\n' "$C_RED" "$C_OFF"
  exit 1
fi
export PW_LAMA PW_BARU
unset PW_BARU2

flop keys export "$KS" --source-password-env PW_LAMA \
  --out "$NEW" --password-env PW_BARU
rc=$?
unset PW_LAMA PW_BARU

if [ $rc -ne 0 ] || [ ! -f "$NEW" ]; then
  rm -f "$NEW"
  printf '%bGanti password gagal (rc=%d) — keystore lama utuh, tidak berubah.%b\n' "$C_RED" "$rc" "$C_OFF"
  exit 1
fi

if flop keys inspect "$NEW" --json 2>/dev/null | grep -q "$ADDR"; then
  mv "$NEW" "$KS"
  printf '%b*** BERES: password keystore sekarang pilihan Bos sendiri ***%b\n' "$C_GREEN" "$C_OFF"
  printf '%bCatat password baru itu di tempat aman Bos. Jalankan sesi lagi:%b\n  bash flop-sesi.sh\n' "$C_CYAN" "$C_OFF"
else
  rm -f "$NEW"
  printf '%bAlamat tidak cocok — keystore baru dihapus, yang lama utuh. Lapor ke Potato.%b\n' "$C_RED" "$C_OFF"
  exit 1
fi
