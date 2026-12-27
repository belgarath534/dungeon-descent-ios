import { http } from '@google-cloud/functions-framework';
import admin from 'firebase-admin';
import { getFirestore } from 'firebase-admin/firestore';
import crypto from 'node:crypto';
import http2 from 'node:http2';

// Dungeon Descent Chat's push notifications.
//
// After sending a message, the app calls this with its sign-in token and the
// room ({ kind: "channel" | "dm" | "group", room: id }). The newest message
// by that player in that room (from the last minute) is what's announced, so
// nobody can make it notify text they didn't post. Everyone who asked for
// that room (chat_members/{uid}/private/push) gets an Apple push with their
// chosen game sound, except the sender and anyone who blocked them.
//
// Config: APNS_KEY (secret, the team's .p8; shared with liveActivity),
// APNS_KEY_ID, APNS_TEAM_ID, APNS_TOPIC (default com.dungeon.descent.chat).

admin.initializeApp();
const db = getFirestore(admin.app(), 'dungeon-descent');
const TOPIC = process.env.APNS_TOPIC || 'com.dungeon.descent.chat';
// Counts as "in the app" when it checked in this recently (ChatService.beat runs every 60 s while open).
const ACTIVE_MS = 70 * 1000;

let jwtCache = { token: '', at: 0 };
function apnsJwt() {
  const now = Math.floor(Date.now() / 1000);
  if (jwtCache.token && now - jwtCache.at < 40 * 60) return jwtCache.token;
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const data = b64({ alg: 'ES256', kid: process.env.APNS_KEY_ID }) + '.' + b64({ iss: process.env.APNS_TEAM_ID, iat: now });
  const sig = crypto.sign('sha256', Buffer.from(data), { key: process.env.APNS_KEY, dsaEncoding: 'ieee-p1363' });
  jwtCache = { token: data + '.' + sig.toString('base64url'), at: now };
  return jwtCache.token;
}

const sessions = {};
function apnsSession(host) {
  const s = sessions[host];
  if (s && !s.closed && !s.destroyed) return s;
  const n = http2.connect('https://' + host);
  n.on('error', () => { delete sessions[host]; });
  n.on('goaway', () => { delete sessions[host]; });
  sessions[host] = n;
  return n;
}

function push(token, payload, sandbox, collapse) {
  const host = sandbox ? 'api.sandbox.push.apple.com' : 'api.push.apple.com';
  return new Promise((resolve) => {
    const req = apnsSession(host).request({
      ':method': 'POST', ':path': '/3/device/' + token,
      authorization: 'bearer ' + apnsJwt(),
      'apns-push-type': 'alert', 'apns-topic': TOPIC, 'apns-priority': '10',
      ...(collapse ? { 'apns-collapse-id': collapse.slice(0, 64) } : {}),
      'content-type': 'application/json',
    });
    let status = 0, body = '';
    req.on('response', (h) => { status = h[':status']; });
    req.on('data', (c) => { body += c; });
    req.on('end', () => resolve({ status, body }));
    req.on('error', (e) => resolve({ status: 0, body: String(e) }));
    req.setTimeout(10000, () => { req.close(); resolve({ status: 0, body: 'timeout' }); });
    req.end(JSON.stringify(payload));
  });
}

// The sound a person chose for this room ("" = the iPhone's own).
function soundFor(prefs, key) {
  const s = prefs.sounds || {};
  const own = prefs.custom ? s[key] : null;
  const name = own && own !== 'default' ? own : (s.default ?? 'dd-ach-gold');
  return name ? name + '.caf' : 'default';
}

