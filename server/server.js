// 마주피움 중계 서버 — 방 코드로 모인 사람들에게 수·이름·이모지·핑을 전달만 합니다. (규칙 검사는 각 클라이언트가 함)
//   실행: npm install && npm start      (PORT, ALLOWED_ORIGINS 환경변수. 자세한 건 README.md)
'use strict';
const http = require('http');
const { WebSocketServer } = require('ws');

const PORT = parseInt(process.env.PORT || '8080', 10);
// 접속을 허용할 웹 주소(Origin). 쉼표로 구분. "https://html-classic.itch.zone" 처럼 통째로, 또는 ".itch.zone" 처럼 끝부분만.
// 비워 두면 모두 허용(개발용). exe 같은 앱은 Origin 이 없어서 항상 통과.
const ORIGINS = (process.env.ALLOWED_ORIGINS || '').split(',').map(s => s.trim()).filter(Boolean);
const MAX_MEMBERS = 12;
const MAX_ROOMS = 500;
const CODE_CHARS = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const FLOWERS = 12;
const EMOJIS = new Set(['smile', 'heart', 'clap', 'wow', 'sad', 'gg', 'think', 'bad']);
const PING_KINDS = new Set(['look', 'here', 'no']);
const AI_LEVELS = new Set(['novice', 'apprentice', 'decent', 'pro', 'artist', 'elf']);
const MAX_START = 12000;
const MAX_CHAT = 200;          // 한 줄 글자 수
const CHAT_KEEP = 60;          // 방에 보관하는 최근 줄 수 (늦게 들어온 사람·돌아온 사람이 볼 수 있게)
// 연결이 끊겨도 자리를 지켜 주는 시간. 이 안에 같은 이름으로 다시 들어오면 그대로 이어 감 (기기·주소와 상관없음)
const GRACE_MS = parseInt(process.env.GRACE_SECONDS || '600', 10) * 1000;

const rooms = new Map();
let nextClientId = 1;

function originOk(origin) {
  if (!ORIGINS.length || !origin) return true;
  return ORIGINS.some(o => origin === o || (o.startsWith('.') && origin.endsWith(o)) || (o.startsWith('.') && origin === 'https://' + o.slice(1)));
}

// 방 이름: 앞뒤 공백·제어 문자를 지우고 20글자까지
function cleanTitle(t) { return String(t == null ? '' : t).replace(/[\u0000-\u001f\u007f]/g, '').replace(/\s+/g, ' ').trim().slice(0, 20); }
function cleanName(s) {
  s = String(s == null ? '' : s).replace(/[\u0000-\u001f\u007f]/g, '').trim();
  return Array.from(s).slice(0, 12).join('') || '정원사';
}

function newCode() {
  for (let tries = 0; tries < 200; tries++) {
    let c = '';
    for (let i = 0; i < 4; i++) c += CODE_CHARS[Math.floor(Math.random() * CODE_CHARS.length)];
    if (!rooms.has(c)) return c;
  }
  return null;
}

function send(ws, obj) { if (ws.readyState === 1) ws.send(JSON.stringify(obj)); }
function broadcast(room, obj, exceptId) {
  const s = JSON.stringify(obj);
  for (const m of room.members.values()) if (m.id !== exceptId && m.ws && m.ws.readyState === 1) m.ws.send(s);
}

function seatView(s) {
  if (!s) return null;
  return s.k === 'ai' ? { k: 'ai', level: s.level, flower: s.flower } : { k: 'p', id: s.id };
}

function flowerOfSeat(room, side) {
  const s = room.seats[side];
  if (!s) return null;
  if (s.k === 'ai') return s.flower;
  const m = room.members.get(s.id);
  return m ? m.flower : null;
}

function roomView(room) {
  return {
    code: room.code, host: room.host,
    members: [...room.members.values()].map(m => ({ id: m.id, name: m.name, flower: m.flower, away: m.ws ? undefined : true })),
    seats: { red: seatView(room.seats.red), blue: seatView(room.seats.blue) },
    flowers: { red: flowerOfSeat(room, 'red'), blue: flowerOfSeat(room, 'blue') },
    settings: room.settings, playing: room.playing, chat: room.chat.slice(-CHAT_KEEP),
    game: room.playing ? { next: room.game.next, n: room.game.n, moves: room.game.moves, flowers: room.game.flowers, first: room.game.first } : null,
  };
}
function sendRoom(room) {
  const v = roomView(room);
  for (const m of room.members.values()) if (m.ws) send(m.ws, { t: 'room', you: m.id, room: v });
}

