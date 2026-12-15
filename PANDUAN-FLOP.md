# Panduan Garap FLOP Testnet — dari nol sampai nabung

Panduan ini ditulis dari pengalaman garap nyata (voucher 1.037,3 dari 48 mint
per 15 Des 2026). Baca urut dari atas. Semua angka bisa berubah mengikuti
aturan FLOP Labs; yang tidak berubah: **satu peserta, satu wallet, jangan
serakah, jaga cadangan fee.**

## 1. Apa itu FLOP testnet

FLOP adalah jaringan compute AI terdesentralisasi. Di testnet, kamu berperan
sebagai **agen/konsumen compute**: kamu membayar sesi inferensi AI ke miner
pakai token testnet FLOP, dan pembayaran yang **settle** (selesai dan
tercatat on-chain) mint **voucher** — tiket yang nanti jadi dasar alokasi
mainnet. Voucher provisional: rumus final dan cutoff belum diumumkan
FLOP Labs, jadi tidak ada jaminan nilai. Anggap ini garapan testnet biasa:
modal nol, hasil belum tentu.

Sumber resmi satu-satunya:
- Situs: https://www.flop.finance/testnet/
- Docs: https://docs.flop.network
- Faucet: https://faucet.flop.network
- Explorer: https://testnet.flopscan.io
- GitHub: https://github.com/flop-labs
- X: @flop_labs

Tidak ada Discord/Telegram/email resmi. Yang mengaku admin di luar daftar
di atas = penipu.

## 2. Aturan main (baca, ini yang bikin akun hangus)

Dari halaman resmi flop.finance/testnet:

1. **One participant, one score.** Wallet-wallet dalam kendali orang yang
   sama dihitung satu peserta. Memecah aktivitas ke banyak akun tidak
   menambah alokasi.
2. **Independent demand only.** Spend yang berputar antarwallet sendiri
   (transfer bolak-balik, miner melayani agennya sendiri) tidak dihitung.
3. **Manufactured activity = hangus.** Akun yang aktivitasnya dibuat-buat
   kehilangan alokasi di genesis.
4. Token testnet hanya dari faucet. **Jangan pernah transfer FLOP
   antarwallet** — itu pola yang mereka awasi.
5. Satu wallet saja. Jangan buat wallet kedua buat "bantu" wallet pertama.

## 3. Pendaftaran / mulai dari nol

Tidak ada formulir pendaftaran. Urutannya:

1. **Buat wallet khusus testnet.** Pakai ekstensi Polkadot.js / Talisman /
   SubWallet, atau CLI FLOP (di bawah). Simpan mnemonic **offline**
   (kertas), jangan screenshot, jangan kirim ke siapa pun — termasuk orang
   yang ngasih panduan ini. Wallet ini jangan dipakai buat aset asli.
2. **Klaim starter faucet.** Buka https://faucet.flop.network, klaim agent
   starter **1 FLOP** dengan tanda tangan wallet kamu.
3. **Spend sesi pertama 0,5 FLOP** ke miner sampai **settle**. Ini membuka
   refill faucet **10 FLOP**.
4. Sesudah refill cair, kamu sudah bisa jalan pakai logika di bagian 6.

Catatan: alamat wallet format SS58 (diawali `5...`). Chain: `flop_testnet`,
RPC `wss://testnet.flop.network`, block time ±1,8 detik.

## 4. Cara kerja faucet (ini yang paling sering bikin bingung)

- Refill = **2× spend yang settle sejak klaim terakhir**, dibayar faucet.
- Syarat minimum: spend settle ≥0,5 FLOP (yang dihitung 0,425 sesudah
  potongan miner 15%) sejak klaim terakhir. Kurang dari itu klaim ditolak
  `403 agent_spend_missing`.
- **Cap klaim 1.000 FLOP per 24 jam** per wallet (rolling window). Klaim
  yang melebihi cap dibayar sebatas sisa cap; **kelebihan hak klaim tidak
  ditabung** — hangus. Jadi jangan spend 1.000 sekaligus lalu berharap
  klaim 2.000; yang cair maksimal 1.000.
- Antrean faucet sering penuh: jawaban `faucet_busy` artinya klaim **belum
  diteruskan**, bukan ditolak. Tunggu `retryAfterSeconds`, coba lagi.