http('chatPush', async (req, res) => {
  // The web chat (chat.html) calls this from the browser: allow it. Every
  // call still needs a player's Firebase sign-in token.
  res.set('Access-Control-Allow-Origin', '*');
  res.set('Access-Control-Allow-Headers', 'Authorization, Content-Type');
  res.set('Access-Control-Allow-Methods', 'POST, OPTIONS');
  if (req.method === 'OPTIONS') { res.status(204).send(''); return; }
  try {
    if (req.method !== 'POST') { res.status(405).send('POST only'); return; }
    const m = (req.get('Authorization') || '').match(/^Bearer (.+)$/);
    if (!m) { res.status(401).json({ error: 'Missing auth token' }); return; }
    let uid;
    try { uid = (await admin.auth().verifyIdToken(m[1])).uid; }
    catch { res.status(401).json({ error: 'Invalid auth token' }); return; }
    const route = (req.path || '').replace(/\/+$/, '');
    if (route.endsWith('/legend')) return await legend(uid, req.body || {}, res);
    if (route.endsWith('/react')) return await reaction(uid, req.body || {}, res);
    if (route.endsWith('/friend')) return await friendPush(uid, req.body || {}, res);
    if (route.endsWith('/gift')) return await giftPush(uid, req.body || {}, res);
    const { kind, room } = req.body || {};
    if (!['channel', 'dm', 'group'].includes(kind) || typeof room !== 'string' || !/^[\w-]{1,128}$/.test(room)) {
      res.status(400).json({ error: 'Bad room' }); return;
    }
    const path = (kind === 'channel' ? 'chat_channels/' : kind === 'dm' ? 'chat_dms/' : 'chat_groups/') + room;
    const roomDoc = await db.doc(path).get();
    if (!roomDoc.exists) { res.status(404).json({ error: 'No such room' }); return; }
    const r = roomDoc.data();

    // The sender's newest message here, from the last minute.
    const recent = await db.collection(path + '/messages').orderBy('ts', 'desc').limit(20).get();
    const msg = recent.docs.find((d) => d.get('uid') === uid);
    if (!msg || Date.now() - msg.get('ts').toMillis() > 60000) { res.json({ sent: 0, note: 'no recent message' }); return; }
    if (msg.get('pushed')) { res.json({ sent: 0, note: 'already sent' }); return; }
    await msg.ref.update({ pushed: true }).catch(() => {});
    const from = msg.get('username') || 'Someone';
    const text = String(msg.get('text') || '').slice(0, 300);

    // Who's in the room, and who asked to be told.
    let members = null, key = kind, title = '', allowed = () => true;
    if (kind === 'dm') { members = r.members || []; title = from; key = 'dm'; }
    else if (kind === 'group') { members = Object.keys(r.members || {}); title = r.name || 'Group'; key = 'group'; }
    else {
      title = '#' + (r.name || room); key = room;
      if (r.testersOnly) {
        allowed = async (id) => { const d = (await db.doc('chat_members/' + id).get()).data() || {};
          return d.mod === true || d.tester === true || id === 'WgqZGmnPKeYIymlMkx0aAg8G2T52'; };
      }
    }
    const prefsDocs = members
      ? (await Promise.all(members.filter((id) => id !== uid).map((id) => db.doc('chat_members/' + id + '/private/push').get()))).filter((d) => d.exists)
      : (await db.collectionGroup('private').get()).docs.filter((d) => d.id === 'push');
    // @mentions: those players hear about it even if they don't follow the room.
    const mentioned = new Set();
    // Usernames can have spaces ("@Dark Knight"): try the word after @, then
    // it with the next words (up to four), and keep every one that's a name.
    let lookups = 0;
    for (const m of text.matchAll(/@([A-Za-z0-9_]+(?: [A-Za-z0-9_]+){0,3})/g)) {
      const words = m[1].split(' ');
      for (let i = 1; i <= words.length && lookups < 20; i++) {
        const name = words.slice(0, i).join(' ');
        if (name.length < 3 || name.length > 20) continue;
        lookups++;
        const n = await db.doc('usernames/' + name.toLowerCase()).get();
        if (n.exists && n.get('uid') !== uid) mentioned.add(n.get('uid'));
      }
    }
    // A reply: the person replied to hears about it too.
    let replyUid = null;
    const replyTo = msg.get('replyTo');
    if (typeof replyTo === 'string' && /^[\w-]{1,128}$/.test(replyTo)) {
      const orig = await db.doc(path + '/messages/' + replyTo).get();
      const author = orig.exists ? (orig.get('uid') === 'hall-of-legends' ? orig.get('about') : orig.get('uid')) : null;
      if (typeof author === 'string' && author !== uid) replyUid = author;
    }
    const whereName = kind === 'channel' ? title : kind === 'group' ? title : 'a private message';
    // Activity (chat_members/{uid}/activity): mentions and replies, for
    // whoever can read this room and hasn't blocked the sender.
    const targets = new Map();
    for (const id of mentioned) targets.set(id, 'mention');
    if (replyUid) targets.set(replyUid, 'reply');
    await Promise.all([...targets].map(async ([id, type]) => {
      if (members ? !members.includes(id) : !(await allowed(id))) return;
      if (!(await db.doc('chat_members/' + id).get()).exists) return;
      if ((await db.doc('chat_members/' + id + '/blocks/' + uid).get()).exists) return;
      await db.doc('chat_members/' + id + '/activity/' + type + '_' + msg.id).set({
        type, from, fromUid: uid, text: text.slice(0, 200), kind, room, where: whereName, mid: msg.id,
        ts: admin.firestore.FieldValue.serverTimestamp() });
    })).catch((e) => console.warn('activity', e));
    let sent = 0;
    await Promise.all(prefsDocs.map(async (d) => {
      const id = d.ref.parent.parent.id;
      const p = d.data();
      if (id === uid || !p.token) return;
      const isMention = mentioned.has(id);
      const isReply = id === replyUid;
      const wants = isMention || isReply || (kind === 'dm' ? p.dms !== false : kind === 'group' ? p.groups !== false : (p.channels || []).includes(room));
      if (!wants) return;
      if ((await db.doc('chat_members/' + id + '/blocks/' + uid).get()).exists) return;
      if (!(await allowed(id))) return;
      // In the app right now (it checks in every 60 seconds while open): they
      // see the message there, so no banner or sound on top of it.
      const seen = (await db.doc('chat_members/' + id).get()).get('lastSeen');
      if (seen && typeof seen.toMillis === 'function' && Date.now() - seen.toMillis() < ACTIVE_MS) return;
      const body = kind === 'dm' ? text : from + ': ' + text;
      const where = whereName;
      // 1.2: say where it is ("New message in #general"), not only "#general".
      const heading = isReply && kind !== 'dm' ? from + ' replied to you in ' + where : isMention ? from + ' mentioned you in ' + where
        : kind === 'dm' ? 'Message from ' + from : 'New message in ' + title;
      const payload = { aps: { alert: { title: heading, body },
                               sound: soundFor(p, key), 'thread-id': kind + ':' + room },
                        kind, room, mid: msg.id };
      const out = await push(p.token, payload, p.env === 'sandbox', null);
      if (out.status === 200) sent++;
      else if (out.status === 410 || /BadDeviceToken|Unregistered/.test(out.body)) await d.ref.update({ token: admin.firestore.FieldValue.delete() }).catch(() => {});
      else console.warn('APNs', out.status, out.body);
    }));
    res.json({ sent });
  } catch (e) {
    console.error(e);
    res.status(500).json({ error: String(e && e.message || e) });
  }
});

