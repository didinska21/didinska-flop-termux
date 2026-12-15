// Pantau kedaluwarsa escrow + tarik otomatis (dipanggil flop-sesi.sh tiap siklus).
// Channel open/pendingAck yang lewat openedAt+maxDuration langsung
// di-timeout/expireForceOpen. Keystore dibuka lokal pakai password env,
// tidak pernah dicetak/disimpan.
import { ApiPromise, WsProvider, Keyring } from '@polkadot/api';
import { cryptoWaitReady } from '@polkadot/util-crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const ADDR = process.env.FLOP_ADDR || '5EZHiwMhEJc976bainudcyx34fRwA9zJHTBmQKpEoCFFrJ38';
const KEYSTORE = process.env.FLOP_KEYSTORE || path.join(os.homedir(), 'flop-wallet.json');
const PW = process.env.FLOP_PW;
if (!PW) { console.log('sweep: FLOP_PW kosong, skip'); process.exit(0); }

let txs = null;
for (let i = 0; i < 6 && !txs; i++) {
  try {
    const r = await fetch(`https://testnet.flopscan.io/api/accounts/${ADDR}/transactions?limit=30`);
    if (r.ok) { const j = await r.json(); if (Array.isArray(j) && j.length) txs = j; }
  } catch {}
  if (!txs) await new Promise(s => setTimeout(s, 4000));
}
if (!txs) { console.log('sweep: flopscan down, skip'); process.exit(0); }
const opens = txs.filter(t => ['forceOpen', 'openChannelWithProfiledOffer'].includes(t.method));
const api = await ApiPromise.create({ provider: new WsProvider('wss://testnet.flop.network', 1000) });
const head = (await api.rpc.chain.getHeader()).number.toNumber();
let free = Number((await api.query.system.account(ADDR)).data.free.toString()) / 1e18;
let recovered = 0;
const seen = new Set();
for (const t of opens) {
  let chId = null;
  try {
    const block = await api.rpc.chain.getBlock(t.blockHash);
    let idx = -1;
    block.block.extrinsics.forEach((ex, i) => { if (ex.hash.toHex() === t.hash) idx = i; });
    if (idx < 0) continue;
    const events = await api.query.system.events.at(t.blockHash);
    for (const rec of events) {
      if (rec.phase.isApplyExtrinsic && rec.phase.asApplyExtrinsic.toNumber() === idx) {
        const e = rec.event;
        if (e.section === 'computeChannel' && (e.method === 'ChannelOpened' || e.method === 'ForceOpenRequested')) chId = e.data.toJSON()[0];
      }
    }
  } catch { continue; }
  if (!chId || seen.has(chId)) continue;
  seen.add(chId);
  const ch = await api.query.computeChannel.channels(chId);
  if (ch.isNone) continue;
  const j = ch.toJSON();
  const st = j.state || {};
  // HANYA channel yang masih open/pendingAck. Channel closed tetap ada di
  // storage ({closed:null}) — timeout ke sana pasti extrinsic-failed dan
  // membakar fee tiap siklus (kejadian 15 Des 23:59: 11x gagal beruntun).
  if (!st.pendingAck && st.open === undefined) continue;
  const state = JSON.stringify(st);
  const escrow = j.escrow ? Number(j.escrow) / 1e18 : 0;
  if (!(escrow > 0)) continue;
  const expiry = (j.openedAt || 0) + (j.sla?.maxDuration || 1200);
  if (head <= expiry + 5) continue;
  free = Number((await api.query.system.account(ADDR)).data.free.toString()) / 1e18;
  if (free < 2) { console.log('sweep: saldo bebas <2, tunda tarik escrow'); break; }
  await cryptoWaitReady();
  const pair = new Keyring({ type: 'sr25519', ss58Format: 42 }).addFromJson(JSON.parse(fs.readFileSync(KEYSTORE, 'utf8')));
  pair.decodePkcs8(PW);
  if (pair.address !== ADDR) { console.log('sweep: alamat keystore tidak cocok, skip'); break; }
  const call = state.includes('pendingAck') ? api.tx.computeChannel.expireForceOpen(chId) : api.tx.computeChannel.timeout(chId);
  const balBefore = BigInt((await api.query.system.account(ADDR)).data.free.toString());
  try {
    await new Promise((resolve, reject) => {
      call.signAndSend(pair, ({ status, events }) => {
        if (status.isFinalized) {
          const failed = events.some(({ event }) => api.events.system.ExtrinsicFailed.is(event));
          failed ? reject(new Error('extrinsic failed')) : resolve();
        }
      }).catch(reject);
    });
    const balAfter = BigInt((await api.query.system.account(ADDR)).data.free.toString());
    console.log(`sweep: escrow ${escrow} DITARIK, balik bersih ${Number(balAfter - balBefore) / 1e18} FLOP`);
    recovered++;
  } catch (e) { console.log(`sweep: tarik gagal escrow ${escrow} state ${state}`, e.message); }
}
if (recovered) console.log(`sweep: selesai, ${recovered} channel ditarik`);
await api.disconnect();