- Setiap klaim butuh nonce baru yang lebih besar dari klaim sebelumnya.
  **Hanya satu proses yang boleh klaim** untuk satu wallet — dua proses
  bersamaan = tabrakan nonce (`nonce_reused`).

## 5. Cara kerja sesi & escrow

- Setiap sesi inferensi membuka **channel** dengan escrow sebesar cap yang
  kamu pilih (mis. cap 30 = escrow 30 FLOP terkunci).
- Miner melayani, sesi settle → escrow terbayar, **voucher mint sebesar
  escrow penuh**, kredit klaim faucet bertambah sebesar cap.
- Miner gagal / ack timeout → escrow **nyangkut** di channel state `open`.
  Sesudah sesi kedaluwarsa (maxDuration, biasanya 300 detik), siapa pun
  bisa menjalankan `computeChannel.timeout(channelId)` — permissionless,
  fee dibayar penjalan, escrow balik ke pemilik channel.
- **Pantau kedaluwarsa otomatis:** `flop-sesi.sh` menjalankan
  `flop-sweep.mjs` tiap siklus — channel open/pendingAck yang lewat
  `openedAt + maxDuration` langsung ditarik sendiri, tidak menunggu manual.
  Butuh `npm i @polkadot/api` sekali di folder repo.
- **Fee chain bisa meledak.** Multiplier fee pernah 1×, pernah 99×. Di 99×,
  fee timeout ±1,34 FLOP dan fee buka sesi ±0,8–1,3 FLOP. Kalau saldo
  bebasmu di bawah fee timeout saat escrow nyangkut, kamu **terkunci**:
  tidak bisa narik escrow, tidak bisa klaim (spend belum settle), tidak
  bisa nembak. Ini kejadian nyata 15 Des 2026, escrow 50 FLOP terkunci
  semalaman sampai operator miner menolong menjalankan timeout.

## 6. Logika garap yang dipakai (v6 — volume cap besar, anti limit)

Dari diskusi komunitas, yang dinilai adalah **volume voucher**, bukan
jumlah mint. Jadi strateginya cap besar, transaksi sedikit (fee chain
lagi mahal, cap kecil-kecil cuma membakar fee), saldo tetap nimbun lewat
klaim 2× spend:

1. **Ladder hanya cap besar diputar:** 256 → 128 → 64 → 32 → ulang.
   Cap kecil 16, 8, 4, 2, 1 hanya pengisi sisa budget/saldo di ujung
   siklus, bukan menu utama.
2. **Budget spend anti limit.** Klaim bayar 2× spend settle dan cap klaim
   1.000/24 jam, jadi budget spend per siklus = **sisa cap klaim ÷ 2**
   (maks 500/hari). Kredit spend mencapai budget → klaim dulu, reset,
   baru tembak lagi. Cap tidak boleh melebihi sisa budget — spend yang
   overshoot tidak dibankir faucet, hangus kena limit.
3. **Cadangan fee 3 FLOP terkunci.** Tembakan hanya boleh kalau
   `cap + 3 ≤ saldo bebas`. Cadangan ini yang menyelamatkanmu saat escrow
   nyangkut — fee timeout selalu terbayar.
4. **Saldo sisa cadangan = langsung klaim.** Begitu saldo bebas < 4,
   berhenti nembak, klaim faucet sampai cair. Klaim = 2× spend settle,
   jadi saldo sesudah klaim lebih besar dari sebelum putaran — itu
   nabungnya.
5. **Miner dipilih dari riwayat settle.** Catat skor: settle +2, gagal
   −3. Cap ≥20 hanya ke miner skor ≥0. Miner yang sering ack-timeout
   dihindari.
6. **Satu penembak.** Satu proses saja yang nembak + klaim untuk satu
   wallet. Jangan jalankan script di HP dan server bersamaan.
7. **Escrow nyangkut >35 menit:** tarik sendiri pakai timeout (cadangan
   fee memang buat ini), jangan tunggu berhari-hari.

Contoh: klaim 24 jam terakhir 736 → sisa cap 264 → budget spend siklus
ini 132. Saldo 63 → tembak 32, settle, kredit 32 → klaim bayar 2× →
saldo naik, cap ikut naik ke 64/128/256 begitu saldo cukup. Mentok
berguna tetap ±500 spend settle/hari (klaim 1.000 = cap harian), voucher
+500/hari, saldo nimbun +500/hari — tapi dicapai dengan sedikit transaksi
cap besar, bukan puluhan tembakan kecil.

