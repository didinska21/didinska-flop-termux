#!/usr/bin/env bash
# flop-sesi.sh — loop sesi voucher FLOP dari Termux, logika v6 VOLUME (15 Des 2026)
# Penilaian komunitas = volume voucher, jadi ladder hanya cap besar
# 256,128,64,32 diputar; cap kecil 16,8,4,2,1 hanya pengisi sisa budget.
# Budget spend settle per siklus = sisa cap klaim 24 jam / 2 (klaim bayar 2x),
# maks 500/hari, supaya klaim tidak pernah nabrak limit 1000/hari dan
# kelebihan spend tidak hangus. Cadangan fee 3 FLOP tidak disentuh tembakan.
# Sama persis logika mesin VM Potato.
# PENTING: kalau hari ini sudah pernah klaim, kasih tahu sisa cap klaimnya:
#   HEADROOM=264 bash flop-sesi.sh    # contoh: klaim 24 jam terakhir 736
# Wallet baru / belum klaim 24 jam terakhir: HEADROOM bawaan 1000 sudah benar.
#
# Cara pakai:
#   1. Sekali saja:  pkg install nodejs && npm i -g @flop-labs/cli@0.11.2
#   2. Keystore taruh di ~/flop-wallet.json  (BUKAN di folder repo ini!)
#   3. termux-wake-lock   (biar HP tidak tidur di tengah sesi)
#   4. bash flop-sesi.sh
# Berhenti: Ctrl+C, atau otomatis saat saldo < 0,60 / sesi maksimum tercapai.
# Password keystore diminta tiap jalan, tidak pernah disimpan script ini.

set -uo pipefail

# .env di folder script / home: FLOP_KEYSTORE, FLOP_PW, ADDR, HEADROOM, dll.
for _env in "$(dirname "$0")/.env" "$HOME/.env" "$HOME/flop.env"; do
  if [ -f "$_env" ]; then set -a; . "$_env"; set +a; break; fi
done

ADDR="${FLOP_ADDR:-5EZHiwMhEJc976bainudcyx34fRwA9zJHTBmQKpEoCFFrJ38}"
KEYSTORE="${FLOP_KEYSTORE:-$HOME/flop-wallet.json}"
MAX_SESSIONS="${MAX_SESSIONS:-100000}"
CAP="${CAP:-256}"
# Ladder volume: cap besar DIPUTAR bergantian. Override: CAPS="128,64" bash flop-sesi.sh
CAPS="${CAPS:-256,128,64,32}"
# Cap pengisi: hanya dipakai bila tidak ada cap ladder yang muat saldo/sisa budget.
FILLER_CAPS="${FILLER_CAPS:-16,8,4,2,1}"
RESERVE="${RESERVE:-3}"
DAILY_TARGET="${DAILY_TARGET:-500}"
# Sisa cap klaim 24 jam (1000 - total klaim 24 jam terakhir). Budget spend
# siklus ini = min(DAILY_TARGET, HEADROOM/2). Tersimpan di state file.
HEADROOM="${HEADROOM:-}"
STATE_FILE="${STATE_FILE:-$HOME/.flop-nabung-state}"
MIN_CAP=1
MAX_TOKENS="${MAX_TOKENS:-200}"
PROMPT="${PROMPT:-In one sentence, why is the sky blue? /no_think}"

C_CYAN='\033[1;36m'; C_GREEN='\033[1;32m'; C_YELLOW='\033[1;33m'
C_RED='\033[1;31m'; C_MAGENTA='\033[1;35m'; C_DIM='\033[2m'; C_OFF='\033[0m'

