// Klaim faucet otomatis dari keystore lokal (dipanggil flop-sesi.sh saat
// saldo habis / kredit mencapai budget). Tanda tangan sr25519 lokal,
// password dari env, tidak pernah dicetak/disimpan.
import { Keyring } from '@polkadot/api';
import { cryptoWaitReady, sr25519Sign } from '@polkadot/util-crypto';
import { stringToU8a, u8aToHex } from '@polkadot/util';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const ADDR = process.env.FLOP_ADDR || '5EZHiwMhEJc976bainudcyx34fRwA9zJHTBmQKpEoCFFrJ38';
const KEYSTORE = process.env.FLOP_KEYSTORE || path.join(os.homedir(), 'flop-wallet.json');
const PW = process.env.FLOP_PW;
const GENESIS = '0x918abd58fb16306b30ef3886514cfaebffecb4de43e82b6f8ec4795c43cfd800';
if (!PW) { console.log('klaim: FLOP_PW kosong, skip'); process.exit(1); }
await cryptoWaitReady();
const pair = new Keyring({ type: 'sr25519', ss58Format: 42 }).addFromJson(JSON.parse(fs.readFileSync(KEYSTORE, 'utf8')));
pair.decodePkcs8(PW);
if (pair.address !== ADDR) { console.log('klaim: alamat keystore tidak cocok'); process.exit(1); }

for (let attempt = 1; attempt <= 400; attempt++) {
  const nonce = String(Date.now());
  const msg = `flop-faucet-agent/v1|${GENESIS}|${ADDR}|${nonce}`;
  const signature = u8aToHex(sr25519Sign(stringToU8a(msg), pair));
  let res, body;
  try {
    res = await fetch('https://faucet.flop.network/v1/testnet/agent-claims', {
      method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ address: ADDR, nonce, signature }),
    });
    body = await res.json().catch(() => ({}));
  } catch { await new Promise(s => setTimeout(s, 15000)); continue; }
  const code = body.code || body.error || '';
  if (res.ok || body.granted || body.amount) {
    console.log(`klaim: CAIR ${JSON.stringify(body).slice(0, 200)}`);
    process.exit(0);
  }
  if (code === 'faucet_busy' || res.status === 503 || res.status === 429) {
    const wait = Math.min(Number(body.retryAfterSeconds || 30), 120);
    if (attempt % 10 === 0) console.log(`klaim: antrean faucet, percobaan ${attempt}, tunggu ${wait} dtk`);
    await new Promise(s => setTimeout(s, wait * 1000));
    continue;
  }
  console.log(`klaim: ditolak ${res.status} ${code} ${JSON.stringify(body).slice(0, 200)}`);
  process.exit(2);
}
console.log('klaim: antrean tidak tembus 400 percobaan');
process.exit(3);
