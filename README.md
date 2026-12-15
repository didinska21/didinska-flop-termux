# didinska-flop-termux

Loop klaim faucet FLOP Testnet (refill 10 FLOP) untuk dijalankan dari **Termux** di HP pemilik wallet.

Script `flop-klaim.sh` berisi 400 payload klaim yang **sudah ditandatangani** di VM Potato.
Tidak ada seed, private key, keystore, atau password apa pun di repo ini — payload bersifat
satu tujuan: hanya bisa mengklaim FLOP **ke** wallet `5EZHiwMhEJc976bainudcyx34fRwA9zJHTBmQKpEoCFFrJ38`,
tidak bisa dibelokkan ke alamat lain.

## Cara pakai (Termux)

Sekali saja:

```bash
pkg update && pkg install -y git curl
git clone https://github.com/didinska21/didinska-flop-termux
```

Jalankan:

```bash
cd didinska-flop-termux
bash flop-klaim.sh
```

Update ke versi terbaru (batch payload baru dari Potato):

```bash
cd didinska-flop-termux
git pull
bash flop-klaim.sh
```

## Perilaku loop

- Jeda antar percobaan **fleksibel mengikuti `retryAfterSeconds`** dari jawaban faucet (mis. jawaban bilang 21 → tunggu 21 detik); kalau field itu tidak ada, fallback 60 detik. Batas aman jeda: 5–300 detik.
- Maks 400 percobaan, lalu berhenti sendiri.
- Jawaban `faucet_busy` = pintu faucet penuh, klaim **belum diteruskan** — loop lanjut ke nonce berikutnya.
- Jawaban apa pun selain `faucet_busy` = **BERHENTI** (klaim diterima / status berubah) — kirim jawabannya ke Potato.
- Jawaban kosong (jaringan putus) = payload yang sama diulang (rekonsiliasi nonce resmi faucet, aman dari klaim ganda).

## Warna tampilan

- **Cyan** — judul & penanda percobaan
- **Kuning** — jawaban `faucet_busy` (belum masuk, lanjut)
- **Hijau** — jawaban penentu (klaim diterima / status berubah, loop berhenti)
- **Merah** — berhenti karena jaringan gagal terus
- **Magenta** — jawaban kosong karena jaringan
- **Abu redup** — info jeda/menunggu

Saldo dan status klaim dipantau Potato dari chain; refill yang mendarat dikonfirmasi dari sana.

## flop-sesi.sh — loop sesi voucher (cap 0,5)

Menembakkan sesi berbayar ke miner independen dari HP (IP bersih, anti putus
RPC) untuk mint voucher. Hanya jalur murah (minEscrow ≤ 0,5), cap 0,5/sesi,
berhenti otomatis saat saldo < 0,60 atau 5 sesi tercapai (`MAX_SESSIONS`
bisa diubah). Output berwarna + countdown seperti loop klaim.

Setup sekali saja:

```
pkg install nodejs
npm i -g @flop-labs/cli@0.11.2
```

Keystore wallet taruh di `~/flop-wallet.json` — **di luar folder repo ini**
(repo ini publik; `.gitignore` sudah menjaga, tapi jangan ambil risiko).
Password keystore diminta tiap script jalan dan tidak pernah disimpan.

Jalankan:

```
termux-wake-lock
bash flop-sesi.sh
```

Berhenti: Ctrl+C. Selesai jalan, tempel output terakhir ke Potato untuk
verifikasi saldo + voucher di chain.

### Membuat keystore di HP (sekali saja)

1. Ekstrak backup ZIP wallet di folder home. ZIP-nya terenkripsi AES —
   `unzip` biasa tidak bisa (unsupported compression method 99), pakai 7z:
   `pkg install p7zip` lalu `cd ~ && 7z x flop-backup.zip`
   (masukkan password ZIP; muncul `~/wallet.json` — jangan di folder repo).
2. `bash ~/didinska-flop-termux/flop-buat-keystore.sh` — buat password
   keystore baru pilihan sendiri. Script mengambil mnemonic secara
   programatis (tidak ditampilkan/diketik), memverifikasi alamat keystore
   harus persis wallet kita, lalu menghapus file polos hasil unzip.
   Kalau alamat tidak cocok, script berhenti dan menghapus keystore baru.
3. Mnemonic jangan pernah ditempel ke chat mana pun.

## Panduan & Skill

- [PANDUAN-FLOP.md](PANDUAN-FLOP.md) — panduan lengkap garap FLOP testnet dari nol: pendaftaran, wallet, faucet, logika v6 volume cap besar anti limit 1.000/hari, checklist keamanan.
- [SKILL-FLOP.md](SKILL-FLOP.md) — skill operasional untuk agen AI yang mengoperasikan garapan FLOP testnet.