function freeFlower(room, avoid) {
  const used = new Set(avoid);
  for (const m of room.members.values()) used.add(m.flower);
  for (let f = 1; f <= FLOWERS; f++) if (!used.has(f)) return f;
  for (let f = 1; f <= FLOWERS; f++) if (!avoid.includes(f)) return f;
  return 1;
}

function removeFromSeats(room, id) {
  for (const side of ['red', 'blue']) { const s = room.seats[side]; if (s && s.k === 'p' && s.id === id) room.seats[side] = null; }
}
function otherSide(side) { return side === 'red' ? 'blue' : 'red'; }

function endGame(room, reason, side) {
  if (!room.playing) return;
  room.playing = false; room.game = null;
  broadcast(room, { t: 'ended', reason: reason || 'end', side: side || null });
  sendRoom(room);
}

// 연결만 끊긴 경우: 자리를 그대로 두고 기다림 (GRACE_MS 안에 같은 이름으로 돌아오면 이어서)
function dropConnection(c) {
  const room = c.room;
  if (!room) return;
  const m = room.members.get(c.id);
  c.room = null;
  if (!m || m.ws !== c.ws) return;               // 이미 다른 연결이 이어받았음
  m.ws = null;
  clearTimeout(m.timer);
  m.timer = setTimeout(() => { m.timer = null; if (!m.ws && room.members.get(m.id) === m) removeMember(room, m.id); }, GRACE_MS);
  if (m.timer.unref) m.timer.unref();
  sendRoom(room);
}

function leaveRoom(c) {
  const room = c.room;
  if (!room) return;
  c.room = null;
  removeMember(room, c.id);
}

function removeMember(room, id) {
  const old = room.members.get(id);
  if (old) clearTimeout(old.timer);
  const c = { id };
  const seatedSide = ['red', 'blue'].find(sd => room.seats[sd] && room.seats[sd].k === 'p' && room.seats[sd].id === c.id);
  room.members.delete(c.id);
  removeFromSeats(room, c.id);
  if (room.members.size === 0) { rooms.delete(room.code); return; }
  if (room.host === c.id) {
    const live = [...room.members.values()].filter(m => m.ws).map(m => m.id);
    room.host = Math.min(...(live.length ? live : room.members.keys()));
  }
  if (room.playing && seatedSide) endGame(room, 'left', seatedSide);
  else sendRoom(room);
}

function cleanTok(t) { t = String(t == null ? '' : t); return /^[A-Za-z0-9_-]{16,64}$/.test(t) ? t : ''; }
function sameName(a, b) { return a.normalize('NFC').toLowerCase() === b.normalize('NFC').toLowerCase(); }

// 같은 이름의 기존 참가자를 이어받음. 돌려주는 값: 이어받았으면 true
function takeOver(c, room, m) {
  const oldWs = m.ws;
  clearTimeout(m.timer); m.timer = null;
  if (oldWs) { const oc = oldWs._c; if (oc) oc.room = null; send(oldWs, { t: 'replaced' }); try { oldWs.close(); } catch (e) {} }
  m.ws = c.ws; c.id = m.id; c.room = room; c.name = m.name;
  if (c.tok) m.tok = c.tok;
  send(c.ws, { t: 'resumed' });
  sendRoom(room);
}

function joinRoom(c, room, name) {
  c.name = cleanName(name);
  const id = room.nextMemberId++;
  c.id = id; c.room = room;
  room.members.set(id, { id, name: c.name, flower: freeFlower(room, []), ws: c.ws, tok: c.tok || '' });
  return id;
}