# Plafon fee CLI: bawaan SDK menolak sesi bila fee multiplier chain > 50x,
# padahal runtime chain sendiri mematok maksimum 100x. Di saldo besar, fee
# +-1 FLOP/transaksi itu ongkos kecil dibanding voucher cap besar, jadi
# plafon dinaikkan ke 100x (keputusan Bos 14 Des 2026). Balikkan ke bawaan:
# FLOP_FEE_CEILING=50 bash flop-sesi.sh
FLOP_FEE_CEILING="${FLOP_FEE_CEILING:-100}"
raise_fee_ceiling() {
  local root f found=0
  root="$(npm root -g 2>/dev/null)" || return 0
  [ -n "$root" ] || return 0
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    if grep -q "DEFAULT_SDK_MAX_FEE_MULTIPLIER_RAW = [0-9]*n" "$f"; then
      sed -i "s/DEFAULT_SDK_MAX_FEE_MULTIPLIER_RAW = [0-9]*n/DEFAULT_SDK_MAX_FEE_MULTIPLIER_RAW = ${FLOP_FEE_CEILING}n/" "$f"
      found=1
    fi
  done <<EOF2
$(find "$root/@flop-labs" -name fee-guard.js -path "*compute-channel*" 2>/dev/null)
EOF2
  if [ "$found" = 1 ]; then
    printf '%bPlafon fee CLI diset %sx (bawaan 50x, maksimum chain 100x).%b\n' "$C_DIM" "$FLOP_FEE_CEILING" "$C_OFF"
  else
    printf '%bPeringatan: file fee-guard CLI tidak ketemu, plafon fee tetap bawaan 50x.%b\n' "$C_YELLOW" "$C_OFF"
  fi
}
raise_fee_ceiling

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
    | CAPS="$CAPS" FILLER_CAPS="$FILLER_CAPS" BAL="${1:-}" RESERVE="$RESERVE" REMAIN="${REMAIN:-500}" ROT="${ROT:-0}" EXCLUDE_ENDPOINT="${EXCLUDE_ENDPOINT:-}" node -e 'let d="";process.stdin.on("data",c=>d+=c).on("end",()=>{try{
        const ladder=(process.env.CAPS||"256,128,64,32").split(",").map(Number).filter(n=>n>0);
        const filler=(process.env.FILLER_CAPS||"16,8,4,2,1").split(",").map(Number).filter(n=>n>0);
        const rot0=Number(process.env.ROT||0);
        const caps=ladder.map((_,i)=>ladder[(rot0+i)%ladder.length]).concat(filler);
        const bal=process.env.BAL===""?Infinity:Number(process.env.BAL);
        const excl=(process.env.EXCLUDE_ENDPOINT||"").split(",").filter(Boolean);
        const offers=(JSON.parse(d).data||[]).filter(o=>o.routable && Number(o.capacity_free_slots)>=1 && !excl.includes(o.endpoint));
        const reserve=Number(process.env.RESERVE||3), remain=Number(process.env.REMAIN||500);
        for(let i=0;i<caps.length;i++){
          const cap=caps[i];
          if(cap+reserve>bal || cap>remain) continue;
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

[ -n "${FLOP_PW:-}" ] || { read -rsp "Password keystore: " FLOP_PW; echo; }
export FLOP_PW
trap 'unset FLOP_PW' EXIT
export FLOP_INDEXER_URL="https://flopmesh.com"
export FLOP_RPC_TIMEOUT_MS=60000

printf '%b\n' "$C_CYAN"
printf '  ╔══════════════════════════════════════════╗\n'
printf '  ║   🥔 FLOP AUTO — SETTLE · KLAIM · ULANG  ║\n'
printf '  ║   ladder %s · cadangan fee %s FLOP       ║\n' "$CAPS" "$RESERVE"
printf '  ╚══════════════════════════════════════════╝\n'
printf '%b' "$C_OFF"
printf '%b  Wallet %s%b\n' "$C_DIM" "$ADDR" "$C_OFF"

done_sessions=0
bal_fail=0
CREDIT=0; ROT=0; SAVED_HEADROOM=""
if [ -f "$STATE_FILE" ]; then . "$STATE_FILE" 2>/dev/null || true; fi
[ -n "$HEADROOM" ] || HEADROOM="${SAVED_HEADROOM:-1000}"
BUDGET="$(node -e "console.log(Math.min(Number('$DAILY_TARGET'), Number('$HEADROOM')/2))")"
save_state() { printf 'CREDIT=%s\nROT=%s\nSAVED_HEADROOM=%s\n' "$CREDIT" "$ROT" "$HEADROOM" > "$STATE_FILE"; }
printf '%bLogika v6 VOLUME: ladder %s, sisa cap klaim %s, budget spend siklus ini %s, kredit sekarang %s, cadangan fee %s%b\n' "$C_CYAN" "$CAPS" "$HEADROOM" "$BUDGET" "$CREDIT" "$RESERVE" "$C_OFF"
while [ "$done_sessions" -lt "$MAX_SESSIONS" ]; do
  # pantau kedaluwarsa escrow: channel lewat openedAt+maxDuration langsung ditarik
  FLOP_ADDR="$ADDR" FLOP_KEYSTORE="$KEYSTORE" timeout 180 node "$(dirname "$0")/flop-sweep.mjs" 2>/dev/null | grep -E "DITARIK|gagal|tunda" || true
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
    if node -e "process.exit(Number('$bal') < Number('$MIN_CAP') + Number('$RESERVE') ? 0 : 1)"; then
      printf '%bSaldo habis (sisa cadangan fee) — auto klaim faucet...%b\n' "$C_GREEN" "$C_OFF"
      if FLOP_ADDR="$ADDR" FLOP_KEYSTORE="$KEYSTORE" node "$(dirname "$0")/flop-claim.mjs"; then
        CREDIT=0; save_state
        printf '%bKlaim cair — lanjut settle lagi.%b\n' "$C_GREEN" "$C_OFF"
        continue
      fi
      printf '%bKlaim belum cair — tunggu 2 menit, coba lagi.%b\n' "$C_YELLOW" "$C_OFF"
      countdown 120 "klaim lagi dalam"
      continue
    fi
  fi

  if node -e "process.exit(Number('$CREDIT') >= Number('$BUDGET') ? 0 : 1)"; then
    printf '%bKredit spend %s mencapai budget %s — auto klaim dulu biar tidak kena limit 1000/hari...%b\n' "$C_GREEN" "$CREDIT" "$BUDGET" "$C_OFF"
    if FLOP_ADDR="$ADDR" FLOP_KEYSTORE="$KEYSTORE" node "$(dirname "$0")/flop-claim.mjs"; then
      HEADROOM="$(node -e "console.log(Math.max(0, Number('$HEADROOM') - 2*Number('$CREDIT')))")"
      CREDIT=0
      BUDGET="$(node -e "console.log(Math.min(Number('$DAILY_TARGET'), Number('$HEADROOM')/2))")"
      save_state
      printf '%bKlaim cair — sisa cap klaim %s, budget siklus baru %s, lanjut settle.%b\n' "$C_GREEN" "$HEADROOM" "$BUDGET" "$C_OFF"
      continue
    fi
    printf '%bKlaim belum cair — tunggu 2 menit, coba lagi.%b\n' "$C_YELLOW" "$C_OFF"
    countdown 120 "klaim lagi dalam"
    continue
  fi
  REMAIN="$(node -e "console.log(Number('$BUDGET') - Number('$CREDIT'))")"
  lane="$(REMAIN="$REMAIN" ROT="$ROT" pick_lane "$bal")"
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
  ROT=$((ROT + 1))
  if [ -n "$v_before" ] && [ -n "$v_after" ] && [ "$v_after" -gt "$v_before" ]; then
    CREDIT="$(node -e "console.log(Number('$CREDIT') + Number('$lane_cap'))")"
    printf '%b*** VOUCHER BARU! Total mint sekarang: %s | kredit spend: %s/%s budget ***%b\n' "$C_GREEN" "$v_after" "$CREDIT" "$BUDGET" "$C_OFF"
  else
    printf '%bSesi selesai rc=%d, voucher total: %s (belum nambah)%b\n' "$C_YELLOW" "$rc" "${v_after:-?}" "$C_OFF"
  fi
  save_state
  printf '%bSaldo sekarang: %s FLOP%b\n' "$C_CYAN" "${bal_after:-?}" "$C_OFF"

  if [ "$done_sessions" -lt "$MAX_SESSIONS" ]; then
    countdown 30 "sesi berikutnya dalam"
  fi
done

printf '%b=== Selesai: %d sesi dijalankan ===%b\n' "$C_GREEN" "$done_sessions" "$C_OFF"
printf '%bTempel output terakhir ke Potato buat verifikasi.%b\n' "$C_DIM" "$C_OFF"
