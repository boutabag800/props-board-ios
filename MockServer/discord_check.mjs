#!/usr/bin/env node
// Self-check for the made-up Discord (discord.mjs): starts the mock server on a spare port, walks every
// sign-in, account, admin and chat route, prints one line per check and a pass/fail count, stops the
// server and exits non-zero on any failure.   node MockServer/discord_check.mjs
// The seed logins are read from seed.json here and are never printed.

import { spawn } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import net from 'node:net';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const SEED = JSON.parse(fs.readFileSync(path.join(HERE, 'seed.json'), 'utf8'));
const OTHER = SEED.others[0];
const PEOPLE = [{ name: 'Rowan Pike' }, { name: 'Sage Marlow' }, { name: 'Indigo Thorne' }, { name: 'Wynn Castell' }];
const sha = s => crypto.createHash('sha256').update(s).digest('base64url');

let pass = 0, fail = 0;
function check(name, ok, detail = '') {
  if (ok) { pass++; console.log(`PASS  ${name}`); } else { fail++; console.log(`FAIL  ${name}${detail ? ' -- ' + detail : ''}`); }
}

const port = await new Promise(res => { const s = net.createServer(); s.listen(0, '127.0.0.1', () => { const p = s.address().port; s.close(() => res(p)); }); });
const BASE = `http://127.0.0.1:${port}`;
const spawnedAt = Date.now();
const child = spawn(process.execPath, [path.join(HERE, 'server.mjs')], { env: { ...process.env, PORT: String(port), SITE_DIR: '', MOCK_LB_DEMO: '0' }, stdio: ['ignore', 'pipe', 'pipe'] });
const stop = () => { try { child.kill(); } catch {} };
process.on('exit', stop);
await new Promise((res, rej) => { child.stdout.on('data', d => { if (String(d).includes('mock props-board API')) res(); }); child.on('exit', () => rej(new Error('server did not start'))); setTimeout(() => rej(new Error('server start timed out')), 15000); });

class Jar {
  m = new Map();
  take(h) { for (const c of h.getSetCookie()) { const kv = c.split(';')[0], i = kv.indexOf('='), k = kv.slice(0, i), v = kv.slice(i + 1); if (/Max-Age=0/i.test(c) || !v) this.m.delete(k); else this.m.set(k, v); } }
  header() { return [...this.m].map(([k, v]) => `${k}=${v}`).join('; '); }
}
async function call(jar, method, p, body) {
  const res = await fetch(BASE + p, { method, redirect: 'manual', headers: { cookie: jar.header(), ...(body !== undefined ? { 'content-type': 'application/json' } : {}) }, body: body !== undefined ? JSON.stringify(body) : undefined });
  jar.take(res.headers);
  const text = await res.text(); let json = null; try { json = JSON.parse(text); } catch {}
  return { status: res.status, text, json, loc: res.headers.get('location'), headers: res.headers };
}
const get = (j, p) => call(j, 'GET', p), post = (j, p, b = {}) => call(j, 'POST', p, b);
const path_ = loc => loc.replace(BASE, '');

// the real round trip: start, the Mock Discord page, pick a person (or Cancel), callback
async function pickPage(jar, startPath) {
  const st = await get(jar, startPath);
  if (st.status !== 302 || !st.loc.startsWith('/__discord/authorize?state=')) return { st };
  const pg = await get(jar, st.loc);
  const people = [...pg.text.matchAll(/class="person" href="([^"]+)"/g)].map(m => m[1].replace(/&amp;/g, '&'));
  const cancel = (/class="cancel" href="([^"]+)"/.exec(pg.text) || [])[1]?.replace(/&amp;/g, '&');
  return { st, pg, people, cancel };
}
async function webSignIn(jar, i, link) {
  const { people } = await pickPage(jar, '/auth/discord/start' + (link ? `?link=${link}` : ''));
  return get(jar, people[i]);
}
async function appSignIn(i, link) {
  const verifier = crypto.randomBytes(32).toString('base64url'), challenge = sha(verifier), jar = new Jar();
  const { people } = await pickPage(jar, `/auth/discord/start?app=${challenge}${link ? `&link=${link}` : ''}`);
  const cb = await get(jar, people[i]);
  const code = (/^propsboard:\/\/auth\?code=(.+)$/.exec(cb.loc || '') || [])[1];
  return { cb, code, verifier, challenge };
}
const errPage = (r, status, word) => r.status === status && /text\/html/.test(r.headers.get('content-type')) && r.text.includes('Back To Props Board') && r.text.includes('href="/"') && (!word || r.text.includes(word));
const longPw = () => 'Lt' + crypto.randomBytes(5).toString('hex') + '9x';