// ── #hall-of-legends: big moments posted by the game ──
//
// The game (signed in) calls /legend with an event; the post is written
// here, from a fixed sentence per event (never the player's own text), as
// "Hall of Legends", at most once every 10 minutes per player, and only for
// chat members who haven't turned it off (private/push: legends false).
// GameData.dungeons in DungeonCore (the same names as the web version).
const DUNGEONS = ['Crypt of Malachar', 'The Ashbound Wastes', 'Frosthold Abyss', 'The Sunken Archives', 'The Hollow',
  'The Whispering Forest', 'The Infernal Descent', 'The Abyssal Deep', 'The Shadow World', 'The Sky Ruins'];
const DIFFICULTIES = ['Wanderer', 'Ironblood', 'Condemned', 'Forsaken', 'Nightmare', 'Insane', 'Impossible'];
const LEGEND_ROOM = 'hall-of-legends';
const SPIRE_TOP = 1800; // The Time Eater's floor (DungeonCore Spire.swift)

async function legend(uid, b, res) {
  if (b.event === 'coop') return await coopRoom(uid, b, res);
  if (b.event === 'voidreaper') return await voidReaper(uid, b, res);
  const memberDoc = await db.doc('chat_members/' + uid).get();
  if (!memberDoc.exists) { res.json({ posted: false, note: 'not a chat member' }); return; }
  const member = memberDoc.data();
  if ((await db.doc('chat_bans/' + uid).get()).exists) { res.json({ posted: false, note: 'banned' }); return; }
  const prefs = (await db.doc('chat_members/' + uid + '/private/push').get()).data() || {};
  if (prefs.legends === false) { res.json({ posted: false, note: 'turned off' }); return; }
  const floor = Number.isInteger(b.floor) ? b.floor : 0;
  // The top of The Spire (floor 1800, The Time Eater) happens once in a
  // player's life: it's posted even right after another post (the 10-minute
  // wait would otherwise drop it for good, since the game sends it once).
  const once = (b.event === 'spire' && floor >= SPIRE_TOP) || b.event === 'timeeater';
  const last = member.lastLegendAt ? member.lastLegendAt.toMillis() : 0;
  if (!once && Date.now() - last < 10 * 60 * 1000) { res.json({ posted: false, note: 'too soon' }); return; }
  if (b.event === 'timeeater') {
    // Once per player, ever.
    if (member.timeEaterPosted) { res.json({ posted: false, note: 'already posted' }); return; }
  }
  const name = member.username;
  const cls = typeof b.cls === 'string' && /^[A-Za-z ]{2,20}$/.test(b.cls) ? b.cls : null;
  let text = null;
  if (b.event === 'victory' && DUNGEONS.includes(b.dungeon) && DIFFICULTIES.includes(b.difficulty))
    text = `🏆 ${name} conquered ${b.dungeon} on ${b.difficulty}` + (cls ? ` as ${/^[AEIOU]/i.test(cls) ? 'an' : 'a'} ${cls}!` : '!');
  else if (b.event === 'endless' && floor >= 25 && floor % 25 === 0 && floor <= 100000)
    text = `⬇️ ${name} reached floor ${floor} in Endless Descent!`;
  else if (b.event === 'spire' && floor >= SPIRE_TOP && floor <= 10000)
    text = `🗼👑 ${name} reached the top of The Spire! Floor ${SPIRE_TOP}, where The Time Eater waits.`;
  else if (b.event === 'spire' && floor >= 10 && floor % 10 === 0 && floor <= 10000)
    text = `🗼 ${name} climbed to floor ${floor} of The Spire!`;
  else if (b.event === 'timeeater')
    text = `⏳👑 ${name} defeated The Time Eater and conquered all ${SPIRE_TOP} floors of The Spire!` + (cls ? ` (${/^[AEIOU]/i.test(cls) ? 'an' : 'a'} ${cls})` : '');
  if (!text) { res.status(400).json({ error: 'Unknown event' }); return; }
  const chan = await db.doc('chat_channels/' + LEGEND_ROOM).get();
  if (!chan.exists) { res.json({ posted: false, note: 'no hall-of-legends channel' }); return; }
  await db.collection('chat_channels/' + LEGEND_ROOM + '/messages').add({
    uid: 'hall-of-legends', username: 'Hall of Legends', text, about: uid, ts: admin.firestore.FieldValue.serverTimestamp(), pushed: true });
  await memberDoc.ref.update(Object.assign({ lastLegendAt: admin.firestore.FieldValue.serverTimestamp() },
    b.event === 'timeeater' ? { timeEaterPosted: true } : {}));
  // A Hall of Legends moment is rare, so it notifies everyone with
  // notifications on (not only those following the channel), unless they
  // turned Hall of Legends notifications off (private/push: hallPush false).
  // The player it's about gets their own "You made the Hall of Legends".
  const docs = (await db.collectionGroup('private').get()).docs.filter((d) => d.id === 'push');
  const title = '#' + (chan.get('name') || LEGEND_ROOM);
  const mine = '🏛 You\'re in the Hall of Legends! You ' + text.replace(/^\S+\s+/, '').replace(name + ' ', '');
  let sent = 0;
  await Promise.all(docs.map(async (d) => {
    const id = d.ref.parent.parent.id, p = d.data();
    if (!p.token || p.hallPush === false) return;
    const body = id === uid ? mine : text;
    const payload = { aps: { alert: { title, body }, sound: soundFor(p, LEGEND_ROOM),
                             'thread-id': 'channel:' + LEGEND_ROOM }, kind: 'channel', room: LEGEND_ROOM };
    const out = await push(p.token, payload, p.env === 'sandbox', null);
    if (out.status === 200) sent++;
  }));
  res.json({ posted: true, sent });
}

