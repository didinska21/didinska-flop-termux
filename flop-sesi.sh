#!/usr/bin/env bash
# flop-sesi.sh — loop sesi voucher FLOP dari Termux (cap 0,5, jalur murah saja)
#
# Cara pakai:
#   1. Sekali saja:  pkg install nodejs && npm i -g @flop-labs/cli@0.11.2
#   2. Keystore taruh di ~/flop-wallet.json  (BUKAN di folder repo ini!)
#   3. termux-wake-lock   (biar HP tidak tidur di tengah sesi)
#   4. bash flop-sesi.sh
# Berhenti: Ctrl+C, atau otomatis saat saldo < 0,60 / sesi maksimum tercapai.
# Password keystore diminta tiap jalan, tidak pernah disimpan script ini.

set -uo pipefail

ADDR="5EZHiwMhEJc976bainudcyx34fRwA9zJHTBmQKpEoCFFrJ38"
KEYSTORE="${FLOP_KEYSTORE:-$HOME/flop-wallet.json}"
MAX_SESSIONS="${MAX_SESSIONS:-5}"
CAP="${CAP:-0.5}"
# Multi-cap: CAPS="0.5,0.9" = cap tertinggi yang terjangkau saldo menang (ladder v2, refill 2x).
CAPS="${CAPS:-$CAP}"
MIN_CAP="$(printf '%s' "$CAPS" | tr ',' '\n' | sort -n | head -1)"
MAX_TOKENS="${MAX_TOKENS:-200}"
PROMPT="${PROMPT:-In one sentence, why is the sky blue? /no_think}"

C_CYAN='\033[1;36m'; C_GREEN='\033[1;32m'; C_YELLOW='\033[1;33m'
C_RED='\033[1;31m'; C_MAGENTA='\033[1;35m'; C_DIM='\033[2m'; C_OFF='\033[0m'

countdown() { # $1 = detik, $2 = label
  local s="$1"
  while [ "$s" -gt 0 ]; do
    printf '\r%b%s %3d dtk%b ' "$C_DIM" "$2" "$s" "$C_OFF"
    sleep 1; s=$((s-1))
  done
  printf '\r%*s\r' 60 ''
}

balance_flop() {
  # Utama: RPC langsung via CLI (indexer flopscan sering goyang).
  # Cadangan: API flopscan.
  local v
  v="$(flop --network testnet balance "$ADDR" --json 2>/dev/null \
    | node -e 'let d="";process.stdin.on("data",c=>d+=c).on("end",()=>{try{const j=JSON.parse(d);const b=j.free??j.total??j.balance;const n=Number(b)/1e18;console.log(b===undefined||Number.isNaN(n)?"":n)}catch{console.log("")}})')"
  if [ -z "$v" ]; then
    v="$(curl -s --max-time 20 "https://testnet.flopscan.io/api/accounts/$ADDR" \
      | node -e 'let d="";process.stdin.on("data",c=>d+=c).on("end",()=>{try{const b=JSON.parse(d).balance;const n=Number(b)/1e18;console.log(b===undefined||Number.isNaN(n)?"":n)}catch{console.log("")}})')"
  fi
  printf '%s' "$v"
}

voucher_count() {
  curl -s --max-time 20 "https://testnet.flopscan.io/api/accounts/$ADDR/vouchers" \
    | node -e 'let d="";process.stdin.on("data",c=>d+=c).on("end",()=>{try{const j=JSON.parse(d);console.log(Array.isArray(j.streams)?j.streams.reduce((a,s)=>a+(s.mints||0),0):"")}catch{console.log("")}})'
}

pick_lane() { # $1 = saldo (boleh kosong). Cetak "miner endpoint model minesc slots cap"
  # Multi-cap: cap tertinggi terjangkau yang punya jalur menang; cap tak terjangkau saldo dilewati.
  curl -s --max-time 25 "https://flopmesh.com/api/session-offers" \
    | CAPS="$CAPS" BAL="${1:-}" EXCLUDE_ENDPOINT="${EXCLUDE_ENDPOINT:-}" node -e 'let d="";process.stdin.on("data",c=>d+=c).on("end",()=>{try{
        const caps=(process.env.CAPS||"0.5").split(",").map(Number).filter(n=>n>0).sort((a,b)=>b-a);
        const bal=process.env.BAL===""?Infinity:Number(process.env.BAL);
        const excl=(process.env.EXCLUDE_ENDPOINT||"").split(",").filter(Boolean);
        const offers=(JSON.parse(d).data||[]).filter(o=>o.routable && Number(o.capacity_free_slots)>=1 && !excl.includes(o.endpoint));
        for(const cap of caps){
          if(cap+0.10>bal) continue;
          const cand=offers.filter(o=>Number(o.offer.minEscrow)<=cap*1e18)
                           .sort((a,b)=>Number(b.capacity_free_slots)-Number(a.capacity_free_slots));
          if(cand.length){const o=cand[0];
            console.log(o.offer.miner+" "+o.endpoint+" "+o.model_slug+" "+(Number(o.offer.minEscrow)/1e18)+" "+o.capacity_free_slots+" "+cap);
            return;}
        }
      }catch{}})'
}