try {
  // ---------- config, defaults, helpers ----------
  const anon = new Jar();
  let r = await get(anon, '/auth/config');
  check('config defaults: Discord, password and chat all on', r.json && r.json.discord === true && r.json.password === true && r.json.chat === true);
  check('no session: /api/me is 401', (await get(anon, '/api/me')).status === 401);
  r = await get(anon, '/auth/discord/start?app=short');
  check('start refuses an app challenge that does not look like one (400 page)', errPage(r, 400));

  // ---------- website round trip ----------
  const W1 = new Jar();
  const pp = await pickPage(W1, '/auth/discord/start');
  check('start redirects to the local Mock Discord page', pp.st.status === 302 && pp.st.loc.startsWith('/__discord/authorize?state='));
  check('start sets an HttpOnly pb_oauth cookie', (pp.st.headers.getSetCookie().find(c => c.startsWith('pb_oauth=')) || '').includes('HttpOnly'));
  check('Mock Discord page: title, four people, Cancel', /<title>Mock Discord<\/title>/.test(pp.pg.text) && pp.people.length === 4 && !!pp.cancel && PEOPLE.every(p => pp.pg.text.includes(p.name)));
  let cb = await get(W1, pp.people[0]);
  check('callback (website) sets pb_auth, clears pb_oauth, redirects to /', cb.status === 302 && cb.loc === '/' && W1.m.has('pb_auth') && !W1.m.has('pb_oauth') && !W1.m.has('pb_session'));
  r = await get(W1, '/api/me');
  const id1 = r.json && r.json.user;
  check('/api/me after Discord sign-in: new d account with profile', r.status === 200 && /^d\d{18}$/.test(id1) && r.json.name === 'Rowan Pike' && r.json.handle === 'rowanpike' && r.json.discord === true && r.json.link === false && r.json.pw === false && r.json.admin === false && /^http:.*\/__img\/avatar-0\.png$/.test(r.json.avatar));
  r = await get(anon, r.json.avatar.replace(BASE, ''));
  check('avatar is a local PNG', r.status === 200 && r.headers.get('content-type') === 'image/png');
  r = await get(W1, pp.people[0]);
  check('a code is single use (second callback is an error page)', r.status === 400 || r.status === 409);

  // state, cancel, errors
  const W2 = new Jar();
  const p2 = await pickPage(W2, '/auth/discord/start');
  r = await get(W2, p2.people[1].replace(/state=[^&]*/, 'state=wrong'));
  check('callback with a different state: error page, never 200, cookie cleared', errPage(r, 400) && !W2.m.has('pb_oauth'));
  r = await get(anon, p2.people[1]);
  check('callback without the pb_oauth cookie: error page', errPage(r, 400));
  const W3 = new Jar();
  const p3 = await pickPage(W3, '/auth/discord/start');
  r = await get(W3, p3.cancel);
  check('Cancel (website): error page "canceled", not 200', errPage(r, 400, 'canceled'));
  const vA = crypto.randomBytes(32).toString('base64url'), W4 = new Jar();
  const p4 = await pickPage(W4, `/auth/discord/start?app=${sha(vA)}`);
  r = await get(W4, p4.cancel);
  check('Cancel (app): redirects to propsboard://auth?error=canceled', r.status === 302 && r.loc === 'propsboard://auth?error=canceled');

  // ---------- app round trip ----------
  let a = await appSignIn(1);
  check('callback (app): redirects to propsboard://auth?code=...', a.cb.status === 302 && !!a.code && !(a.cb.headers.getSetCookie().some(c => c.startsWith('pb_auth='))));
  const X = new Jar();
  r = await post(X, '/auth/app/exchange', { code: a.code, verifier: 'not-the-verifier' });
  check('exchange with a wrong verifier: 401 expired', r.status === 401 && r.json.error === 'expired');
  r = await post(X, '/auth/app/exchange', { code: a.code, verifier: a.verifier });
  check('a failed exchange deletes the code', r.status === 401 && r.json.error === 'expired');
  a = await appSignIn(1);
  r = await post(X, '/auth/app/exchange', { code: a.code, verifier: a.verifier });
  const tokenSage = r.json && r.json.token;
  check('exchange with the real SHA-256 verifier: ok, profile, token, cookie', r.status === 200 && r.json.ok === true && /^d\d{18}$/.test(r.json.user) && r.json.admin === false && r.json.name === 'Sage Marlow' && /\/__img\//.test(r.json.avatar) && tokenSage === X.m.get('pb_auth'));
  const T = new Jar(); T.m.set('pb_auth', tokenSage);
  check('the token works as the pb_auth cookie', (await get(T, '/api/me')).json.user === r.json.user);
  r = await post(new Jar(), '/auth/app/exchange', { code: a.code, verifier: a.verifier });
  check('a used code is refused', r.status === 401 && r.json.error === 'expired');
  const sageUser = (await get(X, '/api/me')).json.user;
  // five Discord sessions at most
  const many = [];
  for (let i = 0; i < 6; i++) { const j = new Jar(); await webSignIn(j, 1); many.push(j); }
  const alive = (await Promise.all(many.map(j => get(j, '/api/me')))).filter(x => x.status === 200).length;
  check('at most 5 Discord sessions per account (the oldest is dropped)', alive === 5 && (await get(X, '/api/me')).status === 401, `alive=${alive}`);
  const SAGE = many[5];

  // three more people, one session each
  const W_in = new Jar(); await webSignIn(W_in, 2);
  const W_out = new Jar(); await webSignIn(W_out, 3);
  const A = new Jar(); const wa = await webSignIn(A, 0);                         // Rowan, second session on the same account
  check('same person signs in again: same account', (await get(A, '/api/me')).json.user === id1);

  // ---------- password sessions, logout ----------
  const ADM = new Jar();
  r = await post(ADM, '/login', { username: SEED.username, password: 'wrong-password-1' });
  check('seed login with a wrong password: 401', r.status === 401);
  r = await post(ADM, '/login', { username: SEED.username, password: SEED.password });
  check('seed login still works and sets pb_auth', r.status === 200 && r.json.ok === true && ADM.m.has('pb_auth') && !ADM.m.has('pb_session'));
  r = await get(ADM, '/api/me');
  check('/api/me for the seed login: admin, pw, link, no Discord', r.json.admin === true && r.json.pw === true && r.json.discord === false && r.json.link === true && r.json.handle === null && r.json.avatar === null && r.json.name === r.json.user);
  const adminUser = r.json.user;
  const LOUT = new Jar(); await post(LOUT, '/login', { username: SEED.username, password: SEED.password });
  r = await post(LOUT, '/logout');
  check('logout ends that session and clears the cookie', r.status === 200 && (await get(LOUT, '/api/me')).status === 401 && !LOUT.m.has('pb_auth'));
  const OT = new Jar(); r = await post(OT, '/login', { username: OTHER.username, password: OTHER.password });
  check('the second seed account can sign in (pw session)', r.status === 200 && (await get(OT, '/api/me')).json.pw === true);
  r = await get(OT, '/api/watchlist');
  const otherPicks = r.json.items.length;
  check('the second seed account has its own 2 or 3 picks; the admin has none of them', otherPicks >= 2 && otherPicks <= 3 && (await get(ADM, '/api/watchlist')).json.items.length === 0);
  r = await get(OT, '/api/presets');
  check('the second seed account has a saved filter of its own', r.json.items.length === 1);
  check('signup while Discord sign-in is on: 403 discord', (await post(anon, '/signup', { username: 'newperson1', note: '' })).json.error === 'discord');

  // ---------- link by token ----------
  r = await post(OT, '/api/link/start');
  const tok1 = r.json && r.json.token;
  check('POST /api/link/start gives a token', r.status === 200 && typeof tok1 === 'string' && tok1.length > 10);
  check('link/start needs a session', (await post(anon, '/api/link/start')).status === 401);
  const o1 = await pickPage(OT, `/auth/discord/start?link=${tok1}`);
  cb = await get(OT, o1.people[0]);                                           // Rowan: his own empty d account is removed
  r = await get(OT, '/api/me');
  check('link by token: the older account takes over Rowan\'s Discord (empty d account removed)', cb.status === 302 && cb.loc === '/' && r.json.user === OTHER.username && r.json.discord === true && r.json.name === 'Rowan Pike' && r.json.link === false && r.json.pw === false);
  check('link by token: picks and filters kept', (await get(OT, '/api/watchlist')).json.items.length === otherPicks && (await get(OT, '/api/presets')).json.items.length === 1);
  check('the empty d account is gone (its session ends)', (await get(W1, '/api/me')).status === 401 && (await get(A, '/api/me')).status === 401);
  const J = new Jar(); const reuseP = await pickPage(J, `/auth/discord/start?link=${tok1}`);
  r = await get(J, reuseP.people[0]);
  check('a used link token: error page "ran out" (expired)', errPage(r, 400, 'ran out'));
  const aExp = await appSignIn(0, 'nonsense');
  check('a made-up link token in the app: error=expired', aExp.cb.loc === 'propsboard://auth?error=expired');

  // admin links first so the Dashboard has sample picks: taken, linked
  const lt2 = (await post(ADM, '/api/link/start')).json.token;
  await post(W_in, '/api/watchlist', { game: 'g', player: 'p1', stat: 'points', line: 20.5, game_time: 't', on: true, sport: 'NBA' });
  r = await webSignIn(ADM, 2, lt2);
  check('taken: Discord account of another account that has picks (website, 409 page)', errPage(r, 409, 'Have An Older Account?'));
  const ltA = (await post(ADM, '/api/link/start')).json.token;
  a = await appSignIn(2, ltA);
  check('taken (app): error=taken', a.cb.loc === 'propsboard://auth?error=taken');
  const OT2 = new Jar(); await post(OT2, '/login', { username: OTHER.username, password: OTHER.password });   // fresh password session (the old one is Discord now)
  const lt3 = (await post(OT2, '/api/link/start')).json.token;
  r = await webSignIn(OT2, 1, lt3);                                            // Sage, who is not the account's Discord
  check('linked: this account already has a different Discord (website 409 page)', errPage(r, 409, 'different Discord'));
  const lt4 = (await post(OT2, '/api/link/start')).json.token;
  a = await appSignIn(1, lt4);
  check('linked (app): error=linked', a.cb.loc === 'propsboard://auth?error=linked');
  check('a refused link leaves the empty d account in place', (await get(SAGE, '/api/me')).status === 200);

  // ---------- link by password ----------
  const accName = 'linktest1', accPw = longPw();
  r = await post(ADM, '/api/admin/users', { username: accName, password: accPw });
  check('admin adds an older password account', r.status === 200 && r.json.ok === true);
  const plainName = 'plainone', plainPw = longPw();
  await post(ADM, '/api/admin/users', { username: plainName, password: plainPw });
  const L = W_out;                                                           // Wynn's d account (not in the server)
  await post(L, '/api/watchlist', { game: 'g', player: 'p9', stat: 'assists', line: 5.5, game_time: 't', on: true, sport: 'NBA' });
  await post(L, '/api/presets', { name: 'Mine', data: { a: 1 } });
  r = await post(ADM, '/api/link/password', { username: accName, password: accPw });
  check('link/password from a password session: 400 own', r.status === 400 && r.json.error === 'own');
  r = await post(OT, '/api/link/password', { username: accName, password: accPw });
  check('link/password from an old account with Discord: 400 own', r.status === 400 && r.json.error === 'own');
  r = await post(L, '/api/link/password', { username: accName, password: 'Wrong0000000' });
  check('link/password wrong password: 401 wrong', r.status === 401 && r.json.error === 'wrong');
  r = await post(L, '/api/link/password', { username: OTHER.username, password: OTHER.password });
  check('link/password to an account that already has Discord: 409 linked', r.status === 409 && r.json.error === 'linked');
  r = await post(L, '/api/link/password', { username: accName, password: accPw });
  const oldTok = r.json && r.json.token;
  check('link/password ok: old username, Discord profile, new token and cookie', r.status === 200 && r.json.ok && r.json.user === accName && r.json.name === 'Wynn Castell' && r.json.admin === false && oldTok === L.m.get('pb_auth'));
  r = await get(L, '/api/me');
  check('/api/me after link/password: old username, Discord, pw false', r.json.user === accName && r.json.discord === true && r.json.pw === false);
  check('link/password: the d account\'s picks and filters were added', (await get(L, '/api/watchlist')).json.items.length === 1 && (await get(L, '/api/presets')).json.items.length === 1);
  check('link/password: the d row is gone', !(await get(ADM, '/api/admin/users')).json.users.some(u => /^d\d{18}$/.test(u.username) && u.name === 'Wynn Castell'));
  // rate limit: five wrong tries, then slow
  const RL = new Jar(); await webSignIn(RL, 2);
  const tries = []; for (let i = 0; i < 6; i++) tries.push((await post(RL, '/api/link/password', { username: 'nobody.here', password: 'Wrong0000000' })).status);
  check('link/password is rate limited: 429 slow after five wrong tries', tries.slice(0, 5).every(s => s === 401) && tries[5] === 429, tries.join(','));
  r = await post(RL, '/api/link/password', { username: 'nobody.here', password: 'Wrong0000000' });
  check('slow answer shape', r.json && r.json.error === 'slow');

  // ---------- admin ----------
  r = await get(ADM, '/api/admin/users');
  const list = r.json.users;
  check('admin users: new fields, admin row left out, newest sign-in first', list.length > 5 && !list.some(u => u.username === adminUser) && list.every(u => ['username', 'created_at', 'last_login', 'name', 'handle', 'avatar', 'discord', 'blocked', 'picks'].every(k => k in u)) && list.slice(0, -1).every((u, i) => (u.last_login || '') >= (list[i + 1].last_login || '')));
  const linkRow = list.find(u => u.username === accName);
  check('admin users: a linked account shows its Discord profile and pick count', linkRow && linkRow.discord === true && linkRow.name === 'Wynn Castell' && linkRow.picks === 1 && linkRow.blocked === false);
  check('a plain account shows discord false', list.some(u => u.username === 'sam' && u.discord === false && u.name === null));
  check('non-admin gets 403 on admin routes', (await get(OT, '/api/admin/users')).status === 403 && (await get(W_in, '/api/admin/settings')).status === 403);
  r = await get(ADM, '/api/admin/settings');
  const s0 = r.json;
  check('admin settings shape', s0.password_login === 'on' && s0.discord === true && s0.chat === true && Number.isInteger(s0.linked) && Number.isInteger(s0.unlinked) && s0.linked >= 2 && s0.unlinked >= 3, JSON.stringify(s0));
  const inUser = (await get(W_in, '/api/me')).json.user;
  r = await post(ADM, '/api/admin/users/block', { username: inUser, on: true });
  check('block: ok, and the sessions end', r.status === 200 && (await get(W_in, '/api/me')).status === 401);
  check('admin users: blocked true', (await get(ADM, '/api/admin/users')).json.users.find(u => u.username === inUser).blocked === true);
  r = await webSignIn(new Jar(), 2);
  check('blocked sign-in (website): 403 "has been blocked" page', errPage(r, 403, 'has been blocked'));
  a = await appSignIn(2);
  check('blocked sign-in (app): error=blocked', a.cb.loc === 'propsboard://auth?error=blocked');
  check('block an unknown account: 404', (await post(ADM, '/api/admin/users/block', { username: 'nobody-at-all', on: true })).status === 404);
  await post(ADM, '/api/admin/users/block', { username: inUser, on: false });
  const W_in2 = new Jar(); await webSignIn(W_in2, 2);
  check('unblock: can sign in again', (await get(W_in2, '/api/me')).json.user === inUser);
  const BL = new Jar(); await post(BL, '/login', { username: accName, password: accPw });
  check('(a linked account can still use its old password while passwords are on)', (await get(BL, '/api/me')).json.pw === true);

  // password switch
  r = await post(ADM, '/api/admin/settings', { password_login: 'off' });
  check('password switch off', r.status === 200 && (await get(anon, '/auth/config')).json.password === false);
  check('passwords off: other accounts get 403 discord on /login', (await post(new Jar(), '/login', { username: accName, password: accPw })).json.error === 'discord');
  const ADM2 = new Jar();
  check('passwords off: the admin password still works', (await post(ADM2, '/login', { username: SEED.username, password: SEED.password })).status === 200);
  check('passwords off: add account is 403 discord', (await post(ADM, '/api/admin/users', { username: 'late.one', password: longPw() })).json.error === 'discord');
  check('passwords off: approve, deny and reset are 403 discord', (await post(ADM, '/api/admin/requests/approve', { username: 'riley' })).json.error === 'discord' && (await post(ADM, '/api/admin/requests/deny', { username: 'riley' })).json.error === 'discord' && (await post(ADM, '/api/admin/users/reset', { username: accName, password: longPw() })).json.error === 'discord');
  check('passwords off: removing an account still works', (await post(ADM, '/api/admin/users/delete', { username: 'taylor-9' })).status === 200);
  // link by password still works with passwords off: the admin claim
  const SG = SAGE;
  r = await post(SG, '/api/link/password', { username: SEED.username, password: SEED.password });
  check('passwords off: link/password still works; the admin password makes this Discord the admin', r.status === 200 && r.json.user === adminUser && r.json.admin === true && r.json.name === 'Sage Marlow');
  check('that session is the admin, via Discord (pw false)', (await get(SG, '/api/me')).json.admin === true && (await get(SG, '/api/me')).json.pw === false && (await get(SG, '/api/admin/users')).status === 200);
  r = await post(ADM, '/api/admin/settings', { password_login: 'on' });
  check('password switch back on', r.status === 200 && (await get(anon, '/auth/config')).json.password === true);
  check('bad password_login value: 400', (await post(ADM, '/api/admin/settings', { password_login: 'maybe' })).status === 400);

  // Discord sign-in off / on
  await get(anon, '/__discord?on=0');
  r = await get(anon, '/auth/config');
  check('Discord off: config says discord and chat false', r.json.discord === false && r.json.chat === false);
  check('Discord off: start is an error page', errPage(await get(anon, '/auth/discord/start'), 404));
  check('Discord off: signup works again (a request is added)', (await post(anon, '/signup', { username: 'newperson1', note: 'hi' })).status === 200);
  await get(anon, '/__discord?on=1');
  check('Discord back on', (await get(anon, '/auth/config')).json.discord === true);
  await get(anon, '/__discord?down=1');
  const dd = await appSignIn(0);
  check('Discord not answering (extra helper): error=discord', dd.cb.loc === 'propsboard://auth?error=discord');
  await get(anon, '/__discord?down=0');

  // ---------- chat ----------
  // fresh sessions for the four people (the admin claim changed Sage's account; chat still follows the Discord id)
  const C = [new Jar(), new Jar(), new Jar(), new Jar()];
  for (let i = 0; i < 4; i++) await webSignIn(C[i], i);
  const states = await Promise.all(C.map(j => get(j, '/api/chat/state')));
  const [s1, s2, s3, s4] = states.map(x => x.json);
  const keys = ['on', 'linked', 'member', 'muted', 'invite', 'server', 'me', 'channels'];
  check('chat state shape', states.every(x => x.status === 200 && keys.every(k => k in x.json)));
  check('state: Rowan is a normal member with 3 channels, all postable', s1.on && s1.linked && s1.member && !s1.muted && s1.server.name && s1.server.id && /__img/.test(s1.server.icon) && s1.me.name === 'Rowan Pike' && /^\d{18}$/.test(s1.me.id) && s1.channels.length === 3 && s1.channels.every(c => c.send && c.id && c.name && 'topic' in c));
  check('state: channel names in the server\'s order', s1.channels.map(c => c.name).join() === 'general,picks,staff');
  check('state: Sage is timed out (muted), reads all 3', s2.member && s2.muted && s2.channels.length === 3);
  check('state: Indigo cannot post in the second channel and cannot see the third', s3.member && !s3.muted && s3.channels.length === 2 && s3.channels[0].send === true && s3.channels[1].name === 'picks' && s3.channels[1].send === false);
  check('state: Wynn is not a member, gets the invite link and no channels', s4.linked && !s4.member && s4.channels.length === 0 && /^https:\/\/discord\.gg\//.test(s4.invite));
  const PWS = new Jar(); await post(PWS, '/login', { username: plainName, password: plainPw });
  const s5 = (await get(PWS, '/api/chat/state')).json;
  check('state: an account without Discord is not linked', s5.on === true && s5.linked === false && s5.member === false && s5.me === null && s5.channels.length === 0);
  check('chat needs a session', (await get(anon, '/api/chat/state')).status === 401);

  const gen = s1.channels[0].id, pic = s1.channels[1].id, sta = s1.channels[2].id;
  const first = await get(C[0], `/api/chat/messages?channel=${gen}`);
  const ms = first.json.messages, v = first.json.v;
  const asc = ms.every((m, i) => i === 0 || (BigInt(m.id) > BigInt(ms[i - 1].id) && m.ts >= ms[i - 1].ts));
  check('messages: latest 50, oldest first, with v', first.status === 200 && ms.length === 50 && first.json.more === true && first.json.oldest === ms[0].id && typeof v === 'string' && asc);
  const shape = m => ['id', 'ts', 'edited', 'author', 'text', 'reply', 'files', 'embeds', 'links', 'reacts'].every(k => k in m) && m.files.every(f => 'size' in f) && m.embeds.every(e => 'site' in e) && m.links.every(l => l.label && l.url) && ['id', 'name', 'avatar', 'bot', 'app'].every(k => k in m.author) && typeof m.edited === 'boolean';
  check('messages: MESSAGE shape', ms.every(shape));
  check('newest seeded message is a few minutes older than the server start', Date.parse(ms[ms.length - 1].ts) < spawnedAt - 2 * 60e3 && Date.parse(ms[ms.length - 1].ts) > spawnedAt - 15 * 60e3, ms[ms.length - 1].ts);
  r = await get(C[0], `/api/chat/messages?channel=${gen}&have=${v}`);
  check('messages: have=<v> answers { same: true }', r.status === 200 && r.json.same === true && Object.keys(r.json).length === 1);
  r = await get(C[0], `/api/chat/messages?channel=${gen}&have=stale`);
  check('messages: a stale have gets the full answer', r.json.messages && r.json.v === v);
  r = await get(C[0], `/api/chat/messages?channel=${gen}&before=${ms[0].id}`);
  const older = r.json.messages;
  check('messages: before= gives the 50 before that id, no v', older.length === 50 && r.json.more === true && r.json.oldest === older[0].id && !('v' in r.json) && BigInt(older[older.length - 1].id) < BigInt(ms[0].id) && older.every((m, i) => i === 0 || BigInt(m.id) > BigInt(older[i - 1].id)));
  // walk the whole history of every channel
  const all = {};
  for (const [name, id] of [['general', gen], ['picks', pic], ['staff', sta]]) {
    let cur = (await get(C[0], `/api/chat/messages?channel=${id}`)).json.messages, acc = [...cur];
    while (cur.length) { cur = (await get(C[0], `/api/chat/messages?channel=${id}&before=${acc[0].id}`)).json.messages; acc = [...cur, ...acc]; }
    all[name] = acc;
    if (name === 'picks') {                                                  // walk back using only more and oldest; pages are 30 long here
      let p = (await get(C[0], `/api/chat/messages?channel=${id}`)).json, got = [...p.messages], sizes = [p.messages.length], guard = 0;
      while (p.more && guard++ < 100) { p = (await get(C[0], `/api/chat/messages?channel=${id}&before=${p.oldest}`)).json; got = [...p.messages, ...got]; sizes.push(p.messages.length); }
      check('second channel: short pages (30), walked to the start by more/oldest, every message once and in order', sizes[0] === 30 && p.more === false && got.length === acc.length && got.every((m, i) => m.id === acc[i].id), `sizes=${sizes}`);
    }
  }
  const total = Object.values(all).flat();
  check('a few hundred messages in all, ids increasing and unique', total.length >= 300 && total.length <= 700 && new Set(total.map(m => m.id)).size === total.length && Object.values(all).every(a => a.every((m, i) => i === 0 || BigInt(m.id) > BigInt(a[i - 1].id))), `${total.length}`);
  check('times spread over the last three days', Date.parse(all.general[0].ts) < spawnedAt - 2.5 * 86400e3 && Date.parse(all.general[0].ts) > spawnedAt - 3.2 * 86400e3);
  const g = all.general;
  check('content: replies (name and text up to 120 characters)', g.some(m => m.reply && m.reply.name && m.reply.text && m.reply.text.length <= 120));
  check('content: an image attachment with size', g.some(m => m.files.some(f => f.kind === 'image' && f.w > 0 && f.h > 0 && /\/__img\//.test(f.url))));
  check('content: another file', g.some(m => m.files.some(f => f.kind === 'file' && f.name)));
  check('content: an embed from a bot', g.some(m => m.author.bot && m.embeds.length && m.embeds[0].title && m.embeds[0].url && m.embeds[0].image && ['title', 'text', 'url', 'image'].every(k => k in m.embeds[0])));
  check('content: a file with a size in bytes, and an image whose size is null', g.some(m => m.files.some(f => f.kind === 'file' && f.size === 1258291)) && g.some(m => m.files.some(f => f.kind === 'image' && f.size === null)));
  check('content: link buttons on a bot message', g.some(m => m.author.bot && m.links.length >= 2 && m.links.every(l => typeof l.label === 'string' && typeof l.url === 'string')));
  check('content: an embed with a site name and a titled url', g.some(m => m.embeds.some(e => e.site && e.title && e.url && e.text && e.image)));
  check('content: an embed with a url and text but no title', g.some(m => m.embeds.some(e => e.url && !e.title && e.text)));
  check('content: masked links, an angle-bracket address and a deceptive label', g.some(m => /\[[^\]]+\]\(https:\/\/[^)]+\)/.test(m.text) && /<https:\/\/[^>]+>/.test(m.text) && /\[https:\/\/safe\.example\.com\]\(https:\/\/other\.example\.net/.test(m.text)));
  check('content: the new messages are inside the newest 50 of general', ['links', 'size', 'site'].every(k => ms.some(m => k === 'links' ? m.links.length : k === 'size' ? m.files.some(f => f.size) : m.embeds.some(e => e.site))));
  // the picture helper: ?fail=2&k=<key> answers 500 twice per key, then loads; another key starts its own count
  const imgGet = async (p) => { const x = await fetch(BASE + p); return { status: x.status, type: x.headers.get('content-type') }; };
  const f1 = await imgGet('/__img/photo.png?fail=2&k=check-a'), f2 = await imgGet('/__img/photo.png?fail=2&k=check-a'), f3 = await imgGet('/__img/photo.png?fail=2&k=check-a'), f4 = await imgGet('/__img/photo.png?fail=2&k=check-b');
  check('image helper: fails the first two requests with 500, then loads; counted per key', f1.status === 500 && f2.status === 500 && f3.status === 200 && f3.type === 'image/png' && f4.status === 500);
  check('image helper: a plain picture is unaffected', (await imgGet('/__img/photo.png')).status === 200);
  // a quiet server: keep=N leaves a channel its newest N messages, and an empty channel answers with no messages, not an error
  {
    const staff = (await get(C[0], '/api/chat/state')).json.channels.find(c => c.name === 'staff');
    const before = (await get(C[0], '/api/chat/messages?channel=' + staff.id)).json;
    const k5 = await get(anon, '/__chat?keep=5&ch=staff'), five = (await get(C[0], '/api/chat/messages?channel=' + staff.id)).json;
    check('quiet channel: keep=5 leaves the newest five, oldest first, with nothing older', k5.status === 200 && five.messages.length === 5 && five.more === false && five.messages[4].id === before.messages[before.messages.length - 1].id, JSON.stringify([k5.status, five.messages && five.messages.length, five.more]));
    await get(anon, '/__chat?keep=0&ch=staff');
    const none = await get(C[0], '/api/chat/messages?channel=' + staff.id);
    check('empty channel: no messages, nothing older, and a version stamp', none.status === 200 && Array.isArray(none.json.messages) && none.json.messages.length === 0 && none.json.more === false && none.json.oldest === null && typeof none.json.v === 'string', JSON.stringify(none.json).slice(0, 160));
    check('empty channel: asking again with the stamp says nothing changed', (await get(C[0], '/api/chat/messages?channel=' + staff.id + '&have=' + encodeURIComponent(none.json.v))).json.same === true);
    await get(anon, '/__chat?gap=0');
    const sent = await post(C[0], '/api/chat/send', { channel: staff.id, text: 'First message here.' });
    await get(anon, '/__chat?gap=2000');
    await new Promise(r => setTimeout(r, 2100));   // so the next check's own message is not turned away as too soon after this one
    const one = (await get(C[0], '/api/chat/messages?channel=' + staff.id)).json;
    check('empty channel: the first message can be sent and then shows', sent.status === 200 && one.messages.length === 1 && one.messages[0].text === 'First message here.', JSON.stringify([sent.status, one.messages && one.messages.length]));
    check('quiet channel: an unknown channel name is refused', (await get(anon, '/__chat?keep=1&ch=nope')).status === 404);
  }
  // which pictures were asked for: counted per picture (and key), avatars left out; ?clear=1 empties the list
  await fetch(BASE + '/__img/avatar-1.png');
  const seen1 = await (await fetch(BASE + '/__seen')).json();
  check('picture log: each picture with how often it was asked for, failed tries included, avatars left out', seen1.pictures && seen1.pictures['photo:check-a'] === 3 && seen1.pictures['photo:check-b'] === 1 && seen1.pictures.photo === 1 && !Object.keys(seen1.pictures).some(k => k.startsWith('avatar')), JSON.stringify(seen1));
  const seen2 = await (await fetch(BASE + '/__seen?clear=1')).json();
  check('picture log: clear=1 empties it', seen2.pictures && Object.keys(seen2.pictures).length === 0);
  check('content: reactions', g.some(m => m.reacts.length && m.reacts[0].emoji && m.reacts[0].n > 0));
  check('content: an edited message', g.some(m => m.edited));
  check('content: one very long message (near 2,000 characters)', g.some(m => m.text.length >= 1900 && m.text.length <= 2000));
  check('content: links, **bold**, *italic*, `code`', g.some(m => /https:\/\/example\.com/.test(m.text)) && g.some(m => /\*\*[^*]+\*\*/.test(m.text)) && g.some(m => /[^*]\*[^*]+\*[^*]/.test(m.text)) && g.some(m => /`[^`]+`/.test(m.text)));
  check('content: mentions already turned into @Name and #name', g.some(m => /@Rowan Pike/.test(m.text) && /#picks/.test(m.text)));
  check('content: an earlier message sent through the app (author.app)', g.some(m => m.author.app && /^\d{18}$/.test(m.author.id)));
  check('content: several authors', new Set(total.map(m => m.author.id)).size >= 6);
  check('content: all three channels have messages', all.picks.length > 50 && all.staff.length > 20);

  // who can read what
  check('messages: a channel the member cannot see is 404', (await get(C[2], `/api/chat/messages?channel=${sta}`)).json.error === 'channel' && (await get(C[2], `/api/chat/messages?channel=${sta}`)).status === 404);
  check('messages: Indigo can read the second channel; Sage (muted) can read', (await get(C[2], `/api/chat/messages?channel=${pic}`)).status === 200 && (await get(C[1], `/api/chat/messages?channel=${gen}`)).status === 200);
  check('messages: a non-member gets 403 member, an account without Discord 403 link', (await get(C[3], `/api/chat/messages?channel=${gen}`)).json.error === 'member' && (await get(PWS, `/api/chat/messages?channel=${gen}`)).json.error === 'link');
  check('messages: an unknown channel is 404', (await get(C[0], '/api/chat/messages?channel=1')).status === 404);

  // admin's chosen channels
  r = await get(ADM, '/api/admin/chat/channels');
  check('admin channels: list with id, name, category, on, send in the server\'s order', r.status === 200 && r.json.channels.length === 3 && r.json.channels.map(c => c.name).join() === 'general,picks,staff' && r.json.channels.every(c => c.id && c.category && c.on === true && c.send === true) && r.json.channels[2].category !== r.json.channels[0].category && r.json.channels[0].category === r.json.channels[1].category);
  r = await post(ADM, '/api/admin/chat/channels', { ids: [gen, pic] });
  check('admin channels: save', r.status === 200 && (await get(C[0], '/api/chat/state')).json.channels.length === 2 && (await get(ADM, '/api/admin/chat/channels')).json.channels[2].on === false);
  await post(ADM, '/api/admin/chat/channels', { ids: [gen, pic, sta] });

  // Who Can View: roles, per-channel limits, and the member side
  const CH = '/api/admin/chat/channels', ALLIDS = [gen, pic, sta];
  const chOf = (j, id) => j.channels.find(c => c.id === id);
  const sendTo = (j, channel, text) => post(j, '/api/chat/send', { channel, text });
  const msgStatus = (jar, id) => get(jar, `/api/chat/messages?channel=${id}`);
  r = await get(ADM, CH);
  const roleId = n => (r.json.roles.find(x => x.name === n) || {}).id;
  const [premium, capper, staffRole] = ['Premium', 'Capper', 'Staff'].map(roleId);
  check('who can view: roles list highest first, without a bot role or @everyone', r.json.roles.map(x => x.name).join() === 'Premium,Capper,Staff' && r.json.roles.every(x => /^\d{18}$/.test(x.id) && Object.keys(x).length === 2), JSON.stringify(r.json.roles));
  check('who can view: every channel starts with view [] and lost false', r.json.channels.every(c => Array.isArray(c.view) && c.view.length === 0 && c.lost === false));
  r = await post(ADM, CH, { ids: ALLIDS, view: { [gen]: [capper] } });
  check('who can view: a save with view answers like the GET', r.status === 200 && chOf(r.json, gen).view.join() === capper && chOf(r.json, gen).lost === false && r.json.roles.length === 3 && r.json.channels.every(c => c.on) && JSON.stringify(r.json) === JSON.stringify((await get(ADM, CH)).json));
  check('who can view: a save without view keeps the roles', chOf((await post(ADM, CH, { ids: ALLIDS })).json, gen).view.join() === capper);
  r = await post(ADM, CH, { ids: ALLIDS, view: { [pic]: [premium, staffRole] } });
  check('who can view: a channel that is not named keeps its roles; roles keep their order', chOf(r.json, gen).view.join() === capper && chOf(r.json, pic).view.join() === [premium, staffRole].join());
  const st = async i => (await get(C[i], '/api/chat/state')).json.channels.map(c => c.name).join();
  check('who can view: Sage (Premium, Capper) sees the limited channels, Indigo (Staff) sees only picks', await st(1) === 'general,picks,staff' && await st(2) === 'picks', `${await st(1)} | ${await st(2)}`);
  check('who can view: the administrator (Rowan) always sees everything', await st(0) === 'general,picks,staff' && (await msgStatus(C[0], gen)).status === 200);
  check('who can view: a limited channel is absent for a member without a picked role, reading and sending are 404 channel', (await msgStatus(C[2], gen)).status === 404 && (await msgStatus(C[2], gen)).json.error === 'channel' && (await sendTo(C[2], gen, 'x')).status === 404 && (await sendTo(C[2], gen, 'x')).json.error === 'channel');
  check('who can view: a member with a picked role can read and send', (await msgStatus(C[1], gen)).status === 200 && (await sendTo(C[0], gen, 'role check')).status === 200);
  r = await post(ADM, CH, { ids: ALLIDS, view: { [sta]: [staffRole] } });
  check('who can view: Discord still decides first: Indigo holds Staff but cannot see the staff channel', (await msgStatus(C[2], sta)).status === 404 && chOf(r.json, sta).view.join() === staffRole);
  r = await post(ADM, CH, { ids: ALLIDS, view: { [gen]: [], [pic]: [], [sta]: [] } });
  check('who can view: an empty list clears the limit', r.json.channels.every(c => c.view.length === 0) && await st(2) === 'general,picks');
  r = await post(ADM, CH, { ids: ALLIDS, view: { [gen]: [capper, '999999999999999999', capper], '123456789012345678': [capper] } });
  check('who can view: unknown roles and unknown channels are dropped silently, repeats counted once', r.status === 200 && chOf(r.json, gen).view.join() === capper && r.json.channels.length === 3);
  r = await post(ADM, CH, { ids: ALLIDS, view: { [gen]: ['999999999999999999'] } });
  check('who can view: only unknown roles clears the limit', r.status === 200 && chOf(r.json, gen).view.length === 0);
  r = await post(ADM, CH, { ids: [gen, pic], view: { [gen]: [premium] } });
  check('who can view: a channel switched off keeps its roles but is absent from the app', chOf(r.json, gen).view.join() === premium && chOf(r.json, sta).on === false && await st(1) === 'general,picks');
  await post(ADM, CH, { ids: ALLIDS, view: { [gen]: [] } });
  const before = JSON.stringify((await get(ADM, CH)).json);
  const bad = async b => { const x = await post(ADM, CH, b); return x.status === 400 && x.json.error === 'bad view' && JSON.stringify((await get(ADM, CH)).json) === before; };
  check('who can view: bad shapes answer 400 bad view and save nothing (array, string, null, non-array list, non-id)', (await bad({ ids: ALLIDS, view: [] })) && (await bad({ ids: ALLIDS, view: 'x' })) && (await bad({ ids: ALLIDS, view: null })) && (await bad({ ids: ALLIDS, view: { [gen]: capper } })) && (await bad({ ids: ALLIDS, view: { [gen]: ['abc'] } })) && (await bad({ ids: ALLIDS, view: { nope: [capper] } })));
  check('who can view: a bad view saves nothing even when the ids were fine', (await bad({ ids: [gen], view: { [gen]: [{}] } })) && (await get(ADM, CH)).json.channels.every(c => c.on));
  const tooMany = Object.fromEntries(Array.from({ length: 51 }, (_, i) => [String(100000000000000000n + BigInt(i)), []]));
  check('who can view: more than 50 channels or 25 roles in one list is 400 bad view', (await bad({ ids: ALLIDS, view: tooMany })) && (await bad({ ids: ALLIDS, view: { [gen]: Array.from({ length: 26 }, (_, i) => String(100000000000000000n + BigInt(i))) } })));
  check('who can view: ids more than 25 or not ids is 400 bad list', (await post(ADM, CH, { ids: ['x'] })).json.error === 'bad list' && (await post(ADM, CH, { ids: Array.from({ length: 26 }, (_, i) => String(100000000000000000n + BigInt(i))) })).status === 400);
  check('who can view: a non-admin cannot read or save', (await get(C[2], CH)).status === 403 && (await post(C[2], CH, { ids: ALLIDS, view: { [gen]: [] } })).status === 403);
  // a role deleted in Discord
  await post(ADM, CH, { ids: ALLIDS, view: { [gen]: [capper], [pic]: [capper, staffRole] } });
  r = await get(anon, '/__roles?delete=Capper');
  check('roles helper: delete answers ok and unknown role is 404', r.status === 200 && r.json.ok === true && (await get(anon, '/__roles?delete=Nope')).status === 404);
  r = await get(ADM, CH);
  check('who can view: a deleted role leaves the list and lost turns true where it was picked', r.json.roles.map(x => x.name).join() === 'Premium,Staff' && chOf(r.json, gen).view.length === 0 && chOf(r.json, gen).lost === true && chOf(r.json, pic).view.join() === staffRole && chOf(r.json, pic).lost === true && chOf(r.json, sta).lost === false);
  check('who can view: lost with nothing left: members are shut out, the administrator still sees it', (await msgStatus(C[1], gen)).status === 404 && (await msgStatus(C[2], gen)).status === 404 && (await msgStatus(C[0], gen)).status === 200);
  check('who can view: lost with another role left: holders of it still see the channel', (await msgStatus(C[2], pic)).status === 200 && (await msgStatus(C[1], pic)).status === 404);
  r = await post(ADM, CH, { ids: ALLIDS, view: { [gen]: [] } });
  check('who can view: saving a new choice clears lost', chOf(r.json, gen).lost === false && (await msgStatus(C[1], gen)).status === 200);
  r = await post(ADM, CH, { ids: ALLIDS, view: { [gen]: [capper] } });
  check('who can view: the deleted role cannot be picked again', chOf(r.json, gen).view.length === 0 && chOf(r.json, gen).lost === false);
  await get(anon, '/__roles?restore=1');
  r = await get(ADM, CH);
  check('roles helper: restore brings every role back and clears lost', r.json.roles.map(x => x.name).join() === 'Premium,Capper,Staff' && chOf(r.json, pic).view.join() === [capper, staffRole].join() && r.json.channels.every(c => c.lost === false), JSON.stringify(r.json.channels.map(c => c.lost)));
  await post(ADM, CH, { ids: ALLIDS, view: { [gen]: [], [pic]: [], [sta]: [] } });

  // Discord Setup check
  const keysOf = j => j.checks.map(c => c.key).join();
  r = await get(anon, '/api/admin/discord/check');
  check('setup check: signed out is 401', r.status === 401);
  check('setup check: non-admin is 403', (await get(C[0], '/api/admin/discord/check')).status === 403);
  r = await get(ADM, '/api/admin/discord/check');
  const nCh = (await get(ADM, '/api/admin/chat/channels')).json.channels.length;
  check('setup check: all good, four lines in order, ok true', r.status === 200 && r.json.ok === true && keysOf(r.json) === 'secret,token,server,channels' && r.json.checks.every(c => c.ok === true && !('why' in c)), JSON.stringify(r.json));
  check('setup check: server name and channel count match the mock', r.json.checks[2].name === 'Mock Props Club' && r.json.checks[3].n === nCh && nCh === 3, JSON.stringify(r.json.checks));
  await get(anon, '/__discord?setup=refused');
  r = await get(ADM, '/api/admin/discord/check');
  check('setup check refused: secret ok, token refused, server and channels null', r.status === 200 && r.json.ok === false && r.json.checks[0].ok === true && r.json.checks[1].ok === false && r.json.checks[1].why === 'refused' && r.json.checks[2].ok === null && r.json.checks[3].ok === null && keysOf(r.json) === 'secret,token,server,channels', JSON.stringify(r.json));
  r = await get(ADM, '/api/admin/chat/channels');
  check('setup check refused: the channel list is 502 discord', r.status === 502 && r.json.error === 'discord');
  await get(anon, '/__discord?setup=swapped');
  r = await get(ADM, '/api/admin/discord/check');
  check('setup check swapped: both lines swapped, others null', r.json.ok === false && r.json.checks[0].why === 'swapped' && r.json.checks[1].why === 'swapped' && r.json.checks[2].ok === null && r.json.checks[3].ok === null, JSON.stringify(r.json));
  await get(anon, '/__discord?setup=reach');
  r = await get(ADM, '/api/admin/discord/check');
  check('setup check reach: both lines reach, others null', r.json.ok === false && r.json.checks[0].why === 'reach' && r.json.checks[1].why === 'reach' && r.json.checks[2].ok === null && r.json.checks[3].ok === null, JSON.stringify(r.json));
  await get(anon, '/__discord?setup=notin');
  r = await get(ADM, '/api/admin/discord/check');
  check('setup check notin: server line fails with notin, channels null', r.json.checks[2].ok === false && r.json.checks[2].why === 'notin' && r.json.checks[3].ok === null, JSON.stringify(r.json));
  check('setup check: an unknown state name is 400 and changes nothing', (await get(anon, '/__discord?setup=nonsense')).status === 400 && (await get(ADM, '/api/admin/discord/check')).json.checks[2].why === 'notin');
  await get(anon, '/__discord?setup=secretrefused');
  r = await get(ADM, '/api/admin/discord/check');
  check('setup check, client secret refused alone: the bot lines still pass and the channel list still answers', r.json.ok === false && r.json.checks[0].why === 'refused' && r.json.checks.slice(1).every(c => c.ok === true) && r.json.checks[3].n === nCh && (await get(ADM, '/api/admin/chat/channels')).status === 200, JSON.stringify(r.json));
  await get(anon, '/__discord?setup=bothwrong');
  r = await get(ADM, '/api/admin/discord/check');
  check('setup check, both values wrong: secret refused, token holds a secret, the rest not checked', r.json.checks[0].why === 'refused' && r.json.checks[1].why === 'secret' && r.json.checks[2].ok === null && r.json.checks[3].ok === null && (await get(ADM, '/api/admin/chat/channels')).status === 502, JSON.stringify(r.json));
  await get(anon, '/__discord?setup=ok');
  check('setup check back to ok: all good and the channel list answers again', (await get(ADM, '/api/admin/discord/check')).json.ok === true && (await get(ADM, '/api/admin/chat/channels')).status === 200);
  // a momentary failure of the channel list (the Dashboard asks again when the setup check finds nothing wrong)
  await get(anon, '/__discord?blip=2');
  r = await get(ADM, '/api/admin/chat/channels');
  check('blip: the channel list answers 502 discord', r.status === 502 && r.json.error === 'discord');
  check('blip: the setup check still passes meanwhile', (await get(ADM, '/api/admin/discord/check')).json.ok === true);
  check('blip: the second read fails too, the third works', (await get(ADM, '/api/admin/chat/channels')).status === 502 && (await get(ADM, '/api/admin/chat/channels')).status === 200);
  check('blip: saving is not affected', (await post(ADM, '/api/admin/chat/channels', { ids: (await get(ADM, '/api/admin/chat/channels')).json.channels.filter(c => c.on).map(c => c.id) })).status === 200);
  await get(anon, '/__discord?on=0');
  r = await get(ADM, '/api/admin/discord/check');
  check('setup check: Discord off is 503 off', r.status === 503 && r.json.error === 'off');
  await get(anon, '/__discord?on=1');

  // ---------- sending ----------
  const send = (j, channel, text) => post(j, '/api/chat/send', { channel, text });
  r = await send(C[0], gen, '  Hello from the check  ');
  const sent = r.json && r.json.message;
  check('send: ok, trimmed, author.app true with the sender\'s id, name and picture', r.status === 200 && sent && sent.text === 'Hello from the check' && sent.author.app === true && sent.author.id === s1.me.id && sent.author.name === 'Rowan Pike' && /avatar-0/.test(sent.author.avatar) && shape(sent));
  r = await get(C[1], `/api/chat/messages?channel=${gen}&have=${v}`);
  check('send: the message shows up for everyone, v changes', r.json.v && r.json.v !== v && r.json.messages[r.json.messages.length - 1].id === sent.id);
  r = await send(C[0], gen, 'too fast');
  check('send: a second message within 2 seconds: 429 slow with wait', r.status === 429 && r.json.error === 'slow' && r.json.wait >= 1 && r.json.wait <= 2, JSON.stringify(r.json));
  check('send: muted is 403 muted', (await send(C[1], gen, 'hi')).json.error === 'muted' && (await send(C[1], gen, 'hi')).status === 403);
  check('send: no post permission in that channel is 403 readonly', (await send(C[2], pic, 'hi')).json.error === 'readonly');
  check('send: a channel the member cannot see is 404 channel', (await send(C[2], sta, 'hi')).status === 404 && (await send(C[0], '1', 'hi')).json.error === 'channel');
  check('send: not a member is 403 member; no Discord on the account is 403 link', (await send(C[3], gen, 'hi')).json.error === 'member' && (await send(PWS, gen, 'hi')).json.error === 'link');
  await get(anon, '/__chat?gap=0');
  check('send: empty text and text over 2,000 characters are 400', (await send(C[2], gen, '   ')).status === 400 && (await send(C[2], gen, 'x'.repeat(2001))).status === 400);
  r = await send(C[2], gen, 'y'.repeat(2000));
  check('send: exactly 2,000 characters is fine', r.status === 200 && r.json.message.text.length === 2000);
  let okCount = 1, firstSlow = null;                                           // Indigo has sent 1 so far
  for (let i = 0; i < 40 && !firstSlow; i++) { const x = await send(C[2], gen, `burst ${i}`); if (x.status === 200) okCount++; else firstSlow = x; }
  check('send: 30 messages in 5 minutes per person, then 429 slow', okCount === 30 && firstSlow && firstSlow.status === 429 && firstSlow.json.error === 'slow' && firstSlow.json.wait > 60, `ok=${okCount} ${firstSlow && JSON.stringify(firstSlow.json)}`);
  await get(anon, '/__chat?gap=2000');

  // ---------- chat off and down ----------
  await get(anon, '/__chat?on=0');
  r = await get(C[0], '/api/chat/state');
  check('chat off: config chat false, state on false', (await get(anon, '/auth/config')).json.chat === false && r.json.on === false);
  check('chat off: messages and send are 503 off', (await get(C[0], `/api/chat/messages?channel=${gen}`)).status === 503 && (await send(C[0], gen, 'x')).json.error === 'off');
  await get(anon, '/__chat?on=1&down=1');
  check('chat down: every chat route is 502 discord', (await get(C[0], '/api/chat/state')).status === 502 && (await get(C[0], `/api/chat/messages?channel=${gen}`)).json.error === 'discord' && (await send(C[0], gen, 'x')).status === 502);
  await get(anon, '/__chat?down=0');
  check('chat back: state answers again', (await get(C[0], '/api/chat/state')).json.on === true);

  // ---------- other routes ----------
  r = await get(ADM, '/api/grouppicks');
  const who = Object.values(r.json.picks).flatMap(p => p.who);
  check('grouppicks: display names in who', who.includes('Alex Rivera') && who.includes('sam'), who.join());
  check('existing routes still answer (board, presets, watchlist)', (await get(ADM, '/api/props?limit=3')).json.rows.length === 3 && (await get(ADM, '/api/watchlist')).status === 200 && (await get(ADM, '/api/presets')).status === 200);
  r = await post(ADM, '/api/watchlist', { game: 'G', player: 'P', stat: 'points', line: 1.5, game_time: 'T', on: true });
  check('seed account can star a pick, it shows in its list only', r.status === 200 && (await get(ADM, '/api/watchlist')).json.items.length === 1 && (await get(OT2, '/api/watchlist')).json.items.length === otherPicks);

  // ---------- the poster, then /__expire ----------
  const wait = spawnedAt + 24e3 - Date.now();
  if (wait > 0) await new Promise(res => setTimeout(res, wait));
  const now1 = (await get(C[0], `/api/chat/messages?channel=${gen}`)).json.messages;
  const posted = now1.filter(m => m.author.name === 'Cass Whitfield' && !m.author.app && Date.parse(m.ts) > spawnedAt);
  check('a made-up member posts in the first channel every 20 seconds', posted.length >= 1 && posted.every(m => m.text.length < 100), `${posted.length}`);
  await get(anon, '/__expire');
  check('/__expire ends every session of every kind', (await Promise.all([ADM, C[0], C[1], C[2], T, L, SG].map(j => get(j, '/api/me')))).every(x => x.status === 401));
  check('/__login still signs the browser in as the seed account', (await get(anon, '/__login')).status === 302 && (await get(anon, '/api/me')).json.user === adminUser);
} catch (e) {
  fail++; console.log('FAIL  the check itself stopped: ' + (e && e.stack ? e.stack.split('\n').slice(0, 3).join(' | ') : e));
} finally {
  stop();
}
console.log(`\n${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