// ── The Void Reaper in #hall-of-legends ──
//
// The game that wrote the change (its transaction went in) calls /legend
// with { event: "voidreaper", kind, cycle }. The post is checked against
// the game's own record (void_reaper in the Realtime Database, readable by
// anyone), so a kind that didn't happen is refused, and written once per
// cycle and kind (a create-once document), however many games report it.
// Any signed-in player can report it: the news isn't about them.
const VR_DB = 'https://dungeon-descent-fbaf2-default-rtdb.firebaseio.com/void_reaper.json';
const VR_KINDS = ['awake', 'phase2', 'phase3', 'defeated', 'cursed'];

function voidReaperCheck(s, kind, cycle, now) {
  if (!s || !VR_KINDS.includes(kind) || !Number.isFinite(cycle) || cycle <= 0) return null;
  const posted = s.posted || {};
  const hp = (n) => Number(n || 0).toLocaleString('en-US');
  switch (kind) {
    case 'awake':
      if (!s.awake || s.countdownStart !== cycle || !posted.awake) return null;
      return `🌑 THE VOID REAPER HAS AWAKENED. ${hp(s.totalHp)} HP and 48 hours. Every player fights it together. Open Dungeon Descent and strike!`;
    case 'phase2':
      if (s.countdownStart !== cycle || !posted.phase2) return null;
      return `⚡ The Void Reaper enters Phase 2 — The Void Hungers. ${hp(s.currentHp)} HP left. Keep pushing!`;
    case 'phase3':
      if (s.countdownStart !== cycle || !posted.phase3) return null;
      return `🔥 FINAL PHASE — The Void Reaper has ${hp(s.currentHp)} HP left. Finish it!`;
    case 'defeated':
      if (s.lastDefeatedCycle !== cycle) return null;
      return '🌑👑 The Void Reaper has been defeated! Everyone who struck earns 2,000 gold and 50 Mystery Coins. The dungeons are safe. For now.';
    case 'cursed':
      if (s.windowExpiredAt !== cycle || !(s.punishmentUntil > now)) return null;
      return '💀 The Void Reaper was not stopped. Every dungeon is cursed for 24 hours: enemies 50% stronger.';
  }
  return null;
}