const handlers = {
  create(c, m) {
    c.tok = cleanTok(m.tok);
    if (c.room) leaveRoom(c);
    if (rooms.size >= MAX_ROOMS) return send(c.ws, { t: 'err', msg: '지금은 방을 더 만들 수 없어요. 잠시 뒤에 다시 시도해 주세요.' });
    const code = newCode();
    if (!code) return send(c.ws, { t: 'err', msg: '방을 만들지 못했어요.' });
    const room = { code, host: 0, nextMemberId: 1, members: new Map(), seats: { red: null, blue: null },
      settings: { rule: 'two', first: 'red', pings: true, start: '', public: false, title: cleanTitle(m.title) }, playing: false, game: null, chat: [] };
    rooms.set(code, room);
    room.host = joinRoom(c, room, m.name);
    sendRoom(room);
  },
  join(c, m) {
    c.tok = cleanTok(m.tok);
    if (c.room) leaveRoom(c);
    const code = String(m.code || '').toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 4);
    const room = rooms.get(code);
    if (!room) return send(c.ws, { t: 'err', msg: '그런 화원이 없어요. 코드를 다시 확인해 주세요.', code: 'noroom' });
    const nm = cleanName(m.name);
    // 1) 이 브라우저 탭의 토큰이 같으면 같은 사람 (연결이 남아 있어도 이어받음)
    const byTok = c.tok && [...room.members.values()].find(x => x.tok && x.tok === c.tok);
    if (byTok) return takeOver(c, room, byTok);
    // 2) 연결이 끊긴 자리는 같은 이름이면 누가 와도 이어받음 (기기가 바뀌어도 됨)
    const same = [...room.members.values()].find(x => sameName(x.name, nm));
    if (same) {
      if (!same.ws) return takeOver(c, room, same);
      return send(c.ws, { t: 'err', msg: '같은 이름이 이미 접속해 있어요. 다른 이름을 쓰거나, 쓰던 기기가 끊긴 뒤에 다시 들어와 주세요.', code: 'dupname' });
    }
    if (room.members.size >= MAX_MEMBERS) return send(c.ws, { t: 'err', msg: '화원이 가득 찼어요.' });
    joinRoom(c, room, m.name);
    sendRoom(room);
  },
  hb(c) { send(c.ws, { t: 'hb' }); },
  // 공개 화원 목록: 방장이 '공개'로 해 둔 방 중 아직 자리가 있는 것
  list(c) {
    const out = [];
    for (const r of rooms.values()) {
      if (!r.settings.public || r.members.size >= MAX_MEMBERS) continue;
      const host = r.members.get(r.host);
      out.push({ code: r.code, title: r.settings.title || '', host: host ? host.name : '?', n: r.members.size, playing: r.playing,
        open: (r.seats.red ? 0 : 1) + (r.seats.blue ? 0 : 1), rule: r.settings.rule });
    }
    out.sort((a, b) => (b.open > 0) - (a.open > 0) || b.n - a.n);
    send(c.ws, { t: 'list', rooms: out.slice(0, 30) });
  },
  chat(c, m) {
    const room = c.room; if (!room) return;
    const text = Array.from(String(m.text == null ? '' : m.text).replace(/[\u0000-\u001f\u007f]/g, ' ').trim()).slice(0, MAX_CHAT).join('');
    if (!text) return;
    const now = Date.now();
    c.chatTimes = (c.chatTimes || []).filter(t => now - t < 10000);
    if (c.chatTimes.length >= 5) return send(c.ws, { t: 'err', msg: '채팅이 너무 빨라요. 잠시 뒤에 다시 보내 주세요.' });
    c.chatTimes.push(now);
    const mem = room.members.get(c.id);
    const line = { from: c.id, name: mem ? mem.name : c.name, text, at: now };
    room.chat.push(line); if (room.chat.length > CHAT_KEEP) room.chat.shift();
    broadcast(room, { t: 'chat', line });
  },
  leave(c) { leaveRoom(c); send(c.ws, { t: 'left' }); },
  seat(c, m) {
    const room = c.room; if (!room || room.playing) return;
    const host = room.host === c.id;
    const target = (m.id != null && host) ? Number(m.id) : c.id;
    if (!room.members.has(target)) return;
    const side = m.side;
    if ((side === 'red' || side === 'blue') && room.seats[side] && !host && !(room.seats[side].k === 'p' && room.seats[side].id === target)) {
      return send(c.ws, { t: 'err', msg: '이미 자리가 찼어요.' });
    }
    removeFromSeats(room, target);
    if (side === 'red' || side === 'blue') {
      room.seats[side] = { k: 'p', id: target };
      // 같은 꽃이면 방금 앉은 쪽의 꽃을 바꿈
      const f = flowerOfSeat(room, side), g = flowerOfSeat(room, otherSide(side));
      if (f != null && f === g) room.members.get(target).flower = freeFlower(room, [g]);
    }
    sendRoom(room);
  },
  ai(c, m) {
    const room = c.room; if (!room || room.playing || room.host !== c.id) return;
    const side = m.side;
    if (side !== 'red' && side !== 'blue') return;
    if (m.level == null) { if (room.seats[side] && room.seats[side].k === 'ai') room.seats[side] = null; return sendRoom(room); }
    if (!AI_LEVELS.has(m.level)) return;
    const opp = flowerOfSeat(room, otherSide(side));
    let fl = Number(m.flower) | 0;
    if (fl < 1 || fl > FLOWERS || fl === opp) fl = freeFlower(room, [opp]);
    room.seats[side] = { k: 'ai', level: m.level, flower: fl };
    sendRoom(room);
  },
  flower(c, m) {
    const room = c.room; if (!room || room.playing) return;
    const f = Number(m.id) | 0;
    if (f < 1 || f > FLOWERS) return;
    const me = room.members.get(c.id);
    for (const side of ['red', 'blue']) {
      const s = room.seats[side];
      if (s && s.k === 'p' && s.id === c.id) {
        const g = flowerOfSeat(room, otherSide(side));
        if (g === f) { sendRoom(room); return send(c.ws, { t: 'err', msg: '상대가 이미 고른 꽃이에요.' }); }
      }
    }
    me.flower = f;
    sendRoom(room);
  },
  settings(c, m) {
    const room = c.room; if (!room || room.playing || room.host !== c.id) return;
    const s = room.settings, v = m.settings || {};
    if (v.rule === 'two' || v.rule === 'broom') s.rule = v.rule;
    if (v.first === 'red' || v.first === 'blue' || v.first === 'random') s.first = v.first;
    if (typeof v.pings === 'boolean') s.pings = v.pings;
    if (typeof v.public === 'boolean') s.public = v.public;
    if (typeof v.title === 'string') s.title = cleanTitle(v.title);
    if (typeof v.start === 'string') s.start = v.start.slice(0, MAX_START);
    sendRoom(room);
  },
  kick(c, m) {
    const room = c.room; if (!room || room.host !== c.id) return;
    const t = room.members.get(Number(m.id));
    if (!t || t.id === c.id) return;
    if (t.ws) { send(t.ws, { t: 'kicked' }); const tc = t.ws._c; if (tc) tc.room = null; }
    removeMember(room, t.id);
  },
  start(c, m) {
    const room = c.room; if (!room || room.playing || room.host !== c.id) return;
    if (!room.seats.red || !room.seats.blue) return send(c.ws, { t: 'err', msg: '두 자리에 모두 앉아야 시작할 수 있어요.' });
    let fr = flowerOfSeat(room, 'red'), fb = flowerOfSeat(room, 'blue');
    if (fr === fb) fb = freeFlower(room, [fr]);
    let first = room.settings.first;
    if (first === 'random') first = Math.random() < 0.5 ? 'red' : 'blue';
    const next = (m.next === 'red' || m.next === 'blue') ? m.next : first;       // 시작 기보가 있으면 클라이언트가 계산한 다음 차례
    const n = Math.max(1, Math.min(60, Number(m.n) | 0 || 1));
    room.playing = true;
    room.game = { next, n, moves: [], flowers: { red: fr, blue: fb }, first };
    sendRoom(room);
    broadcast(room, { t: 'start', next, n, first, flowers: room.game.flowers });
  },
  move(c, m) {
    const room = c.room; if (!room || !room.playing) return;
    const g = room.game, side = m.side;
    if (side !== 'red' && side !== 'blue') return;
    const s = room.seats[side];
    const ok = s && ((s.k === 'p' && s.id === c.id) || (s.k === 'ai' && room.host === c.id));
    if (!ok) return send(c.ws, { t: 'err', msg: '내 차례가 아니에요.', code: 'notyours' });
    if (side !== g.next || Number(m.n) !== g.n) return send(c.ws, { t: 'err', msg: '수 순서가 맞지 않아요.', code: 'order' });
    const mv = String(m.mv || '').slice(0, 24);
    if (!/^[0-9a-z<>#-]{1,24}$/i.test(mv)) return;
    const bd = Number(m.bd) | 0;
    g.moves.push({ side, n: g.n, mv, bd: bd || undefined });
    g.n += 1; g.next = otherSide(side);
    broadcast(room, { t: 'move', side, n: g.moves[g.moves.length - 1].n, mv, bd: bd || undefined, by: c.id });
  },
  bloom(c, m) {
    const room = c.room; if (!room || !room.playing) return;
    const side = m.side;
    if (side !== 'red' && side !== 'blue') return;
    const s = room.seats[side];
    const ok = s && ((s.k === 'p' && s.id === c.id) || (s.k === 'ai' && room.host === c.id));
    if (!ok) return;
    broadcast(room, { t: 'bloom', side, d: Number(m.d) | 0, by: c.id });
  },
  end(c, m) {
    const room = c.room; if (!room || !room.playing) return;
    const seated = ['red', 'blue'].some(sd => room.seats[sd] && room.seats[sd].k === 'p' && room.seats[sd].id === c.id);
    if (!seated && room.host !== c.id) return;
    endGame(room, 'end');
  },
  emoji(c, m) {
    const room = c.room; if (!room || !EMOJIS.has(m.e)) return;
    if (c.lastEmoji && Date.now() - c.lastEmoji < 700) return;
    c.lastEmoji = Date.now();
    broadcast(room, { t: 'emoji', from: c.id, e: m.e });
  },
  ping(c, m) {
    const room = c.room; if (!room) return;
    const seated = ['red', 'blue'].some(sd => room.seats[sd] && room.seats[sd].k === 'p' && room.seats[sd].id === c.id);
    if (!seated && !room.settings.pings && room.host !== c.id) return send(c.ws, { t: 'err', msg: '이 화원은 관중 핑을 허용하지 않아요.' });
    if (c.lastPing && Date.now() - c.lastPing < 400) return;
    c.lastPing = Date.now();
    const cell = Number(m.cell) | 0;
    if (cell < 1 || cell > 200) return;
    broadcast(room, { t: 'ping', from: c.id, cell, k: PING_KINDS.has(m.k) ? m.k : 'look' });
  },
};

function start(port) {
  const server = http.createServer((req, res) => {
    res.writeHead(200, { 'content-type': 'text/plain; charset=utf-8' });
    res.end('Mazupium relay server OK  rooms=' + rooms.size + '\n');
  });
  const wss = new WebSocketServer({ server, maxPayload: 32 * 1024,
    verifyClient: (info, cb) => { if (originOk(info.origin)) cb(true); else cb(false, 403, 'origin not allowed'); } });
  wss.on('connection', ws => {
    const c = { id: 0, ws, name: '', room: null, tokens: 30, tAt: Date.now(), alive: true, pongAt: 0 };
    ws._c = c;
    send(ws, { t: 'hello', ver: 1 });
    ws.on('pong', () => { c.alive = true; c.pongAt = Date.now(); });
    ws.on('message', data => {
      const now = Date.now();
      c.tokens = Math.min(30, c.tokens + (now - c.tAt) / 1000 * 20); c.tAt = now;
      if (--c.tokens < 0) return;
      let m; try { m = JSON.parse(data.toString()); } catch (e) { return; }
      if (!m || typeof m.t !== 'string') return;
      const h = handlers[m.t];
      if (h && Object.prototype.hasOwnProperty.call(handlers, m.t)) { try { h(c, m); } catch (e) { console.error('handler error', m.t, e); } }
    });
    ws.on('close', () => dropConnection(c));
    ws.on('error', () => {});
  });
  const hb = setInterval(() => {
    for (const ws of wss.clients) { if (!ws._c.alive) { ws.terminate(); continue; } ws._c.alive = false; try { ws.ping(); } catch (e) {} }
  }, 25000);
  wss.on('close', () => clearInterval(hb));
  return new Promise(res => server.listen(port, () => { console.log('마주피움 서버 포트 ' + server.address().port + (ORIGINS.length ? ' (허용 Origin: ' + ORIGINS.join(', ') + ')' : ' (모든 Origin 허용)')); res({ server, wss }); }));
}

if (require.main === module) start(PORT);
module.exports = { start, rooms };
