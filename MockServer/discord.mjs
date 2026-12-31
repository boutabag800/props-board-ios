// A made-up Discord for the mock server: four people to sign in as, one server with three text channels
// and a few hundred messages, and every route of the sign-in, account, admin and chat contract
// (props-board-site/tests/discord_contract.md, sections 3 to 5). Nothing here reaches the real Discord or
// the internet. Every name and id is made up. Accounts, sessions, picks and saved filters live here too,
// because signing in with Discord, linking an older account and blocking all touch them together.

import crypto from 'node:crypto';
import zlib from 'node:zlib';

export function makeDiscord({ SEED, IS_ADMIN, PORT, send, readBody, ROWS, wkey }) {
  const b64u = x => Buffer.from(x).toString('base64url');
  const sha = s => crypto.createHash('sha256').update(s).digest('base64url');
  const rid = n => crypto.randomBytes(n).toString('hex');
  const SECRET = crypto.randomBytes(32);
  const sign = s => crypto.createHmac('sha256', SECRET).update(s).digest('base64url');
  const originOf = req => `http://${req.headers.host || 'localhost:' + PORT}`;
  const abs = (o, p) => (p && p.startsWith('/') ? o + p : p ?? null);
  const cookieVal = (req, name) => (new RegExp(`(?:^|;\\s*)${name}=([^;]+)`).exec(req.headers.cookie || '') || [])[1];
  const daysAgo = n => new Date(Date.now() - n * 86400e3).toISOString();
  const INVITE = 'https://discord.gg/example';
  const APP_URL = 'propsboard://auth';

  // ---------- switches (test helpers) ----------
  const S = { discord: true, chat: true, down: false, discordDown: false, passwords: true, gapMs: 2000, chosen: null, view: {}, setup: 'ok', blip: 0 };

  // ---------- small local pictures ----------
  const COLORS = [[88, 101, 242], [237, 66, 69], [60, 190, 110], [230, 190, 40], [235, 69, 158], [26, 160, 190], [243, 140, 20], [155, 89, 182], [52, 120, 219], [110, 120, 125], [200, 90, 60], [90, 160, 60]];
  function png(w, h, px) {
    const raw = Buffer.alloc((w * 3 + 1) * h);
    for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) { const c = px(x, y), i = y * (w * 3 + 1) + 1 + x * 3; raw[i] = c[0]; raw[i + 1] = c[1]; raw[i + 2] = c[2]; }
    const chunk = (type, data) => { const t = Buffer.from(type), len = Buffer.alloc(4), crc = Buffer.alloc(4); len.writeUInt32BE(data.length); crc.writeUInt32BE(zlib.crc32(Buffer.concat([t, data])) >>> 0); return Buffer.concat([len, t, data, crc]); };
    const head = Buffer.alloc(13); head.writeUInt32BE(w, 0); head.writeUInt32BE(h, 4); head[8] = 8; head[9] = 2;
    return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', head), chunk('IDAT', zlib.deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]);
  }
  const IMAGES = {};
  const failCount = new Map();
  COLORS.forEach((c, k) => { IMAGES[`avatar-${k}`] = () => png(64, 64, (x, y) => (Math.hypot(x - 31.5, y - 31.5) < 16 ? [255, 255, 255] : c)); });
  IMAGES.server = () => png(64, 64, (x, y) => ((x >> 3) + (y >> 3)) % 2 ? [30, 60, 120] : [60, 110, 190]);
  IMAGES.photo = () => png(320, 200, (x, y) => [40 + (x * 180 / 320) | 0, 90 + (y * 120 / 200) | 0, 200 - (x * 90 / 320) | 0]);
  IMAGES.embed = () => png(200, 100, (x, y) => [230 - (x >> 1), 140 + (y >> 1), 60 + (x >> 2)]);
  // pictures the size bots really post: a table as a wide strip, as a tall sheet and as a full page, and a square logo
  const sheet = (w, h, row, col) => () => png(w, h, (x, y) => (y < row ? [34, 40, 49] : x % col === 0 || y % row === 0 ? [150, 156, 164]
    : x > w * 0.62 && ((x / col | 0) * 7 + (y / row | 0) * 13) % 5 === 0 ? [232, 150, 150] : x > w * 0.62 && ((x / col | 0) * 3 + (y / row | 0) * 11) % 4 === 0 ? [160, 220, 170] : [236, 238, 241]));
  IMAGES.wide = sheet(661, 298, 21, 47);
  IMAGES.tall = sheet(661, 1387, 21, 47);
  IMAGES.sheet = sheet(1325, 1906, 24, 66);
  IMAGES.logo = () => png(512, 512, (x, y) => (Math.hypot(x - 256, y - 256) > 250 ? [255, 255, 255] : x > 170 && x < 240 ? [250, 210, 30] : Math.hypot(x - 250, y - 220) < 110 && x >= 240 ? [250, 210, 30] : [12, 12, 14]));
  const imageCache = new Map(), seen = new Map();
  const CSV = 'player,stat,line,side\nDane Sterling,points,24.5,over\nAvery Northcott,rebounds,8.5,over\nCal Radcliff,assists,6.5,under\n';

  // ---------- the four people, and a few more members who only chat ----------
  // view/send per channel, in the order of CHANNELS below
  const PEOPLE = [
    { id: '482910374655120938', name: 'Rowan Pike', handle: 'rowanpike', avatar: '/__img/avatar-0.png', member: true, muted: false, admin: true, roles: ['482910374655130002'], view: [1, 1, 1], send: [1, 1, 1], about: 'Member and the server\'s administrator: reads and posts everywhere' },
    { id: '482910374655120941', name: 'Sage Marlow', handle: 'sagemarlow', avatar: '/__img/avatar-1.png', member: true, muted: true, roles: ['482910374655130002', '482910374655130003'], view: [1, 1, 1], send: [1, 1, 1], about: 'Timed out: can read, cannot post' },
    { id: '482910374655120957', name: 'Indigo Thorne', handle: 'indigothorne', avatar: '/__img/avatar-2.png', member: true, muted: false, roles: ['482910374655130004'], view: [1, 1, 0], send: [1, 0, 0], about: 'Cannot post in the second channel, cannot see the third' },
    { id: '482910374655120962', name: 'Wynn Castell', handle: 'wynncastell', avatar: '/__img/avatar-3.png', member: false, muted: false, roles: [], view: [0, 0, 0], send: [0, 0, 0], about: 'Not in the server' },
  ];
  const OTHERS = [
    { id: '482910374655120975', name: 'Cass Whitfield', avatar: '/__img/avatar-4.png' },
    { id: '482910374655120976', name: 'Dax Ferrow', avatar: '/__img/avatar-5.png' },
    { id: '482910374655120977', name: 'Lio Brandt', avatar: '/__img/avatar-6.png' },
    { id: '482910374655120978', name: 'Ember Quill', avatar: '/__img/avatar-7.png' },
    { id: '482910374655120979', name: 'Nova Kessler', avatar: '/__img/avatar-8.png' },
  ];
  const BOT = { id: '482910374655120999', name: 'Line Bot', avatar: '/__img/avatar-9.png', bot: true };
  const CASS = OTHERS[0];

  // ---------- the server, its channels and messages ----------
  const GUILD = { id: '482910374655100001', name: 'Mock Props Club', icon: '/__img/server.png' };
  const CHANNELS = [
    { id: '482910374655110001', name: 'general', category: 'Community', topic: 'Talk about tonight\'s games and anything else.' },
    { id: '482910374655110002', name: 'picks', category: 'Community', topic: 'Share your picks and the reasons behind them.' },
    { id: '482910374655110003', name: 'staff', category: 'Staff', topic: 'Moderators only.' },
  ].map(c => ({ ...c, msgs: [], rev: 0 }));
  S.chosen = new Set(CHANNELS.map(c => c.id));
  // The server's roles, highest first. The bot's own role is never pickable (nor is @everyone, which is not listed here).
  const ROLES = [
    { id: '482910374655130001', name: 'Line Bot', pos: 4, bot: true },
    { id: '482910374655130002', name: 'Premium', pos: 3 },
    { id: '482910374655130003', name: 'Capper', pos: 2 },
    { id: '482910374655130004', name: 'Staff', pos: 1 },
  ];
  const ALL_ROLES = ROLES.map(r => ({ ...r }));
  const SNOW = /^\d{15,22}$/;
  const pickRoles = () => ROLES.filter(r => !r.bot).sort((a, b) => b.pos - a.pos).map(r => ({ id: r.id, name: r.name }));
  const viewOf = id => (Array.isArray(S.view[id]) ? S.view[id] : []);
  // Discord shows the channel to this person (p.view) AND, when roles are picked, they hold one of them; the administrator always may.
  const mayView = (p, c) => { const r = viewOf(c.id); return !r.length || !!p.admin || r.some(x => ROLES.some(y => y.id === x) && p.roles.includes(x)); };
  const adminChannels = () => {
    const roles = pickRoles(), real = new Set(roles.map(r => r.id));
    return { channels: CHANNELS.map(c => { const saved = viewOf(c.id), view = saved.filter(x => real.has(x)); return { id: c.id, name: c.name, category: c.category, on: S.chosen.has(c.id), send: true, view, lost: saved.length > view.length }; }), roles };
  };

  let seed = 20261230;
  const r = () => { seed = (seed + 0x6D2B79F5) | 0; let t = Math.imul(seed ^ seed >>> 15, 1 | seed); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; };
  const pick = a => a[Math.floor(r() * a.length)];
  const PL = ['Dane Sterling', 'Avery Northcott', 'Cal Radcliff', 'Hale Brannock', 'Milo Vasquez', 'Seth Garrick', 'Jude Marlow', 'Kai Whitlock', 'Finn Ashby', 'Reid Kessler'];
  const ST = ['points', 'rebounds', 'assists', 'threes', 'shots on goal', 'saves'];
  const TEAMS = ['the Hawks', 'the Wolves', 'the Comets', 'the Foxes', 'the Pilots'];
  const line = () => String(Math.floor(r() * 25) + 0.5);
  const T_GENERAL = [
    () => `Anyone on ${pick(PL)} over ${line()} ${pick(ST)} tonight?`,
    () => `${pick(TEAMS)} look tired on the second night of a back to back.`,
    () => `The line on ${pick(PL)} moved a full point since this morning.`,
    () => `Good luck today, everyone.`,
    () => `I like the under on ${pick(PL)}. He has gone under ${line()} in four of his last five.`,
    () => `Did anyone see that game last night? ${pick(TEAMS)} were all over them.`,
    () => `lol that was close`,
    () => `Taking a break from the board for a bit.`,
    () => `Is anyone tracking ${pick(ST)} for ${pick(PL)}?`,
    () => `Same here, I got burned on that one.`,
    () => `Starting lineups should be out in about an hour.`,
    () => `Hit rate looks strong on this one, but the sample is small.`,
    () => `Another day, another board.`,
    () => `Nice hit on ${pick(PL)}!`,
  ];
  const T_PICKS = [
    () => `${pick(PL)} over ${line()} ${pick(ST)}`,
    () => `${pick(PL)} under ${line()} ${pick(ST)}, last ten games say it is a coin flip.`,
    () => `Slip is up: ${pick(PL)} and ${pick(PL)}, both overs.`,
    () => `Adding ${pick(PL)} ${line()} ${pick(ST)} to my picks.`,
    () => `That pick cashed. ${pick(PL)} went well past ${line()}.`,
    () => `Fading ${pick(TEAMS)} tonight, their defense is allowing a lot of ${pick(ST)}.`,
    () => `Two legs only today. Keep it simple.`,
  ];
  const T_STAFF = [
    () => `Reminder: keep the picks in the picks channel.`,
    () => `Who is watching the new members tonight?`,
    () => `I cleaned up a few old messages.`,
    () => `Weekly check-in at the usual time.`,
    () => `Can someone look at the bot's settings?`,
  ];
  const longText = (() => {
    const s = 'Here is my full breakdown for tonight. I looked at the last ten games, the minutes, the opponent and the pace, and I keep landing in the same place. ';
    let t = ''; while (t.length < 1960) t += s;
    return t.slice(0, 1990).replace(/\s+\S*$/, '') + '.';
  })();

  const START_T = Date.now() - 4 * 60e3;                 // the newest made-up message is a few minutes older than the server
  const bare = (a, extra = {}) => ({ author: a, app: false, edited: false, text: '', reply: null, files: [], embeds: [], links: [], reacts: [], ...extra });
  function build(ch, n, templates, authors, specials) {
    const span = 3 * 86400e3, times = Array.from({ length: n }, () => r()).sort((a, b) => a - b).map(u => START_T - span + u * span);
    times[n - 1] = START_T - 20e3 * (ch.id.slice(-1) === '1' ? 1 : 7);
    const ms = times.map(ts => bare(pick(authors), { ts, text: pick(templates)() }));
    for (let i = 0; i < n; i++) {
      if (r() < 0.18) ms[i].reacts = [{ emoji: pick(['🔥', '👍', '😂', '💯', '👀']), n: 1 + Math.floor(r() * 6) }, ...(r() < 0.3 ? [{ emoji: '🎯', n: 1 + Math.floor(r() * 3) }] : [])];
      if (i > 3 && r() < 0.1) { const t = ms[i - 1 - Math.floor(r() * 3)]; ms[i].reply = { name: t.author.name, text: t.text.slice(0, 120) }; }
    }
    for (const [i, f] of Object.entries(specials)) { const m = ms[Number(i)]; if (m) Object.assign(m, typeof f === 'function' ? f(m, ms) : f); }
    ch.msgs.push(...ms.map(m => ({ ...m, chid: ch.id })));
  }
  const [GEN, PIC, STA] = CHANNELS;
  const ROW = PEOPLE[0], DAX = OTHERS[1], EMB = OTHERS[3], NOVA = OTHERS[4];
  build(GEN, 190, T_GENERAL, [...OTHERS, ...PEOPLE.slice(0, 3)], {
    12: { text: '**Heads up:** the board refreshes at noon, so wait for the new lines.' },
    18: { text: 'I think this one is *much* closer than the line says.' },
    24: { text: 'My rule is simple: `over` when the last five beat the line, `under` when they do not.' },
    30: { text: 'Good read on the matchup: https://example.com/matchups and the odds page https://example.com/odds?game=1&sort=best.' },
    31: { text: 'Big night for the board.', reacts: [{ emoji: '🔥', n: 5 }, { emoji: '👍', n: 3 }, { emoji: '💯', n: 2 }] },
    40: { author: { ...ROW }, app: true, text: 'Posting this one from my phone through the app.' },
    55: { author: CASS, text: longText },
    60: { author: DAX, text: 'Here is my slip for tonight.', files: [{ url: '/__img/photo.png', name: 'slip.png', kind: 'image', w: 320, h: 200 }] },
    70: { author: EMB, text: 'The numbers for the week are in this sheet.', files: [{ url: '/__file/picks.csv', name: 'picks.csv', kind: 'file', w: null, h: null }] },
    75: { author: BOT, text: '', embeds: [{ title: 'Line Move: Dane Sterling Over 24.5 Points', text: 'Opened at 23.5 and has moved up a point at three books.', url: 'https://example.com/line-move', image: '/__img/embed.png' }] },
    85: { author: NOVA, text: `@${ROW.name} did you see the move in #picks? @${CASS.name} said the same, and @everyone should check #general.` },
    95: { text: 'Corrected: that was the second night of a back to back, not the third.', edited: true },
    100: { author: BOT, text: '', embeds: [{ title: 'Injury Update', text: null, url: null, image: null }] },
    110: { text: 'Quick poll: do you like the new layout? Reply with a number from 1 to 5.', reacts: [{ emoji: '1️⃣', n: 2 }, { emoji: '4️⃣', n: 6 }, { emoji: '5️⃣', n: 4 }] },
    120: (m, ms) => ({ reply: { name: ms[117].author.name, text: ms[117].text.slice(0, 120) }, text: 'Agreed, that is where I landed too.' }),
    // the newest page ends on the kinds of message a real server's bots post: two pictures on one message, a card
    // whose text holds a web address above a picture, and a full-page picture; the pictures arrive slowly
    183: { author: BOT, text: 'Tonight in two charts.\n\n🔥 Consistent last 10 form\n\nThis is not a normal slate.\n\n💧 @TheBoard\n@everyone',
      files: [{ url: '/__img/wide.png?ms=900', name: 'slate-top.png', kind: 'image', w: 661, h: 298 }, { url: '/__img/tall.png?ms=1500', name: 'slate-full.png', kind: 'image', w: 661, h: 1387 }] },
    185: { author: BOT, text: '💎 Unlock more with Premium', embeds: [{ title: '🔥 Unlock Your Edge', url: null, image: '/__img/logo.png?ms=700',
      text: 'Get the whole board and unlock:\n🧠 All models\n📊 Advanced stats and hit-rate charts\n💬 Every premium chat\n\n✨ Go to the subscription page: https://example.com/m/100368054922903968' }] },
    // links and attachments as the contract describes them: masked links, an angle-bracket address, a masked link
    // that lies about where it leads, link buttons, a card with a site name, a card with only an address, a file
    // with a size, and a picture that fails twice before it loads
    150: { author: DAX, text: 'Read [the odds page](https://example.com/odds) first, the rules are at <https://example.com/rules>, and **[bold link](https://example.com/bold)** works too. This one is not what it says: [https://safe.example.com](https://other.example.net/login). Plain `code`, *italic* and https://example.com/bare stay as they were.' },
    155: { author: BOT, text: 'The lines are live for tonight.', links: [{ label: 'Open Board', url: 'https://example.com/board' }, { label: 'Join Premium', url: 'https://example.com/premium' }, { label: 'Read The Rules', url: 'https://example.com/rules' }, { label: 'Broken Button', url: 'ftp://example.com/no' }] },
    160: { author: BOT, text: '', embeds: [{ site: 'Example News', title: 'Dane Sterling Is Questionable Tonight', url: 'https://example.com/news/sterling', text: 'Read the full report on [the team site](https://example.com/team) before the lines move.', image: '/__img/embed.png?ms=600' }] },
    165: { author: EMB, text: 'https://example.com/preview', embeds: [{ title: null, text: 'A preview that only has a short description and an address.', url: 'https://example.com/preview', image: null, site: null }] },
    170: { author: EMB, text: 'Two files for the week.', files: [{ url: '/__file/picks.csv', name: 'picks.csv', kind: 'file', w: null, h: null, size: 1258291 }, { url: '/__file/picks.csv', name: 'notes.txt', kind: 'file', w: null, h: null, size: 812 }] },
    175: { author: DAX, text: 'This picture fails twice first.', files: [{ url: '/__img/photo.png?fail=2&k=retry-photo', name: 'late-slip.png', kind: 'image', w: 320, h: 200 }] },
    187: { author: BOT, text: 'The full sheet for today.', files: [{ url: '/__img/sheet.png?ms=1800', name: 'sheet.png', kind: 'image', w: 1325, h: 1906 }], reacts: [{ emoji: '❤️', n: 1 }] },
  });
  build(PIC, 110, T_PICKS, [...OTHERS, ...PEOPLE.slice(0, 3)], {
    20: { author: BOT, text: '', embeds: [{ title: 'Daily Picks', text: 'Three overs and one under are on the board today.', url: 'https://example.com/picks', image: null }] },
    45: { text: 'Check the new matchup page: https://example.com/matchups' },
    80: { author: DAX, text: 'Hit **3 of 4** yesterday, the miss was *close*.', edited: true },
  });
  build(STA, 40, T_STAFF, [...OTHERS.slice(0, 3), PEOPLE[0]], {
    10: { text: 'The rules page is at https://example.com/rules if anyone needs it.' },
    25: { edited: true, text: 'Edited: the check-in is moved to `Friday`.' },
  });
  // ids rise with time across the whole server, like Discord's
  const EPOCH = 1420070400000n;
  let lastId = 0n;
  const nextId = ms => { let id = (BigInt(Math.floor(ms)) - EPOCH) << 22n; if (id <= lastId) id = lastId + 1n; lastId = id; return String(id); };
  CHANNELS.flatMap(c => c.msgs).sort((a, b) => a.ts - b.ts).forEach(m => { m.id = nextId(m.ts); });
  CHANNELS.forEach(c => { c.msgs.sort((a, b) => (BigInt(a.id) < BigInt(b.id) ? -1 : 1)); c.rev = 1; });

  const outMsg = (m, o) => ({
    id: m.id, ts: new Date(m.ts).toISOString(), edited: !!m.edited,
    author: { id: m.author.id, name: m.author.name, avatar: abs(o, m.author.avatar), bot: !!m.author.bot, app: !!m.app },
    text: m.text, reply: m.reply || null,
    files: m.files.map(f => ({ url: abs(o, f.url), name: f.name, kind: f.kind, w: f.w, h: f.h, size: f.size ?? null })),
    embeds: m.embeds.map(e => ({ title: e.title ?? null, text: e.text ?? null, url: e.url ?? null, image: abs(o, e.image), site: e.site ?? null })),
    links: (m.links || []).map(l => ({ label: l.label, url: l.url })),
    reacts: m.reacts,
  });
  // a made-up member posts in the first channel every 20 seconds, so new messages arrive while a client watches
  const HELLOS = ['Anyone watching the early game?', 'Checking the board again.', 'That last line moved fast.', 'Who has a pick for the late game?', 'Quiet night so far.', 'Still waiting on the lineups.', 'Good luck everyone.', 'Is the odds page loading for you?'];
  let hello = 0;
  setInterval(() => { GEN.msgs.push({ ...bare(CASS), id: nextId(Date.now()), ts: Date.now(), text: `${HELLOS[hello++ % HELLOS.length]} (${hello})`, chid: GEN.id }); GEN.rev++; }, Number(process.env.MOCK_POST_MS) || 20e3).unref();

  // ---------- accounts, sessions, picks ----------
  const users = new Map(), states = new Map(), sessions = new Map();
  const mk = o => ({ created_at: daysAgo(30), last_login: null, name: null, handle: null, avatar: null, discordId: null, blocked: false, password: null, old: false, sample: null, ...o });
  const stateOf = u => { if (!states.has(u)) states.set(u, { watch: new Map(), presets: [] }); return states.get(u); };
  users.set(SEED.username, mk({ username: SEED.username, password: SEED.password, old: true, created_at: daysAgo(90) }));
  const sampleAlex = mk({ username: 'alex', old: true, created_at: daysAgo(40), last_login: daysAgo(0.1), name: 'Alex Rivera', handle: 'alexr', avatar: '/__img/avatar-10.png', discordId: '482910374655120990', sample: 7 });
  for (const a of [sampleAlex, mk({ username: 'casey.m', old: true, created_at: daysAgo(21), last_login: daysAgo(3), sample: 4 }), mk({ username: 'jordan_k', old: true, created_at: daysAgo(12), last_login: daysAgo(9), sample: 0 }),
    mk({ username: 'sam', old: true, created_at: daysAgo(30), last_login: daysAgo(1), sample: 12 }), mk({ username: 'taylor-9', old: true, created_at: daysAgo(2), sample: 0 })]) users.set(a.username, a);
  for (const o of SEED.others || []) {
    users.set(o.username, mk({ username: o.username, password: o.password, old: true, created_at: daysAgo(20), last_login: daysAgo(2) }));
    const w = stateOf(o.username).watch;
    for (const row of ROWS.filter(x => x.is_main && x.sport === 'NBA').slice(4, 7)) {
      const it = { game: row.game, player: row.player, stat: row.stat, line: row.line, sport: row.sport, team: row.team, books: row.books, side: 'over', game_time: row.game_time, on: true };
      w.set(wkey(it), it);
    }
    stateOf(o.username).presets.push({ name: 'Strong Overs', data: JSON.stringify({ side: 'over', min_l10: 70 }) });
  }
  let signups = [{ username: 'riley', note: 'Friend of Sam, from the Sunday group', created_at: daysAgo(0.2) }, { username: 'morgan22', note: '', created_at: daysAgo(1.5) }];
  const isAdmin = u => IS_ADMIN && u === SEED.username;
  const nameOf = u => (users.get(u) || {}).name || u;
  const byDiscord = id => [...users.values()].find(a => a.discordId === id);
  const hasStuff = a => (a.sample || 0) + stateOf(a.username).watch.size + stateOf(a.username).presets.length > 0;
  const picksOf = a => (a.sample ?? stateOf(a.username).watch.size);
  function endSessions(u) { for (const [t, s] of sessions) if (s.user === u) sessions.delete(t); }
  function removeUser(u) { endSessions(u); users.delete(u); states.delete(u); }
  function newSession(user, pw = false, kind = 'web') {
    const token = rid(16);
    if (!pw) {                                           // at most 5 Discord sessions an account: a sixth removes the oldest
      const mine = [...sessions].filter(([, s]) => s.user === user && !s.pw).sort((a, b) => a[1].created - b[1].created);
      while (mine.length >= 5) sessions.delete(mine.shift()[0]);
    }
    sessions.set(token, { user, pw, kind, created: Date.now(), exp: Date.now() + 30 * 86400e3 });
    users.get(user).last_login = new Date().toISOString();
    return token;
  }
  const cookie = t => `pb_auth=${t}; Path=/; HttpOnly; SameSite=Lax; Max-Age=2592000`;
  function session(req) {
    const token = cookieVal(req, 'pb_auth'), s = sessions.get(token), a = s && users.get(s.user);
    if (!s || !a || a.blocked || s.exp < Date.now()) return null;
    return { token, ...s };
  }
  const given = (a, o, token) => ({ ok: true, user: a.username, admin: isAdmin(a.username), name: a.name || a.username, avatar: abs(o, a.avatar), token });
  const validUser = u => /^[a-z0-9_.-]{2,24}$/.test(u) && u !== 'admin' && u !== SEED.username;
  const COMMON_PW = new Set(['password', 'password1', 'password12', 'password123', '1234567890', '12345678910', 'qwertyuiop', 'qwerty12345', 'iloveyou123', 'letmein1234', 'welcome1234', 'admin12345', 'changeme123']);
  function pwProblem(pw, u) {
    if (typeof pw !== 'string' || pw.length < 10) return 'password must be at least 10 characters';
    if (pw.length > 128) return 'password is too long (128 max)';
    if (!/[A-Za-z]/.test(pw) || !/[0-9]/.test(pw)) return 'password needs at least one letter and one number';
    if (u && pw.toLowerCase().includes(u)) return "password can't contain your username";
    if (COMMON_PW.has(pw.toLowerCase()) || /^(.)\1+$/.test(pw)) return 'that password is too common, pick another';
    return '';
  }

  // ---------- website pages ----------
  const page = (res, code, title, body, headers = {}) => { res.writeHead(code, { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store', ...headers }); res.end(body); };
  const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const errorPage = (res, code, sentence, headers) => page(res, code, 'Props Board', `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Props Board</title></head><body style="font-family:-apple-system,sans-serif;max-width:30em;margin:3em auto;padding:0 1em"><p>${esc(sentence)}</p><p><a href="/">Back To Props Board</a></p></body></html>`, headers);
  const ERR = {
    canceled: [400, 'Sign-in was canceled.'], blocked: [403, 'This account has been blocked.'],
    taken: [409, 'This Discord account already has its own account here. Sign in with Discord, then use Have An Older Account? to join them.'],
    linked: [409, 'This account is already connected to a different Discord account.'], expired: [400, 'The sign-in ran out. Please try again.'],
    discord: [502, 'Discord did not answer. Please try again.'], failed: [400, 'Sign-in did not work. Please try again.'],
  };

  // ---------- sign-in: start, the mock Discord page, callback, exchange ----------
  const codes = new Map(), linkTokens = new Map(), appCodes = new Map();
  const sweep = m => { for (const [k, v] of m) if (v.exp < Date.now()) m.delete(k); };
  const oauthSet = v => `pb_oauth=${v}; Path=/; HttpOnly; SameSite=Lax; Max-Age=600`;
  const oauthClear = 'pb_oauth=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0';

  function start(req, res, q) {
    const app = q.get('app'), link = q.get('link');
    if (app != null && !/^[A-Za-z0-9_-]{43}$/.test(app)) return errorPage(res, 400, 'That sign-in request was not valid.');
    const state = rid(16), body = b64u(JSON.stringify({ state, app: app || null, link: link || null, exp: Date.now() + 600e3 }));
    res.writeHead(302, { location: `/__discord/authorize?state=${state}`, 'set-cookie': oauthSet(`${body}.${sign(body)}`), 'cache-control': 'no-store' });
    res.end();
  }
  function authorizePage(req, res, q) {
    const state = encodeURIComponent(q.get('state') || ''), exp = Date.now() + 600e3;
    const links = PEOPLE.map(p => { const c = rid(12); codes.set(c, { person: p, exp }); return `<a class="person" href="/auth/discord/callback?code=${c}&amp;state=${state}"><b>${esc(p.name)}</b><small>@${esc(p.handle)} - ${esc(p.about)}</small></a>`; }).join('\n');
    page(res, 200, 'Mock Discord', `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Mock Discord</title>
<style>body{font-family:-apple-system,sans-serif;background:#313338;color:#fff;max-width:28em;margin:2em auto;padding:0 1em}a.person{display:block;background:#5865f2;color:#fff;text-decoration:none;border-radius:10px;padding:18px 16px;margin:12px 0;font-size:1.2em}a.person small{display:block;font-size:.7em;opacity:.85;margin-top:4px}a.cancel{color:#b5bac1;display:inline-block;margin-top:12px}</style></head>
<body><h1>Mock Discord</h1><p>Props Board wants to know who you are. Pick a made-up person to sign in as. This is a local test page, not the real Discord.</p>
${links}
<a class="cancel" href="/auth/discord/callback?error=access_denied&amp;state=${state}">Cancel</a></body></html>`);
  }
  function callback(req, res, q, o) {
    const raw = cookieVal(req, 'pb_oauth') || '', [body, sig] = raw.split('.');
    let opts = null;
    if (body && sig && sign(body) === sig) { try { opts = JSON.parse(Buffer.from(body, 'base64url').toString()); } catch {} }
    const out = { 'set-cookie': [oauthClear] };
    const fail = code => {
      if (opts && opts.app) { res.writeHead(302, { ...out, location: `${APP_URL}?error=${code}` }); return res.end(); }
      return errorPage(res, ERR[code][0], ERR[code][1], out);
    };
    if (!opts || opts.exp < Date.now() || q.get('state') !== opts.state) return fail('expired');
    if (q.get('error')) return fail(q.get('error') === 'access_denied' ? 'canceled' : 'failed');
    sweep(codes);
    const got = codes.get(q.get('code')); codes.delete(q.get('code'));
    if (S.discordDown) return fail('discord');
    if (!got) return fail('failed');
    const p = got.person, prof = { discordId: p.id, name: p.name, handle: p.handle, avatar: p.avatar };
    let acct = null;
    if (opts.link) {                                                         // 1. link
      sweep(linkTokens);
      const lt = linkTokens.get(opts.link); linkTokens.delete(opts.link);
      const target = lt && users.get(lt.user);
      if (!target) return fail('expired');
      const other = byDiscord(p.id);
      if (other && other !== target && hasStuff(other)) return fail('taken');
      if (target.discordId && target.discordId !== p.id) return fail('linked');
      if (other && other !== target) removeUser(other.username);
      acct = target;
    }
    acct = acct || byDiscord(p.id);                                          // 2. sign in
    if (!acct) { const u = 'd' + p.id; acct = mk({ username: u, created_at: new Date().toISOString() }); users.set(u, acct); }
    Object.assign(acct, prof);
    if (acct.blocked) return fail('blocked');
    if (opts.app) {                                                          // 3. finish
      const code = rid(16); appCodes.set(code, { challenge: opts.app, user: acct.username, exp: Date.now() + 120e3 });
      res.writeHead(302, { ...out, location: `${APP_URL}?code=${code}` }); return res.end();
    }
    res.writeHead(302, { 'set-cookie': [oauthClear, cookie(newSession(acct.username))], location: '/' }); res.end();
  }
  async function exchange(req, res, o) {
    const b = await readBody(req); sweep(appCodes);
    const rec = appCodes.get(String(b.code)); appCodes.delete(String(b.code));
    const a = rec && users.get(rec.user);
    if (!a || a.blocked || typeof b.verifier !== 'string' || sha(b.verifier) !== rec.challenge) return send(res, 401, { error: 'expired' });
    const token = newSession(a.username, false, 'app');
    send(res, 200, given(a, o, token), { 'set-cookie': cookie(token) });
  }

  // ---------- password routes (login, signup, logout) ----------
  async function login(req, res) {
    const b = await readBody(req), u = String(b.username || '').trim().toLowerCase(), a = users.get(u);
    if (!S.passwords && u !== SEED.username) return send(res, 403, { error: 'discord' });
    if (!a || !a.password || b.password !== a.password) return send(res, 401, { error: 'bad login' });
    if (a.blocked) return send(res, 403, { error: 'blocked' });
    send(res, 200, { ok: true }, { 'set-cookie': cookie(newSession(u, true, 'pw')) });
  }
  async function signup(req, res) {
    if (S.discord) return send(res, 403, { error: 'discord' });
    const b = await readBody(req), u = String(b.username || '').trim().toLowerCase();
    if (!validUser(u)) return send(res, 400, { error: 'username: 2-24 letters, numbers, . _ - (not admin)' });
    if (users.has(u) || signups.some(x => x.username === u)) return send(res, 409, { error: 'that username is taken' });
    signups.push({ username: u, note: String(b.note || '').slice(0, 200), created_at: new Date().toISOString() });
    send(res, 200, { ok: true });
  }

  // ---------- helpers, pictures ----------
  const note = (res, text) => send(res, 200, { ok: true, note: text + ' (test helper)' });
  async function publicRoute(req, res, u) {
    const route = u.pathname, q = u.searchParams, o = originOf(req), get = req.method === 'GET', post = req.method === 'POST';
    if (route === '/login' && post) { await login(req, res); return true; }
    if (route === '/signup' && post) { await signup(req, res); return true; }
    if (route === '/logout' && post) { sessions.delete(cookieVal(req, 'pb_auth')); send(res, 200, { ok: true }, { 'set-cookie': 'pb_auth=; Path=/; Max-Age=0' }); return true; }
    if (route === '/__login') { res.writeHead(302, { 'set-cookie': cookie(newSession(SEED.username, true, 'pw')), location: '/' }); res.end(); return true; }
    if (route === '/__expire') { sessions.clear(); send(res, 200, { ok: true, note: 'every session ended (test helper)' }); return true; }
    if (route === '/__discord') {
      if (q.has('on')) S.discord = q.get('on') !== '0';
      if (q.has('down')) S.discordDown = q.get('down') === '1';
      if (q.has('setup')) {
        if (!(q.get('setup') in SETUPS)) { send(res, 400, { error: 'setup must be one of ' + Object.keys(SETUPS).join(', ') }); return true; }
        S.setup = q.get('setup');
      }
      // blip=N: the next N reads of the Dashboard's channel list fail as a momentary Discord error would, while the setup check stays good
      if (q.has('blip')) S.blip = Math.max(0, Math.min(20, Number(q.get('blip')) || 0));
      note(res, `Discord sign-in is ${S.discord ? 'on' : 'off'}${S.discordDown ? ' but not answering' : ''}, setup check: ${S.setup}${S.blip ? ', channel-list blips left: ' + S.blip : ''}`); return true;
    }
    if (route === '/__chat') {
      if (q.has('on')) S.chat = q.get('on') !== '0';
      if (q.has('down')) S.down = q.get('down') === '1';
      if (q.has('gap')) S.gapMs = Math.max(0, Number(q.get('gap')) || 0);
      // keep=N&ch=<channel name>: only that channel's newest N messages stay (0 empties it), like a server that is new or quiet
      if (q.has('keep')) {
        const c = CHANNELS.find(x => x.name === (q.get('ch') || '').replace(/^#/, ''));
        if (!c) { send(res, 404, { error: 'no such channel; ch is one of ' + CHANNELS.map(x => x.name).join(', ') }); return true; }
        const n = Math.max(0, Math.min(c.msgs.length, Number(q.get('keep')) || 0));
        c.msgs.splice(0, c.msgs.length - n); c.rev++;
      }
      note(res, `chat is ${S.chat ? 'on' : 'off'}${S.down ? ' and Discord is not answering' : ''}, ${S.gapMs} ms between messages; messages held: ${CHANNELS.map(c => c.name + ' ' + c.msgs.length).join(', ')}`); return true;
    }
    if (route === '/__roles') {
      // delete=<role name or id> removes a role as if it had been deleted in Discord (a channel limited to it shows "lost"); restore=1 brings every role back
      if (q.get('restore') === '1') { ROLES.length = 0; ALL_ROLES.forEach(r => ROLES.push({ ...r })); }
      if (q.has('delete')) {
        const k = q.get('delete'), i = ROLES.findIndex(r => r.id === k || r.name.toLowerCase() === k.toLowerCase());
        if (i < 0) { send(res, 404, { error: 'no such role' }); return true; }
        ROLES.splice(i, 1);
      }
      note(res, 'roles now: ' + (ROLES.map(r => r.name).join(', ') || 'none')); return true;
    }
    if (route === '/__passwords') { if (q.has('on')) S.passwords = q.get('on') !== '0'; note(res, `password sign-in is ${S.passwords ? 'on' : 'off'}`); return true; }
    // /__seen lists the pictures a client has asked for since the mock started (or since /__seen?clear=1), with how often
    if (route === '/__seen' && get) { if (q.has('clear')) seen.clear(); send(res, 200, { pictures: Object.fromEntries(seen) }); return true; }
    if (route.startsWith('/__img/') && get) {
      const name = route.slice(7).replace(/\.png$/, '');
      if (!IMAGES[name]) { send(res, 404, { error: 'not found' }); return true; }
      if (!name.startsWith('avatar-') && name !== 'server') { const k = name + (q.get('k') ? ':' + q.get('k') : ''); seen.set(k, (seen.get(k) || 0) + 1); }
      if (!imageCache.has(name)) imageCache.set(name, IMAGES[name]());
      // ?ms=900 answers that much later and is never kept by the client, like a picture coming over a slow connection
      // ?fail=2&k=<key> answers 500 to the first two requests with that key and loads after, to try "Tap To Retry"
      if (q.has('fail')) {
        const key = (q.get('k') || name) + '|' + name, n = (failCount.get(key) || 0) + 1;
        failCount.set(key, n);
        if (n <= (Number(q.get('fail')) || 0)) { send(res, 500, { error: 'mock failure ' + n }); return true; }
      }
      const wait = Math.max(0, Math.min(8000, Number(q.get('ms')) || 0));
      setTimeout(() => { res.writeHead(200, { 'content-type': 'image/png', 'cache-control': wait ? 'no-store' : 'max-age=3600' }); res.end(imageCache.get(name)); }, wait);
      return true;
    }
    if (route === '/__file/picks.csv' && get) { res.writeHead(200, { 'content-type': 'text/csv', 'content-disposition': 'attachment; filename="picks.csv"' }); res.end(CSV); return true; }
    if (route === '/auth/config' && get) { send(res, 200, { discord: S.discord, password: S.passwords, chat: S.discord && S.chat, board: true }); return true; }
    if (route === '/__discord/authorize') { authorizePage(req, res, q); return true; }
    if (route === '/auth/discord/start' && get) { if (!S.discord) errorPage(res, 404, 'Discord sign-in is not set up.'); else start(req, res, q); return true; }
    if (route === '/auth/discord/callback' && get) { if (!S.discord) errorPage(res, 404, 'Discord sign-in is not set up.'); else callback(req, res, q, o); return true; }
    if (route === '/auth/app/exchange' && post) { if (!S.discord) send(res, 404, { error: 'off' }); else await exchange(req, res, o); return true; }
    return false;
  }

  // ---------- routes that need a session ----------
  async function linkPassword(req, res, sess, o) {
    const me = users.get(sess.user), b = await readBody(req), name = String(b.username || '').trim().toLowerCase();
    if (sess.pw || !/^d\d+$/.test(me.username)) return send(res, 400, { error: 'own' });
    const bucket = (linkTries.get(sess.token) || []).filter(t => t > Date.now() - 60e3);
    if (bucket.length >= 5) return send(res, 429, { error: 'slow' });
    const old = users.get(name === 'admin' ? SEED.username : name);
    if (!old || !old.password || old === me || b.password !== old.password) { bucket.push(Date.now()); linkTries.set(sess.token, bucket); return send(res, 401, { error: 'wrong' }); }
    if (old.discordId) return send(res, 409, { error: 'linked' });
    if (old.blocked) return send(res, 403, { error: 'blocked' });
    const from = stateOf(me.username), to = stateOf(old.username);
    for (const [k, v] of from.watch) if (!to.watch.has(k)) to.watch.set(k, v);
    for (const p of from.presets) if (!to.presets.some(x => x.name === p.name)) to.presets.push(p);
    Object.assign(old, { discordId: me.discordId, name: me.name, handle: me.handle, avatar: me.avatar });
    removeUser(me.username);
    const token = newSession(old.username);
    send(res, 200, given(old, o, token), { 'set-cookie': cookie(token) });
  }
  const linkTries = new Map();

  // The Discord Setup check (GET /api/admin/discord/check): what each state of /__discord?setup=<name> answers.
  // A line is [ok, why] or null for "not checked because an earlier line failed". A state in which one of the
  // bot's own lines fails also makes the channel list answer 502 { error: "discord" }, as the real server does.
  const SETUPS = {
    ok: null,
    refused: [[true], [false, 'refused'], null, null],
    swapped: [[false, 'swapped'], [false, 'swapped'], null, null],
    reach: [[false, 'reach'], [false, 'reach'], null, null],
    limit: [[false, 'limit'], [false, 'limit'], null, null],
    unsure: [[false, 'unsure'], [false, 'unsure'], null, null],
    secretholdstoken: [[false, 'token'], [true], [true], [true]],
    secretrefused: [[false, 'refused'], [true], [true], [true]],
    bothwrong: [[false, 'refused'], [false, 'secret'], null, null],
    tokenmissing: [[true], [false, 'missing'], null, null],
    tokenchars: [[true], [false, 'chars'], null, null],
    tokenissecret: [[true], [false, 'secret'], null, null],
    serverid: [[true], [true], [false, 'id'], null],
    notin: [[true], [true], [false, 'notin'], null],
    nochannels: [[true], [true], [true], [false, 'none']],
  };
  function setupCheck() {
    const keys = ['secret', 'token', 'server', 'channels'];
    const rows = SETUPS[S.setup];
    const checks = keys.map((key, i) => {
      if (!rows) {
        const good = { key, ok: true };
        if (key === 'server') good.name = GUILD.name;
        if (key === 'channels') good.n = CHANNELS.length;
        return good;
      }
      const row = rows[i];
      if (!row) return { key, ok: null };
      return row[0] ? { key, ok: true, ...(key === 'server' ? { name: GUILD.name } : {}), ...(key === 'channels' ? { n: CHANNELS.length } : {}) } : { key, ok: false, why: row[1] };
    });
    return { ok: checks.every(c => c.ok === true), checks };
  }
  // The bot works when its own three lines pass; a wrong client secret alone leaves the channel list answering.
  const botBroken = () => { const rows = SETUPS[S.setup]; return !!rows && !rows.slice(1).every(r => r && r[0]); };

  async function admin(route, req, res, sess, o) {
    if (!isAdmin(sess.user)) return send(res, 403, { error: 'admin only' });
    const get = req.method === 'GET';
    if (route === '/api/admin/users' && get) {
      const list = [...users.values()].filter(a => a.username !== SEED.username)
        .sort((a, b) => (b.last_login || '').localeCompare(a.last_login || '') || (a.username < b.username ? -1 : 1))
        .map(a => ({ username: a.username, created_at: a.created_at, last_login: a.last_login, name: a.name, handle: a.handle, avatar: abs(o, a.avatar), discord: !!a.discordId, blocked: a.blocked, picks: picksOf(a) }));
      return send(res, 200, { users: list });
    }
    if (route === '/api/admin/requests' && get) return send(res, 200, { requests: [...signups].sort((a, b) => a.created_at < b.created_at ? -1 : 1) });
    if (route === '/api/admin/settings' && get) {
      const old = [...users.values()].filter(a => a.old && a.username !== SEED.username);
      return send(res, 200, { password_login: S.passwords ? 'on' : 'off', discord: S.discord, chat: S.discord && S.chat, linked: old.filter(a => a.discordId).length, unlinked: old.filter(a => !a.discordId).length });
    }
    if (route === '/api/admin/discord/check' && get) {
      if (!S.discord) return send(res, 503, { error: 'off' });
      return send(res, 200, setupCheck());
    }
    if (route === '/api/admin/chat/channels' && (get || req.method === 'POST')) {
      if (!(S.discord && S.chat)) return send(res, 503, { error: 'off' });
      if (S.down || botBroken()) return send(res, 502, { error: 'discord' });
      if (get && S.blip > 0) { S.blip--; return send(res, 502, { error: 'discord' }); }
      if (get) return send(res, 200, adminChannels());
      const b = await readBody(req);
      if (!Array.isArray(b.ids)) return send(res, 400, { error: 'ids is required' });
      if (b.ids.length > 25 || b.ids.some(x => !SNOW.test(String(x)))) return send(res, 400, { error: 'bad list' });
      let next = null;
      if (b.view !== undefined) {
        const raw = b.view;
        if (!raw || typeof raw !== 'object' || Array.isArray(raw) || Object.keys(raw).length > 50) return send(res, 400, { error: 'bad view' });
        for (const [cid, list] of Object.entries(raw)) if (!SNOW.test(cid) || !Array.isArray(list) || list.length > 25 || list.some(x => !SNOW.test(String(x)))) return send(res, 400, { error: 'bad view' });
        const real = new Set(pickRoles().map(r => r.id));
        next = { ...S.view };
        for (const [cid, list] of Object.entries(raw)) {
          if (!CHANNELS.some(c => c.id === cid)) continue;
          const picked = [...new Set(list.map(String))].filter(x => real.has(x));
          if (picked.length) next[cid] = picked; else delete next[cid];
        }
        for (const k of Object.keys(next)) if (!CHANNELS.some(c => c.id === k) || !next[k].length) delete next[k];
      }
      S.chosen = new Set(b.ids.map(String).filter(id => CHANNELS.some(c => c.id === id)));
      if (next) S.view = next;
      return send(res, 200, adminChannels());
    }
    if (req.method !== 'POST') return send(res, 404, { error: 'not found' });
    const b = await readBody(req), u = String(b.username || '').trim().toLowerCase();
    if (route === '/api/admin/settings') {
      if (b.password_login !== 'on' && b.password_login !== 'off') return send(res, 400, { error: 'password_login must be on or off' });
      S.passwords = b.password_login === 'on';
      return send(res, 200, { ok: true });
    }
    if (route === '/api/admin/users/block') {
      const a = users.get(u);
      if (!a || u === SEED.username) return send(res, 404, { error: 'no such user' });
      a.blocked = !!b.on; if (a.blocked) endSessions(u);
      return send(res, 200, { ok: true });
    }
    if (route === '/api/admin/users/delete') {
      if (!validUser(u) && !/^d\d+$/.test(u)) return send(res, 400, { error: 'bad username' });
      removeUser(u);
      return send(res, 200, { ok: true });
    }
    if (!S.passwords && ['/api/admin/users', '/api/admin/requests/approve', '/api/admin/requests/deny', '/api/admin/users/reset'].includes(route)) return send(res, 403, { error: 'discord' });
    if (route === '/api/admin/users') {
      if (!validUser(u)) return send(res, 400, { error: 'username: 2-24 letters, numbers, . _ - (not admin)' });
      const bad = pwProblem(b.password, u); if (bad) return send(res, 400, { error: bad });
      removeUser(u); users.set(u, mk({ username: u, password: b.password, old: true, created_at: new Date().toISOString() }));
      return send(res, 200, { ok: true });
    }
    if (route === '/api/admin/requests/approve' || route === '/api/admin/requests/deny') {
      if (!signups.some(x => x.username === u)) return send(res, 404, { error: 'no such request' });
      const approve = route.endsWith('approve'), taken = users.has(u);
      signups = signups.filter(x => x.username !== u);
      if (approve && taken) return send(res, 409, { error: 'that username already has an account; request removed' });
      if (approve) users.set(u, mk({ username: u, old: true, created_at: new Date().toISOString() }));
      return send(res, 200, { ok: true });
    }
    if (route === '/api/admin/users/reset') {
      if (!validUser(u)) return send(res, 400, { error: 'bad username' });
      const bad = pwProblem(b.password, u); if (bad) return send(res, 400, { error: bad });
      if (!users.has(u)) return send(res, 404, { error: 'no such user' });
      users.get(u).password = b.password;
      return send(res, 200, { ok: true });
    }
    return send(res, 404, { error: 'not found' });
  }

  // ---------- chat ----------
  const sentLog = new Map();     // person id -> times of messages sent through the app
  const person = a => PEOPLE.find(p => p.id === a.discordId) || null;
  const visible = p => CHANNELS.filter((c, i) => S.chosen.has(c.id) && p && p.member && p.view[i] && mayView(p, c));
  async function chat(route, req, res, sess, q, o) {
    const a = users.get(sess.user), p = person(a), on = S.discord && S.chat;
    if (route === '/api/chat/state' && req.method === 'GET') {
      if (!on) return send(res, 200, { on: false, linked: false, member: false, muted: false, invite: null, server: null, me: null, channels: [] });
      if (S.down) return send(res, 502, { error: 'discord' });
      const linked = !!a.discordId, member = !!(p && p.member);
      return send(res, 200, {
        on: true, linked, member, muted: !!(p && p.member && p.muted), invite: INVITE,
        server: { id: GUILD.id, name: GUILD.name, icon: abs(o, GUILD.icon) },
        me: linked ? { id: a.discordId, name: a.name, avatar: abs(o, a.avatar) } : null,
        channels: member ? visible(p).map(c => ({ id: c.id, name: c.name, topic: c.topic, send: !!p.send[CHANNELS.indexOf(c)] })) : [],
      });
    }
    const isMsgs = route === '/api/chat/messages' && req.method === 'GET', isSend = route === '/api/chat/send' && req.method === 'POST';
    if (!isMsgs && !isSend) return send(res, 404, { error: 'not found' });
    if (!on) return send(res, 503, { error: 'off' });
    if (S.down) return send(res, 502, { error: 'discord' });
    if (!a.discordId) return send(res, 403, { error: 'link' });
    if (!p || !p.member) return send(res, 403, { error: 'member' });
    if (isMsgs) {
      const ch = visible(p).find(c => c.id === q.get('channel'));
      if (!ch) return send(res, 404, { error: 'channel' });
      const last = ch.msgs[ch.msgs.length - 1];   // a channel nobody has posted in yet has no last message
      const v = `${last ? last.id : '0'}.${ch.rev}`, size = ch === PIC ? 30 : 50;   // the second channel hands out short pages, to exercise a client's paging rule
      if (q.has('before')) {
        let before; try { before = BigInt(q.get('before')); } catch { return send(res, 400, { error: 'before' }); }
        const older = ch.msgs.filter(m => BigInt(m.id) < before);
        const page = older.slice(-size);
        return send(res, 200, { messages: page.map(m => outMsg(m, o)), more: older.length > page.length, oldest: page.length ? page[0].id : null });
      }
      if (q.get('have') === v) return send(res, 200, { same: true });
      const page = ch.msgs.slice(-size);
      return send(res, 200, { v, messages: page.map(m => outMsg(m, o)), more: ch.msgs.length > page.length, oldest: page.length ? page[0].id : null });
    }
    const b = await readBody(req);
    if (p.muted) return send(res, 403, { error: 'muted' });
    const ci = CHANNELS.findIndex(c => c.id === String(b.channel)), ch = CHANNELS[ci];
    if (!ch || !S.chosen.has(ch.id) || !p.view[ci] || !mayView(p, ch)) return send(res, 404, { error: 'channel' });
    if (!p.send[ci]) return send(res, 403, { error: 'readonly' });
    const text = typeof b.text === 'string' ? b.text.trim() : '';
    if (!text || text.length > 2000) return send(res, 400, { error: 'text' });
    const now = Date.now(), log = (sentLog.get(p.id) || []).filter(t => t > now - 300e3);
    let wait = 0;
    if (log.length && now - log[log.length - 1] < S.gapMs) wait = Math.ceil((log[log.length - 1] + S.gapMs - now) / 1000);
    if (log.length >= 30) wait = Math.max(wait, Math.ceil((log[0] + 300e3 - now) / 1000));
    if (wait) { sentLog.set(p.id, log); return send(res, 429, { error: 'slow', wait }); }
    log.push(now); sentLog.set(p.id, log);
    const m = { ...bare({ id: a.discordId, name: a.name, avatar: a.avatar }), app: true, id: nextId(now), ts: now, text, chid: ch.id };
    ch.msgs.push(m); ch.rev++;
    return send(res, 200, { message: outMsg(m, o) });
  }

  async function apiRoute(route, req, res, sess, u) {
    const o = originOf(req);
    if (route === '/api/me') {
      const a = users.get(sess.user), s = sessions.get(sess.token);
      if (!s.pw && s.exp - Date.now() < 15 * 86400e3) { s.exp = Date.now() + 30 * 86400e3; res.setHeader('set-cookie', cookie(sess.token)); }
      send(res, 200, { user: a.username, admin: isAdmin(a.username), name: a.name || a.username, handle: a.handle, avatar: abs(o, a.avatar), discord: !!a.discordId, link: !a.discordId && S.discord, pw: sess.pw });
      return true;
    }
    if (route === '/api/link/start' && req.method === 'POST') {
      if (!S.discord) { send(res, 404, { error: 'off' }); return true; }
      const token = rid(16); linkTokens.set(token, { user: sess.user, exp: Date.now() + 300e3 });
      send(res, 200, { token }); return true;
    }
    if (route === '/api/link/password' && req.method === 'POST') {
      if (!S.discord) send(res, 404, { error: 'off' }); else await linkPassword(req, res, sess, o);
      return true;
    }
    if (route.startsWith('/api/admin/')) { await admin(route, req, res, sess, o); return true; }
    if (route.startsWith('/api/chat/')) { await chat(route, req, res, sess, u.searchParams, o); return true; }
    return false;
  }

  return { publicRoute, apiRoute, session, stateOf, nameOf, isAdmin, userOf: u => users.get(u) };
}