async function voidReaper(uid, b, res) {
  const kind = b.kind, cycle = Number(b.cycle);
  let s = null;
  try { s = await (await fetch(VR_DB)).json(); } catch (e) { res.status(502).json({ error: 'Void Reaper record unavailable' }); return; }
  const text = voidReaperCheck(s, kind, cycle, Date.now());
  if (!text) { res.json({ posted: false, note: 'not so' }); return; }
  try {
    await db.doc('chat_legend_once/voidreaper-' + cycle + '-' + kind).create({ uid, at: admin.firestore.FieldValue.serverTimestamp() });
  } catch (e) {
    res.json({ posted: false, note: 'already posted' });
    return;
  }
  const chan = await db.doc('chat_channels/' + LEGEND_ROOM).get();
  if (!chan.exists) { res.json({ posted: false, note: 'no hall-of-legends channel' }); return; }
  await db.collection('chat_channels/' + LEGEND_ROOM + '/messages').add({
    uid: 'hall-of-legends', username: 'Hall of Legends', text, ts: admin.firestore.FieldValue.serverTimestamp(), pushed: true });
  // The wake, the kill and the curse notify everyone with Hall of Legends
  // notifications on; the phases are only posted.
  if (kind === 'phase2' || kind === 'phase3') { res.json({ posted: true, sent: 0 }); return; }
  const docs = (await db.collectionGroup('private').get()).docs.filter((d) => d.id === 'push');
  const title = '#' + (chan.get('name') || LEGEND_ROOM);
  let sent = 0;
  await Promise.all(docs.map(async (d) => {
    const p = d.data();
    if (!p.token || p.hallPush === false || p.legends === false) return;
    const payload = { aps: { alert: { title, body: text }, sound: soundFor(p, LEGEND_ROOM),
                             'thread-id': 'channel:' + LEGEND_ROOM }, kind: 'channel', room: LEGEND_ROOM };
    const out = await push(p.token, payload, p.env === 'sandbox', null);
    if (out.status === 200) sent++;
  }));
  res.json({ posted: true, sent });
}

