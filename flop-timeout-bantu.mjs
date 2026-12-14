// flop-timeout-bantu.mjs — bantu tarik escrow nyangkut milik teman.
//
// computeChannel.timeout itu permissionless: wallet mana pun yang punya
// saldo FLOP bisa menjalankannya, fee dibayar penjalan, escrow balik ke
// pemilik channel. TIDAK ada transfer antarwallet.
//
// Cara pakai (di perangkatmu sendiri, mnemonic TIDAK PERNAH dikirim ke
// siapa pun):
//   npm i @polkadot/api @polkadot/util-crypto
//   FLOP_MNEMONIC="kata kata mnemonic wallet FLOP kamu" node flop-timeout-bantu.mjs
//
// Fee saat multiplier ~99x: +-1,34 FLOP per channel, dua channel +-2,68.
import { ApiPromise, WsProvider, Keyring } from '@polkadot/api';
import { cryptoWaitReady } from '@polkadot/util-crypto';

const CHANNELS = [
  '0xbcb91907511e2a9856aedabe915028580cfd1d5c20c00256e19eec3a7e3c1bae', // escrow 20, miner m27
  '0x924ba0fd7aab747f72807b8fd2d2f6e9172b70c52d01bcdcb1e2a46641d93e47', // escrow 30, miner m21
];
const mnemonic = process.env.FLOP_MNEMONIC;
if (!mnemonic) { console.error('Set FLOP_MNEMONIC dulu (di perangkatmu sendiri, jangan kirim ke siapa pun).'); process.exit(1); }

await cryptoWaitReady();
const pair = new Keyring({ type: 'sr25519', ss58Format: 42 }).addFromMnemonic(mnemonic);
console.log('Wallet penjalan:', pair.address);
const api = await ApiPromise.create({ provider: new WsProvider('wss://testnet.flop.network', 1000) });
const free = BigInt((await api.query.system.account(pair.address)).data.free.toString());
console.log('Saldo bebas penjalan:', Number(free) / 1e18, 'FLOP');

for (const ch of CHANNELS) {
  const before = await api.query.computeChannel.channels(ch);
  if (before.isNone) { console.log(ch.slice(0, 12), 'sudah tertutup, lewati'); continue; }
  const state = JSON.stringify(before.toJSON().state);
  console.log(ch.slice(0, 12), 'state:', state, 'escrow:', Number(before.toJSON().escrow) / 1e18, 'FLOP');
  const call = state.includes('pendingAck')
    ? api.tx.computeChannel.expireForceOpen(ch)
    : api.tx.computeChannel.timeout(ch);
  const info = await call.paymentInfo(pair.address);
  console.log('  fee perkiraan:', Number(BigInt(info.partialFee.toString())) / 1e18, 'FLOP');
  await new Promise((resolve, reject) => {
    let done = false;
    call.signAndSend(pair, ({ status, events, dispatchError, txHash }) => {
      if (dispatchError) console.log('  DISPATCH ERROR:', dispatchError.toString());
      if (status.isInBlock) console.log('  in block, tx:', txHash.toString());
      if (status.isFinalized && !done) {
        done = true;
        const failed = events.some(({ event }) => api.events.system.ExtrinsicFailed.is(event));
        console.log('  finalized, extrinsicFailed:', failed);
        failed ? reject(new Error('extrinsic failed')) : resolve();
      }
    }).catch(reject);
  });
  const after = await api.query.computeChannel.channels(ch);
  console.log(' ', ch.slice(0, 12), after.isNone ? 'TERTUTUP — escrow balik ke pemilik' : 'masih ada: ' + JSON.stringify(after.toJSON().state));
}
await api.disconnect();
console.log('Selesai. Terima kasih!');