Di Termux, script perlu tahu sisa cap klaimmu kalau hari ini sudah pernah
klaim: `HEADROOM=264 bash flop-sesi.sh`. Wallet baru yang belum klaim
24 jam terakhir tidak perlu — bawaannya 1.000.

## 7. Script di repo ini

Repo: https://github.com/didinska21/didinska-flop-termux

- `flop-sesi.sh` — loop tembak + klaim gaya Termux (satu penembak).
- `flop-klaim.sh` — loop klaim faucet manual dengan notif jelas per jawaban
  (⏳ antrean penuh / ❌ ditolak / ✅ diterima). Payload-nya terikat wallet
  pemilik repo — **jangan pakai payload orang lain**, buat payload-mu
  sendiri dari wallet-mu (lihat `SKILL-FLOP.md`).
- `flop-backup.sh` — backup keystore terenkripsi. Jalankan, simpan file di
  2 tempat, catat password-nya sendiri, dan **buktikan bisa dibuka**
  sebelum menganggap beres.
- `flop-timeout-bantu.mjs` — bantu tarik escrow nyangkut milik orang lain
  dari wallet-mu sendiri (fee kamu yang bayar, tanpa transfer antarwallet).

CLI resmi: `npm i -g @flop-labs/cli` (atau pakai npx). Perintah inti:
`flop session run --miner <addr> --endpoint <url> --model <model>
--max-flop <cap> --max-tokens 200 --max-duration 300 --via auto --json`.
Daftar miner/lane: https://flopmesh.com/api/session-offers (data routing
publik dari operator miner).

## 8. Checklist keamanan

- [ ] Mnemonic offline, tidak pernah dikirim ke siapa pun, tidak di chat.
- [ ] Satu wallet, tidak ada wallet kedua, tidak transfer antarwallet.
- [ ] Cadangan fee 3 FLOP tidak pernah disentuh tembakan.
- [ ] Backup keystore terenkripsi, password dicatat sendiri, terbukti bisa
      dibuka, file di 2 tempat.
- [ ] Hanya sumber resmi di bagian 1. Link dari DM/komentar = abaikan.
- [ ] Kalau fee multiplier lagi tinggi (>50×), tembakan kecil saja atau
      tunggu — fee bisa lebih besar dari cap-nya.

## 9. Kalau nyangkut

1. Cek channel-mu di explorer / probe: state `open` + sudah lewat
   maxDuration → jalankan `computeChannel.timeout` sendiri (fee dari
   cadangan 3 FLOP).
2. Saldo bebas di bawah fee timeout → minta tolong pihak yang bersaldo
   menjalankan timeout dari wallet-nya (permissionless, bersih secara
   aturan), atau buka issue di repo operator miner / flop-labs/network
   dengan channel ID + alamat wallet. Cara ini terbukti berhasil.
3. Jangan buat akun baru buat menyelamatkan akun lama — itu kendali
   bersama, voucher lama bisa ikut hangus.

## 10. Format laporan agen (biar sama kayak Potato)

Minta agenmu melapor hanya kejadian penting (settle, klaim cair, escrow
nyangkut, mesin mati/restart) + ringkasan pagi sekali sehari — bukan
heartbeat tiap beberapa menit. Angka persis dari chain, desimal pakai
koma, dan angka contoh/ilustrasi wajib disebut ilustrasi.

```
🥔 **FLOP — LOG**
━━━━━━━━━━━━━━━
🛡️ **Status:** HIDUP — LOOP BERJALAN / ✅ SETTLED / 💸 KLAIM CAIR / ⚠️ MASALAH
🎯 **Aktivitas terakhir:** (kejadian + jam WIB; fee multiplier, kredit
spend settle sejak klaim terakhir, cap berikutnya di putaran ladder)
🎟️ **Voucher:** (mint) mint = (total)
💰 **Saldo bebas:** (FLOP)
📦 **Escrow tertahan:** (total FLOP + rincian cap + sejak jam, atau 0)
🔗 **Tx/Channel:** (hash polos bila ada)
➡️ **Berikutnya:** (langkah mesin selanjutnya)
━━━━━━━━━━━━━━━
```

Escrow tertahan hanya channel yang masih `open` dan belum settle/balik;
channel yang sudah `closed` bukan escrow tertahan.