// ── 1.2: friend requests and gifts from the game ──
//
// After sending a friend request or a gift, the game calls /friend { to } or
// /gift { id }. The request or gift is read from the database, so nobody can
// make it say something that didn't happen; each one notifies once
// (chat_push_once), and only players with DD Chat who haven't turned it off
// (private/push: friends false, gifts false) or blocked the sender.
async function notifyOnce(key) {
  try { await db.doc('chat_push_once/' + key).create({ at: admin.firestore.FieldValue.serverTimestamp() }); return true; }
  catch (e) { return false; }
}

async function pushTo(to, from, flag, title, body, res) {
  if ((await db.doc('friendBlocks/' + to + '/blocked/' + from).get()).exists) { res.json({ sent: 0, note: 'blocked' }); return; }
  const p = (await db.doc('chat_members/' + to + '/private/push').get()).data() || {};
  if (!p.token || p[flag] === false) { res.json({ sent: 0, note: 'no DD Chat notifications' }); return; }
  const payload = { aps: { alert: { title, body }, sound: soundFor(p, 'friends'), 'thread-id': 'friends' }, kind: 'friends' };
  const out = await push(p.token, payload, p.env === 'sandbox', null);
  res.json({ sent: out.status === 200 ? 1 : 0 });
}

const fresh = (t) => t && typeof t.toMillis === 'function' && Date.now() - t.toMillis() < 5 * 60 * 1000;

async function friendPush(uid, b, res) {
  const to = b.to;
  if (typeof to !== 'string' || !/^[\w-]{1,128}$/.test(to)) { res.status(400).json({ error: 'Bad player' }); return; }
  // A new request, or their request just accepted (a friendship you're in).
  const reqDoc = await db.doc('friendRequests/' + uid + '_' + to).get();
  const pair = [uid, to].sort().join('_');
  const fr = reqDoc.exists ? null : await db.doc('friendships/' + pair).get();
  if (reqDoc.exists && fresh(reqDoc.get('t'))) {
    if (!(await notifyOnce('friend-' + reqDoc.id + '-' + reqDoc.get('t').toMillis()))) { res.json({ sent: 0, note: 'already sent' }); return; }
    const name = String(reqDoc.get('fromName') || 'Someone').slice(0, 40);
    return await pushTo(to, uid, 'friends', '👥 Friend request', name + ' wants to be friends in Dungeon Descent. Open Friends in the game to answer.', res);
  }
  if (fr && fr.exists && fresh(fr.get('since'))) {
    if (!(await notifyOnce('friendship-' + pair))) { res.json({ sent: 0, note: 'already sent' }); return; }
    const name = String((fr.get('names') || {})[uid] || 'Someone').slice(0, 40);
    return await pushTo(to, uid, 'friends', '👥 New friend', name + ' accepted your friend request.', res);
  }
  res.json({ sent: 0, note: 'nothing new' });
}

