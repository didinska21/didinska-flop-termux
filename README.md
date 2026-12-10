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