# --- preflight ---
if ! command -v flop >/dev/null 2>&1; then
  printf '%bCLI flop belum terpasang. Jalankan sekali:%b\n  pkg install nodejs && npm i -g @flop-labs/cli@0.11.2\n' "$C_RED" "$C_OFF"
  exit 1
fi
if [ ! -f "$KEYSTORE" ]; then
  printf '%bKeystore tidak ditemukan di %s%b\nTaruh file keystore di sana (di luar folder repo), lalu jalankan lagi.\n' "$C_RED" "$KEYSTORE" "$C_OFF"
  exit 1
fi
case "$KEYSTORE" in
  "$PWD"/*) printf '%bPERINGATAN: keystore ada di dalam folder repo publik! Pindahkan ke ~/flop-wallet.json%b\n' "$C_YELLOW" "$C_OFF" ;;
esac

read -rsp "Password keystore: " FLOP_PW; echo
export FLOP_PW
trap 'unset FLOP_PW' EXIT
export FLOP_INDEXER_URL="https://flopmesh.com"
export FLOP_RPC_TIMEOUT_MS=60000

printf '%b=== FLOP sesi voucher (cap %s, maks %s sesi) ===%b\n' "$C_CYAN" "$CAPS" "$MAX_SESSIONS" "$C_OFF"
printf '%bWallet %s%b\n' "$C_DIM" "$ADDR" "$C_OFF"

done_sessions=0
bal_fail=0
while [ "$done_sessions" -lt "$MAX_SESSIONS" ]; do
  bal="$(balance_flop)"
  if [ -z "$bal" ]; then
    bal_fail=$((bal_fail+1))
    if [ "$bal_fail" -ge 3 ]; then
      printf '%bSaldo tidak terbaca 3x — lanjut tanpa gerbang saldo (CLI menjaga dana).%b\n' "$C_YELLOW" "$C_OFF"
      bal_fail=0
    else
      printf '%bSaldo tidak terbaca, tunggu sebentar...%b\n' "$C_YELLOW" "$C_OFF"
      countdown 30 "coba lagi dalam"
      continue
    fi
  else
    bal_fail=0
    printf '%bSaldo: %s FLOP%b\n' "$C_CYAN" "$bal" "$C_OFF"
    if node -e "process.exit(Number('$bal') < Number('$MIN_CAP') + 0.10 ? 0 : 1)"; then
      printf '%bSaldo di bawah cap termurah+0,10 — berhenti. Waktunya refill faucet (flop-klaim.sh).%b\n' "$C_GREEN" "$C_OFF"
      break
    fi
  fi

  lane="$(pick_lane "$bal")"
  if [ -z "$lane" ]; then
    printf '%bJalur (cap %s) kosong, menunggu...%b\n' "$C_YELLOW" "$CAPS" "$C_OFF"
    countdown 300 "cek jalur lagi dalam"
    continue
  fi
  read -r miner endpoint model minesc slots lane_cap <<< "$lane"
  printf '%bJalur: %s minEscrow %s slot bebas %s model %s (cap %s)%b\n' "$C_CYAN" "$endpoint" "$minesc" "$slots" "$model" "$lane_cap" "$C_OFF"

  v_before="$(voucher_count)"
  printf '%bSesi %d/%d menembak...%b\n' "$C_MAGENTA" "$((done_sessions+1))" "$MAX_SESSIONS" "$C_OFF"
  out="$(flop --network testnet --keystore "$KEYSTORE" --password-env FLOP_PW \
    session run --miner "$miner" --endpoint "$endpoint" --model "$model" \
    --prompt "$PROMPT" \
    --max-flop "$lane_cap" --max-tokens "$MAX_TOKENS" --max-duration 300 \
    --via auto --json 2>&1)"
  rc=$?
  printf '%s\n' "$out"
  if printf '%s' "$out" | grep -q "exceeds ceiling"; then
    printf '%bFee chain di atas ceiling — sesi ditolak tanpa biaya, tidak dihitung. Tunggu fee turun...%b\n' "$C_YELLOW" "$C_OFF"
    countdown 120 "coba lagi dalam"
    continue
  fi
  done_sessions=$((done_sessions+1))

  sleep 5
  v_after="$(voucher_count)"
  bal_after="$(balance_flop)"
  if [ -n "$v_before" ] && [ -n "$v_after" ] && [ "$v_after" -gt "$v_before" ]; then
    printf '%b*** VOUCHER BARU! Total mint sekarang: %s ***%b\n' "$C_GREEN" "$v_after" "$C_OFF"
  else
    printf '%bSesi selesai rc=%d, voucher total: %s (belum nambah)%b\n' "$C_YELLOW" "$rc" "${v_after:-?}" "$C_OFF"
  fi
  printf '%bSaldo sekarang: %s FLOP%b\n' "$C_CYAN" "${bal_after:-?}" "$C_OFF"

  if [ "$done_sessions" -lt "$MAX_SESSIONS" ]; then
    countdown 30 "sesi berikutnya dalam"
  fi
done

printf '%b=== Selesai: %d sesi dijalankan ===%b\n' "$C_GREEN" "$done_sessions" "$C_OFF"
printf '%bTempel output terakhir ke Potato buat verifikasi.%b\n' "$C_DIM" "$C_OFF"