async function giftPush(uid, b, res) {
  const id = b.id;
  if (typeof id !== 'string' || !/^[\w-]{1,200}$/.test(id)) { res.status(400).json({ error: 'Bad gift' }); return; }
  const g = await db.doc('friendGifts/' + id).get();
  if (!g.exists || g.get('from') !== uid || g.get('claimed') === true || !fresh(g.get('t'))) { res.json({ sent: 0, note: 'no such new gift' }); return; }
  if (!(await notifyOnce('gift-' + id))) { res.json({ sent: 0, note: 'already sent' }); return; }
  const name = String(g.get('fromName') || 'Someone').slice(0, 40);
  return await pushTo(g.get('to'), uid, 'gifts', '🎁 You got a gift', name + ' sent you a gift. Open Friends in Dungeon Descent to open it.', res);
}

// ── Reactions: "Sebastian reacted 🔥 to your message" ──
//
// After reacting (or taking a reaction back), the app calls /react with
// { kind, room, mid }. The reaction is read from the message itself, so
// nobody can claim one they didn't make. The message's author gets an
// Activity item (one per person per message: a new emoji replaces it) and,
// unless they turned it off (private/push: reactions false), a push. A
// Hall of Legends post counts as the player it's about.
async function reaction(uid, b, res) {
  const { kind, room, mid } = b;
  if (!['channel', 'dm', 'group'].includes(kind) || typeof room !== 'string' || !/^[\w-]{1,128}$/.test(room)
      || typeof mid !== 'string' || !/^[\w-]{1,128}$/.test(mid)) { res.status(400).json({ error: 'Bad message' }); return; }
  const path = (kind === 'channel' ? 'chat_channels/' : kind === 'dm' ? 'chat_dms/' : 'chat_groups/') + room;
  const [roomDoc, msg, me] = await Promise.all([db.doc(path).get(), db.doc(path + '/messages/' + mid).get(), db.doc('chat_members/' + uid).get()]);
  if (!roomDoc.exists || !msg.exists || !me.exists) { res.status(404).json({ error: 'No such message' }); return; }
  const author = msg.get('uid') === 'hall-of-legends' ? msg.get('about') : msg.get('uid');
  if (typeof author !== 'string' || author === uid) { res.json({ sent: 0, note: 'your own message' }); return; }
  const r = roomDoc.data();
  if (kind === 'dm' && !(r.members || []).includes(author)) { res.json({ sent: 0 }); return; }
  if (kind === 'group' && !(r.members || {})[author]) { res.json({ sent: 0 }); return; }
  const ref = db.doc('chat_members/' + author + '/activity/react_' + mid + '_' + uid);
  const emoji = (msg.get('reactions') || {})[uid];
  if (!emoji) { await ref.delete().catch(() => {}); res.json({ sent: 0, note: 'removed' }); return; }
  if ((await db.doc('chat_members/' + author + '/blocks/' + uid).get()).exists) { res.json({ sent: 0 }); return; }
  const from = me.get('username') || 'Someone';
  const where = kind === 'channel' ? '#' + (r.name || room) : kind === 'group' ? (r.name || 'Group') : 'a private message';
  const text = String(msg.get('text') || '').slice(0, 200);
  const before = await ref.get();
  if (before.exists && before.get('emoji') === emoji) { res.json({ sent: 0, note: 'same' }); return; }
  await ref.set({ type: 'reaction', emoji, from, fromUid: uid, text, kind, room, where, mid, ts: admin.firestore.FieldValue.serverTimestamp() });
  const p = (await db.doc('chat_members/' + author + '/private/push').get()).data() || {};
  if (!p.token || p.reactions === false) { res.json({ sent: 0 }); return; }
  const names = { '👍': 'thumbs up', '❤️': 'heart', '😂': 'laughing', '🔥': 'fire', '😮': 'wow', '😢': 'sad' };
  const payload = { aps: { alert: { title: from + ' reacted ' + emoji + ' to your message', body: text },
                           sound: soundFor(p, 'reactions'), 'thread-id': 'activity' },
                    kind, room, mid, reaction: names[emoji] || emoji };
  const out = await push(p.token, payload, p.env === 'sandbox', 'react-' + mid);
  res.json({ sent: out.status === 200 ? 1 : 0 });
}

