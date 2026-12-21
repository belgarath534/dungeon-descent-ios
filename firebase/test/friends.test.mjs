// 12.8 friends and gifts rules.
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { readFileSync } from 'fs';
import { doc, setDoc, updateDoc, deleteDoc, getDoc, getDocs, collection, query, where, writeBatch, serverTimestamp } from 'firebase/firestore';

const env = await initializeTestEnvironment({ projectId: 'demo-dd-friends', firestore: { rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'), host: '127.0.0.1', port: 8085 } });
const cache = {};
const db = (u) => cache[u ?? '-'] ??= (u ? env.authenticatedContext(u) : env.unauthenticatedContext()).firestore();
let pass = 0, fail = 0;
async function t(name, p, ok) {
  try { await (ok ? assertSucceeds(p) : assertFails(p)); pass++; }
  catch (e) { fail++; console.log('FAIL', name, e.message.slice(0, 200)); }
}
const now = serverTimestamp();
const day = Math.floor(Date.now() / 86400000);

// Presence
await t('my presence', setDoc(doc(db('alice'), 'presence/alice'), { n: 'Alice', a: 'in a dungeon', t: now, off: false }), true);
await t('someone else\'s presence', setDoc(doc(db('bob'), 'presence/alice'), { n: 'Bob', a: '', t: now, off: false }), false);
await t('presence with old time', setDoc(doc(db('alice'), 'presence/alice'), { n: 'Alice', a: '', t: new Date(0), off: false }), false);
await t('presence extra field', setDoc(doc(db('alice'), 'presence/alice'), { n: 'Alice', a: '', t: now, off: false, gold: 5 }), false);
await t('read presence signed in', getDoc(doc(db('bob'), 'presence/alice')), true);
await t('read presence anon', getDoc(doc(db(), 'presence/alice')), false);

// Requests
const req = (from, to, extra = {}) => setDoc(doc(db(from), `friendRequests/${from}_${to}`), { from, to, fromName: from, toName: to, t: now, ...extra });
await t('alice asks bob', req('alice', 'bob'), true);
await t('request in someone else\'s name', setDoc(doc(db('carol'), 'friendRequests/alice_dave'), { from: 'alice', to: 'dave', fromName: 'a', toName: 'd', t: now }), false);
await t('request to yourself', req('alice', 'alice'), false);
await t('wrong request id', setDoc(doc(db('alice'), 'friendRequests/x'), { from: 'alice', to: 'dave', fromName: 'a', toName: 'd', t: now }), false);
await t('bob reads it', getDoc(doc(db('bob'), 'friendRequests/alice_bob')), true);
await t('carol can\'t read it', getDoc(doc(db('carol'), 'friendRequests/alice_bob')), false);
await t('bob lists his requests', getDocs(query(collection(db('bob'), 'friendRequests'), where('to', '==', 'bob'))), true);

// Accepting
const pair = (a, b) => a < b ? [a, b] : [b, a];
function accept(me, other, extra = {}) {
  const m = pair(me, other); const d = db(me); const b = writeBatch(d);
  b.set(doc(d, `friendships/${m[0]}_${m[1]}`), { members: m, names: { [me]: me, [other]: other }, since: now, ...extra });
  b.delete(doc(d, `friendRequests/${other}_${me}`));
  return b.commit();
}
await t('carol makes herself bob\'s friend', accept('carol', 'bob'), false);
await t('alice accepts her own request', accept('alice', 'bob'), false);
await t('bob accepts', accept('bob', 'alice'), true);
await t('alice reads the friendship', getDoc(doc(db('alice'), 'friendships/alice_bob')), true);
await t('carol can\'t read it', getDoc(doc(db('carol'), 'friendships/alice_bob')), false);
await t('alice lists her friends', getDocs(query(collection(db('alice'), 'friendships'), where('members', 'array-contains', 'alice'))), true);
await t('ask a friend again', req('alice', 'bob'), false);
await t('rename the friendship', updateDoc(doc(db('alice'), 'friendships/alice_bob'), { names: { alice: 'x', bob: 'y' } }), false);

// Blocks
await t('dave blocks erin', setDoc(doc(db('dave'), 'friendBlocks/dave/blocked/erin'), { t: 1 }), true);
await t('erin can\'t ask dave', req('erin', 'dave'), false);
await t('erin can\'t read dave\'s blocks', getDoc(doc(db('erin'), 'friendBlocks/dave/blocked/erin')), false);

// Gifts
const gift = (from, to, n, extra = {}) => setDoc(doc(db(from), `friendGifts/${from}_${day}_${n}`),
  { from, to, fromName: from, gift: '{"gold":10}', day, n, t: now, claimed: false, ...extra });
await env.withSecurityRulesDisabled(async c => {
  const f = c.firestore();
  await setDoc(doc(f, 'presence/carol'), { n: 'Carol', a: '', t: 1, off: false });
  await setDoc(doc(f, 'presence/bob'), { n: 'Bob', a: '', t: 1, off: false });
});
await t('gift to a friend', gift('alice', 'bob', 1), true);
await t('gift to a player who never opened 12.8', gift('alice', 'frank', 2), false);
await t('reuse a slot', gift('alice', 'bob', 1), false);
await t('gift to any player (not a friend)', gift('alice', 'carol', 2), true);
for (let n = 3; n <= 5; n++) await t(`gift ${n}`, gift('alice', 'bob', n), true);
await t('a sixth gift', gift('alice', 'bob', 6), false);
await t('slot with the wrong day', setDoc(doc(db('bob'), `friendGifts/bob_${day - 1}_1`), { from: 'bob', to: 'alice', fromName: 'b', gift: '{}', day: day - 1, n: 1, t: now, claimed: false }), false);
await t('gift already claimed', gift('bob', 'alice', 1, { claimed: true }), false);
await t('gift in someone else\'s name', setDoc(doc(db('carol'), `friendGifts/bob_${day}_2`), { from: 'bob', to: 'alice', fromName: 'b', gift: '{}', day, n: 2, t: now, claimed: false }), false);
await t('bob lists his gifts', getDocs(query(collection(db('bob'), 'friendGifts'), where('to', '==', 'bob'), where('claimed', '==', false))), true);
await t('carol reads a gift', getDoc(doc(db('carol'), `friendGifts/alice_${day}_1`)), false);
await t('bob claims', updateDoc(doc(db('bob'), `friendGifts/alice_${day}_1`), { claimed: true }), true);
await t('alice claims her own gift', updateDoc(doc(db('alice'), `friendGifts/alice_${day}_2`), { claimed: true }), false);
await t('bob changes the gift', updateDoc(doc(db('bob'), `friendGifts/alice_${day}_2`), { gift: '{"gold":99999}' }), false);
await t('delete today\'s gift', deleteDoc(doc(db('bob'), `friendGifts/alice_${day}_1`)), false);
await env.withSecurityRulesDisabled(async c => {
  await setDoc(doc(c.firestore(), `friendGifts/alice_${day - 3}_1`), { from: 'alice', to: 'bob', fromName: 'a', gift: '{}', day: day - 3, n: 1, t: 1, claimed: true });
});
await t('delete an old gift', deleteDoc(doc(db('bob'), `friendGifts/alice_${day - 3}_1`)), true);

// Unfriending
await t('carol unfriends them', deleteDoc(doc(db('carol'), 'friendships/alice_bob')), false);
await t('alice unfriends bob', deleteDoc(doc(db('alice'), 'friendships/alice_bob')), true);
await env.withSecurityRulesDisabled(async c => {
  await setDoc(doc(c.firestore(), 'presence/dave'), { n: 'Dave', a: '', t: 1, off: false });
});
await t('blocked player can\'t gift', setDoc(doc(db('erin'), `friendGifts/erin_${day}_1`), { from: 'erin', to: 'dave', fromName: 'e', gift: '{}', day, n: 1, t: now, claimed: false }), false);
await t('others still can', setDoc(doc(db('bob'), `friendGifts/bob_${day}_3`), { from: 'bob', to: 'dave', fromName: 'b', gift: '{}', day, n: 3, t: now, claimed: false }), true);
await t('list who\'s online', getDocs(query(collection(db('bob'), 'presence'), where('t', '>=', new Date(0)))), true);

console.log(`friends: ${pass} passed, ${fail} failed`);
await env.cleanup();
process.exit(fail ? 1 : 0);
