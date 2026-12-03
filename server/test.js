// 서버 시험:  node test.js
'use strict';
process.env.GRACE_SECONDS = '2';
const WebSocket = require('ws');
const { start, rooms } = require('./server.js');
let fails = 0;
function check(name, cond, extra) { if (!cond) { fails++; console.log('실패:', name, extra === undefined ? '' : JSON.stringify(extra)); } }
const sleep = ms => new Promise(r => setTimeout(r, ms));

function client(port, name) {
  return new Promise(res => {
    const ws = new WebSocket('ws://localhost:' + port);
    const c = { ws, name, got: [], id: 0, room: null };
    ws.on('message', d => { const m = JSON.parse(d.toString()); c.got.push(m); if (m.t === 'room') { c.id = m.you; c.room = m.room; } });
    ws.on('open', () => res(c));
    c.send = o => ws.send(JSON.stringify(o));
    c.last = t => [...c.got].reverse().find(m => m.t === t);
    c.all = t => c.got.filter(m => m.t === t);
  });
}

(async () => {
  const { server, wss } = await start(0);
  const port = server.address().port;
  const a = await client(port, 'A'), b = await client(port, 'B'), s = await client(port, 'S');
  a.send({ t: 'create', name: '가나다' }); await sleep(80);
  check('방 만들기', a.room && /^[A-Z0-9]{4}$/.test(a.room.code), a.room);
  check('방장', a.room.host === a.id && a.room.members.length === 1);
  const code = a.room.code;
  b.send({ t: 'join', code: code.toLowerCase(), name: 'Bob' }); await sleep(80);
  check('소문자 코드로 입장', b.room && b.room.members.length === 2);
  check('모두에게 갱신', a.room.members.length === 2);
  const x = await client(port, 'X'); x.send({ t: 'join', code: 'ZZZZ', name: 'x' }); await sleep(60);
  check('없는 방', x.last('err') && x.last('err').code === 'noroom');
  // 좌석
  a.send({ t: 'seat', side: 'red' }); b.send({ t: 'seat', side: 'blue' }); await sleep(80);
  check('좌석', a.room.seats.red.id === a.id && a.room.seats.blue.id === b.id, a.room.seats);
  b.send({ t: 'seat', side: 'red' }); await sleep(60);
  check('남이 앉은 자리는 못 앉음', b.last('err') && a.room.seats.red.id === a.id);
  // 꽃: 같은 꽃 선택 거절
  const fa = a.room.members.find(m => m.id === a.id).flower;
  b.send({ t: 'flower', id: fa }); await sleep(60);
  check('상대 꽃은 못 고름', b.last('err') && b.last('err').msg.includes('꽃'));
  b.send({ t: 'flower', id: 12 }); await sleep(60);
  check('꽃 바꾸기', a.room.members.find(m => m.id === b.id).flower === 12);
  // 설정은 방장만
  b.send({ t: 'settings', settings: { rule: 'broom' } }); await sleep(50);
  check('방장 아니면 설정 불가', a.room.settings.rule === 'two');
  a.send({ t: 'settings', settings: { rule: 'broom', first: 'random', pings: false, start: '1.0a-3>2' } }); await sleep(60);
  check('설정', a.room.settings.rule === 'broom' && a.room.settings.first === 'random' && a.room.settings.pings === false && a.room.settings.start === '1.0a-3>2');
  // 관전자
  s.send({ t: 'join', code, name: 'Spec' }); await sleep(60);
  check('관전자 입장', s.room && s.room.members.length === 3);
  // AI 좌석 (방장만)
  b.send({ t: 'ai', side: 'blue', level: 'elf' }); await sleep(50);
  check('AI 는 방장만', a.room.seats.blue.k === 'p');
  a.send({ t: 'seat', side: null }); a.send({ t: 'ai', side: 'red', level: 'pro', flower: 3 }); await sleep(80);
  check('AI 자리', a.room.seats.red && a.room.seats.red.k === 'ai' && a.room.seats.red.level === 'pro' && a.room.flowers.red === 3, a.room.seats);
  // 시작
  b.send({ t: 'start' }); await sleep(40);
  check('방장만 시작', !a.room.playing);
  a.send({ t: 'settings', settings: { first: 'red' } }); await sleep(40);
  a.send({ t: 'start' }); await sleep(80);
  check('시작', a.room.playing && a.last('start') && a.last('start').next === 'red' && b.last('start') && s.last('start'));
  check('꽃 두 개가 다름', a.last('start').flowers.red !== a.last('start').flowers.blue, a.last('start'));
  // 수: AI(red)는 방장만, 순서 검사
  b.send({ t: 'move', side: 'red', n: 1, mv: '0a-3>2' }); await sleep(40);
  check('남의 AI 수는 못 보냄', a.all('move').length === 0);
  a.send({ t: 'move', side: 'red', n: 1, mv: '0a-3>2' }); await sleep(60);
  check('방장이 AI 수를 보냄', b.all('move').length === 1 && s.all('move').length === 1 && b.last('move').mv === '0a-3>2' && b.last('move').side === 'red');
  a.send({ t: 'move', side: 'red', n: 2, mv: '0b-3>2' }); await sleep(40);
  check('같은 쪽이 두 번 못 둠', b.all('move').length === 1);
  b.send({ t: 'move', side: 'blue', n: 3, mv: '0b-3>2' }); await sleep(40);
  check('번호가 틀리면 거절', b.all('move').length === 1);
  b.send({ t: 'move', side: 'blue', n: 2, mv: '0b-2<1#', bd: 4 }); await sleep(60);
  check('상대 수', a.last('move').side === 'blue' && a.last('move').bd === 4 && s.all('move').length === 2);
  // 늦게 들어온 관전자는 수 목록을 받음
  const l = await client(port, 'Late'); l.send({ t: 'join', code, name: 'Late' }); await sleep(80);
  check('늦은 입장은 진행 중인 판을 받음', l.room.playing && l.room.game.moves.length === 2 && l.room.game.moves[1].bd === 4, l.room.game);
  // 이모지 / 핑
  s.send({ t: 'emoji', e: 'heart' }); await sleep(40);
  check('이모지', a.last('emoji') && a.last('emoji').e === 'heart' && a.last('emoji').from === s.id);
  s.send({ t: 'emoji', e: 'nope' }); await sleep(900);
  check('모르는 이모지는 무시', a.all('emoji').length === 1);
  s.send({ t: 'ping', cell: 7, k: 'here' }); await sleep(40);
  check('핑 허용 안 함(관중)', a.all('ping').length === 0 && s.last('err'));
  b.send({ t: 'ping', cell: 7, k: 'here' }); await sleep(40);
  check('대전자 핑', a.all('ping').length === 1 && a.last('ping').cell === 7 && a.last('ping').k === 'here');
  // 꽃 피우기 알림, 끝
  b.send({ t: 'bloom', side: 'blue', d: 4 }); await sleep(40);
  check('꽃 피우기 전달', a.last('bloom') && a.last('bloom').d === 4);
  b.send({ t: 'end' }); await sleep(60);
  check('끝', !a.room.playing && a.last('ended') && !s.room.playing);
  // 대전자가 나가면 판이 끝남
  a.send({ t: 'seat', side: 'red' }); b.send({ t: 'seat', side: 'blue' }); await sleep(60);
  check('다시 앉기', a.room.seats.red.k === 'p' && a.room.seats.blue.k === 'p', a.room.seats);
  a.send({ t: 'start', next: 'blue', n: 5 }); await sleep(60);
  check('시작 기보 뒤 차례', a.last('start').next === 'blue' && a.last('start').n === 5, a.last('start'));
  b.send({ t: 'leave' }); await sleep(120);
  check('대전자가 나가면 끝', !a.room.playing && a.last('ended').reason === 'left' && a.last('ended').side === 'blue');
  // ---- 채팅·공개 화원
  {
    const h = await client(port, 'H'), g2 = await client(port, 'G'), v = await client(port, 'V');
    h.send({ t: 'create', name: '방장' }); await sleep(60);
    g2.send({ t: 'join', code: h.room.code, name: '손님' }); await sleep(60);
    v.send({ t: 'list' }); await sleep(60);
    check('비공개 방은 목록에 없음', v.last('list') && !v.last('list').rooms.some(r => r.code === h.room.code), v.last('list'));
    h.send({ t: 'settings', settings: { public: true } }); await sleep(60);
    v.send({ t: 'list' }); await sleep(60);
    const row = v.last('list').rooms.find(r => r.code === h.room.code);
    check('공개 방이 목록에 나옴', row && row.host === '방장' && row.n === 2 && row.open === 2, v.last('list'));
    h.send({ t: 'settings', settings: { title: '  아침  꽃밭\n' + 'ㄱ'.repeat(30) } }); await sleep(40);
    check('방 이름은 정리되고 20글자까지', h.room.settings.title === ('아침 꽃밭' + 'ㄱ'.repeat(30)).slice(0, 20), h.room.settings.title);
    g2.send({ t: 'settings', settings: { title: '남의방' } }); await sleep(40);
    check('방장이 아니면 방 이름 변경 불가', h.room.settings.title.startsWith('아침'));
    v.send({ t: 'list' }); await sleep(60);
    check('목록에 방 이름이 나옴', v.last('list').rooms.find(r => r.code === h.room.code).title.startsWith('아침'));
    g2.send({ t: 'settings', settings: { public: false } }); await sleep(40);
    check('방장이 아니면 공개 설정 불가', h.room.settings.public === true);
    g2.send({ t: 'chat', text: '  안녕하세요\u0007  ' }); await sleep(60);
    check('채팅 전달', h.last('chat') && h.last('chat').line.text === '안녕하세요' && h.last('chat').line.name === '손님', h.last('chat'));
    check('보낸 사람에게도 전달', g2.last('chat'));
    g2.send({ t: 'chat', text: '   ' }); await sleep(40);
    check('빈 채팅 무시', h.all('chat').length === 1);
    g2.send({ t: 'chat', text: 'x'.repeat(500) }); await sleep(40);
    check('길이 제한', Array.from(h.last('chat').line.text).length === 200);
    for (let i = 0; i < 8; i++) g2.send({ t: 'chat', text: 'spam' + i }); await sleep(100);
    check('도배 제한', h.all('chat').length <= 6 && g2.last('err'), h.all('chat').length);
    v.send({ t: 'join', code: h.room.code, name: '뒤늦게' }); await sleep(80);
    check('늦게 들어와도 최근 채팅을 받음', v.room.chat.length >= 2 && v.room.chat[0].text === '안녕하세요', v.room.chat);
    for (const cl of [h, g2, v]) cl.ws.close();
    await sleep(60);
  }
  // ---- 연결이 끊겨도 이어가기
  {
    const p = await client(port, 'P'), q = await client(port, 'Q');
    p.send({ t: 'create', name: '철수' }); await sleep(60);
    const rc = p.room.code;
    q.send({ t: 'join', code: rc, name: '영희' }); await sleep(60);
    p.send({ t: 'seat', side: 'red' }); q.send({ t: 'seat', side: 'blue' }); await sleep(60);
    p.send({ t: 'start', next: 'red', n: 1 }); await sleep(60);
    p.send({ t: 'move', side: 'red', n: 1, mv: '1a-3' }); await sleep(40);
    q.ws.close(); await sleep(120);
    check('끊겨도 판이 이어짐', p.room.playing && p.room.members.length === 2 && p.room.members.find(m => m.name === '영희').away === true, p.room);
    check('자리 유지', p.room.seats.blue && p.room.seats.blue.k === 'p');
    // 다른 기기(새 연결)에서 같은 이름(대소문자·기기 무관)으로 들어옴
    const q2 = await client(port, 'Q2');
    q2.send({ t: 'join', code: rc, name: ' 영희 ' }); await sleep(80);
    check('같은 이름으로 이어받음', q2.last('resumed') && q2.room && q2.id === p.room.seats.blue.id, q2.room);
    check('판 상태 전달', q2.room.playing && q2.room.game.moves.length === 1 && q2.room.game.n === 2, q2.room.game);
    check('away 해제', !p.room.members.find(m => m.name === '영희').away);
    q2.send({ t: 'move', side: 'blue', n: 2, mv: '2a-3' }); await sleep(50);
    check('이어받은 뒤에도 수 전달', p.last('move') && p.last('move').n === 2);
    // 접속 중인 같은 이름은 거절 (토큰이 없으면)
    const q3 = await client(port, 'Q3');
    q3.send({ t: 'join', code: rc, name: '영희' }); await sleep(80);
    check('접속 중인 같은 이름은 거절', q3.last('err') && q3.last('err').code === 'dupname', q3.got);
    // 같은 토큰이면 연결이 남아 있어도 이어받음 (새로고침·재연결)
    q2.ws.close(); await sleep(80);
    const TK = 'abcdefghijklmnop1234';
    q2.send = () => {};
    const q4 = await client(port, 'Q4');
    q4.send({ t: 'join', code: rc, name: '영희', tok: TK }); await sleep(80);      // 이름으로 이어받으며 토큰 등록
    check('토큰 등록하며 이어받음', q4.last('resumed') && q4.room.playing, q4.got);
    const q5 = await client(port, 'Q5');
    q5.send({ t: 'join', code: rc, name: '아무이름', tok: TK }); await sleep(80);  // 같은 토큰: 이름이 달라도 같은 사람
    check('토큰이 같으면 이름이 달라도 이어받음', q5.last('resumed') && q4.last('replaced') && q5.id === q4.id, q5.got);
    q4.ws.close(); q3.ws.close(); await sleep(60);
    q3.ws = q5.ws;
    // 유예 시간이 지나면 내보냄
    q3.ws.close(); await sleep(2600);
    check('유예 뒤 정리', !p.room.members.some(m => m.name === '영희') && !p.room.playing && p.last('ended').reason === 'left');
    check('자리 비움', !p.room.seats.blue);
    p.send({ t: 'leave' }); await sleep(60);
    for (const cl of [p, q, q2, q3]) cl.ws.close();
    await sleep(60);
  }
  // 방장이 나가면 넘김
  a.send({ t: 'leave' }); await sleep(80);
  check('방장 넘김', s.room.host === Math.min(...s.room.members.map(m => m.id)) && s.room.members.length === 2, s.room);
  // 이름 정리 / 방 정리
  const n = await client(port, 'N'); n.send({ t: 'create', name: '   \u0007  ' }); await sleep(60);
  check('빈 이름은 기본값', n.room.members[0].name === '정원사');
  const n2 = await client(port, 'N2'); n2.send({ t: 'create', name: '열두글자를넘기는아주긴이름입니다' }); await sleep(60);
  check('이름 길이 제한', Array.from(n2.room.members[0].name).length === 12);
  for (const cl of [s, l, n, n2, a, x]) cl.ws.close();
  await sleep(2600);   // 유예 시간(시험에서는 2초)이 지나야 비워짐
  check('빈 방 정리', rooms.size === 0, rooms.size);
  wss.close(); server.close();
  console.log(fails === 0 ? '서버 시험: 모두 통과' : '서버 시험 실패 ' + fails);
  process.exit(fails ? 1 : 0);
})();