// ── #co-op-rooms: a player opened a co-op room in the game ──
//
// The game calls /legend with { event: "coop", code, dungeon, raid } when its
// host's room is ready. The post is a fixed sentence (never the player's own
// text): the 4-character code and a dungeon from the game's list, at most
// once every 5 minutes per player, for chat members who haven't turned it
// off (private/push: coopPosts false). Followers of #co-op-rooms are notified.
const COOP_ROOM = 'co-op-rooms';
async function coopRoom(uid, b, res) {
  const memberDoc = await db.doc('chat_members/' + uid).get();
  if (!memberDoc.exists) { res.json({ posted: false, note: 'not a chat member' }); return; }
  const member = memberDoc.data();
  if ((await db.doc('chat_bans/' + uid).get()).exists) { res.json({ posted: false, note: 'banned' }); return; }
  const prefs = (await db.doc('chat_members/' + uid + '/private/push').get()).data() || {};
  if (prefs.coopPosts === false) { res.json({ posted: false, note: 'turned off' }); return; }
  const code = typeof b.code === 'string' ? b.code.toUpperCase() : '';
  if (!/^[A-Z0-9]{4}$/.test(code) || !DUNGEONS.includes(b.dungeon)) { res.status(400).json({ error: 'Bad room' }); return; }
  const last = member.lastCoopAt ? member.lastCoopAt.toMillis() : 0;
  if (Date.now() - last < 5 * 60 * 1000) { res.json({ posted: false, note: 'too soon' }); return; }
  const chan = await db.doc('chat_channels/' + COOP_ROOM).get();
  if (!chan.exists) { res.json({ posted: false, note: 'no co-op-rooms channel' }); return; }
  const text = `🤝 ${member.username} opened a ${b.raid === true ? 'raid' : 'co-op'} room in ${b.dungeon}. Room code: ${code.split('').join(' ')}. Join from Co-op in the game!`;
  await db.collection('chat_channels/' + COOP_ROOM + '/messages').add({
    // uid "hall-of-legends": the apps' game-post sender (no profile, report or
    // block buttons on it; a reaction reaches the player it's about).
    uid: 'hall-of-legends', username: 'Co-op Rooms', text, about: uid, ts: admin.firestore.FieldValue.serverTimestamp(), pushed: true });
  await memberDoc.ref.update({ lastCoopAt: admin.firestore.FieldValue.serverTimestamp() });
  const docs = (await db.collectionGroup('private').get()).docs.filter((d) => d.id === 'push');
  let sent = 0;
  await Promise.all(docs.map(async (d) => {
    const id = d.ref.parent.parent.id, p = d.data();
    if (id === uid || !p.token || !(p.channels || []).includes(COOP_ROOM)) return;
    if ((await db.doc('chat_members/' + id + '/blocks/' + uid).get()).exists) return;
    const payload = { aps: { alert: { title: '#' + (chan.get('name') || COOP_ROOM), body: text }, sound: soundFor(p, COOP_ROOM),
                             'thread-id': 'channel:' + COOP_ROOM }, kind: 'channel', room: COOP_ROOM };
    const out = await push(p.token, payload, p.env === 'sandbox', null);
    if (out.status === 200) sent++;
  }));
  res.json({ posted: true, sent });
}
