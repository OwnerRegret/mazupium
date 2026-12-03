// 마주피움 웹판 다리: LÖVE(Lua) 와 브라우저(WebSocket·클립보드·입력창) 사이를 이어 줍니다.
//   Lua → JS : print("\x01NET " + JSON)     (Module.print 가 가로챔)
//   JS → Lua : 가상 저장 폴더의 net/in_번호.txt 파일에 JSON 을 써 둠 (Lua 가 매 프레임 읽고 지움)
(function () {
  var SAVE = '/home/web_user/love/mazupium/net';
  var seq = 0;
  var ws = null;
  var enc = new TextEncoder();

  function ensureDir() {
    try { Module.FS_createPath('/home/web_user/love/mazupium', 'net', true, true); } catch (e) {}
  }
  function toLua(obj) {
    ensureDir();
    var name = 'in_' + String(++seq).padStart(8, '0') + '.txt';
    try { Module.FS_createDataFile(SAVE, name, enc.encode(JSON.stringify(obj)), true, true, true); }
    catch (e) { console.error('toLua 실패', e); }
  }

  // ---- 안내 문구(DOM): 전체화면 안에서도 보이도록 문서 맨 위에 둠
  function domToast(msg) {
    var d = document.createElement('div');
    d.style.cssText = 'position:fixed;left:50%;bottom:14%;transform:translateX(-50%);max-width:88vw;background:rgba(20,32,26,.94);color:#f3f0dc;padding:12px 16px;border-radius:8px;font:15px/1.4 sans-serif;z-index:30;text-align:center';
    d.textContent = msg; document.body.appendChild(d);
    setTimeout(function () { d.remove(); }, 4200);
  }
  // ---- 전체화면: 캔버스가 아니라 문서 전체를 전체화면으로 (그래야 입력창 같은 겹침이 전체화면에서도 보임)
  function toggleFullscreen() {
    var d = document, el = d.documentElement;
    if (d.fullscreenElement || d.webkitFullscreenElement) { (d.exitFullscreen || d.webkitExitFullscreen).call(d); return; }
    var rq = el.requestFullscreen || el.webkitRequestFullscreen;
    if (!rq) { domToast('이 브라우저는 전체화면을 지원하지 않아요. 아이폰은 공유 → 홈 화면에 추가로 열면 주소창 없이 쓸 수 있어요.'); return; }
    try {
      var p = rq.call(el, { navigationUI: 'hide' });
      if (p && p.catch) p.catch(function (e) { domToast('전체화면을 켜지 못했어요: ' + (e && e.message || e)); });
    } catch (e) { domToast('전체화면을 켜지 못했어요.'); }
  }
  // ---- 게임 종료: 브라우저는 스스로 연 탭만 닫을 수 있어서, 안 닫히면 종료 화면을 보여 줌
  function quitGame() {
    try { if (ws) ws.close(); } catch (e) {}
    try { if (Module.pauseMainLoop) Module.pauseMainLoop(); } catch (e) {}
    try { if (document.fullscreenElement) document.exitFullscreen(); } catch (e) {}
    try { window.close(); } catch (e) {}
    setTimeout(function () {
      document.body.innerHTML = '<div style="position:fixed;inset:0;background:#14201a;color:#f3f0dc;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:18px;font:18px sans-serif;text-align:center;padding:24px">' +
        '<div>게임을 종료했어요.<br>이 탭은 닫으셔도 됩니다.</div>' +
        '<button onclick="location.reload()" style="font-size:17px;padding:10px 24px;background:#5aa05a;color:#fff;border:0;border-radius:6px">다시 시작</button></div>';
    }, 200);
  }

  // ---- 게임 안 입력칸: 화면에 그려진 입력칸을 누르면(그 터치 안에서) 보이지 않는 입력창에 초점을 줘서 키보드를 띄움
  //   키 입력이 게임(SDL)에 새지 않도록 보이지 않는 iframe 안에 입력창을 둠. 글자는 입력될 때마다 Lua 로 보내고 Lua 가 그림.
  var tf = { frame: null, input: null, fields: [], id: null, typing: false };
  function ensureTf() {
    if (tf.frame) return;
    var f = document.createElement('iframe');
    f.style.cssText = 'position:fixed;left:0;top:0;width:40px;height:24px;border:0;opacity:0.02;z-index:2;pointer-events:none';
    f.srcdoc = '<html><body style="margin:0"><input id="t" style="width:36px;height:20px;font-size:16px;border:0;padding:0" autocomplete="off" autocapitalize="off" spellcheck="false" enterkeyhint="send"><script>' +
      'var t=document.getElementById("t");function m(k){parent.postMessage({mazuTf:1,k:k,text:t.value},"*")}' +
      't.addEventListener("input",function(){m("input")});' +
      't.addEventListener("keydown",function(e){if(e.key==="Enter"){e.preventDefault();m("enter")}else if(e.key==="Escape"){e.preventDefault();m("esc")}});' +
      't.addEventListener("blur",function(){m("blur")});<\/script></body></html>';
    document.body.appendChild(f); tf.frame = f;
  }
  function tfInput() { try { return tf.frame.contentWindow.document.getElementById('t'); } catch (e) { return null; } }
  function tfFocus(fld) {
    ensureTf();
    var i = tfInput();
    if (!i) { setTimeout(function () { tfFocus(fld); }, 80); return; }     // iframe 이 아직 안 열림
    tf.id = fld.id; tf.typing = true;
    i.maxLength = fld.max || 200; i.value = fld.value || '';
    i.setAttribute('placeholder', fld.hint || '');
    i.focus(); try { i.setSelectionRange(i.value.length, i.value.length); } catch (e) {}
    toLua({ t: 'tffocus', id: fld.id });
  }
  window.addEventListener('message', function (e) {
    var d = e.data;
    if (!d || !d.mazuTf) return;
    if (d.k === 'blur') { if (tf.typing) { tf.typing = false; toLua({ t: 'tfend', id: tf.id, text: d.text, enter: false, blur: true }); setTimeout(function () { fit(); }, 120); } }
    else if (d.k === 'input') toLua({ t: 'tf', id: tf.id, text: d.text });
    else if (d.k === 'enter') toLua({ t: 'tfend', id: tf.id, text: d.text, enter: true });
    else if (d.k === 'esc') { var i = tfInput(); if (i) i.blur(); }
  });
  // 화면 터치/클릭 위치가 등록된 입력칸 안이면 그 자리에서 초점 (Lua 가 칸 위치를 게임 픽셀 좌표로 알려 줌)
  function onTap(e) {
    var cv = document.getElementById('canvas'); if (!cv) return;
    var r = cv.getBoundingClientRect();
    var gx = (e.clientX - r.left) / r.width * cv.width, gy = (e.clientY - r.top) / r.height * cv.height;
    for (var k = tf.fields.length - 1; k >= 0; k--) {
      var f = tf.fields[k];
      if (gx >= f.x && gx <= f.x + f.w && gy >= f.y && gy <= f.y + f.h) { tfFocus(f); return; }
    }
    // 입력칸 밖을 눌렀음: 폰 브라우저는 입력창에서 초점이 저절로 안 빠져서 키보드가 그대로 남으므로 직접 내림
    if (tf.typing) { var i = tfInput(); if (i) i.blur(); }
  }
  document.addEventListener('pointerup', onTap, true);

  // ---- 입력 창(iframe): 한글 입력·붙여넣기를 브라우저가 직접 처리하도록. 게임 키 입력과 섞이지 않게 iframe 으로 격리
  var promptBox = null;
  function closePrompt() { if (promptBox) { promptBox.remove(); promptBox = null; } window.focus(); }
  function openPrompt(id, title, value, multi, hint) {
    closePrompt();
    var wrap = document.createElement('div');
    wrap.style.cssText = 'position:fixed;inset:0;background:rgba(0,0,0,.55);z-index:10;display:flex;align-items:center;justify-content:center';
    var f = document.createElement('iframe');
    f.style.cssText = 'border:0;width:min(560px,94vw);height:' + (multi ? 'min(460px,86vh)' : '200px') + ';border-radius:10px;background:#2b3a2e';
    var esc = function (s) { return String(s == null ? '' : s).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); };
    f.srcdoc = '<html><body style="margin:0;font-family:sans-serif;background:#2b3a2e;color:#f3f0dc;display:flex;flex-direction:column;height:100vh;box-sizing:border-box;padding:18px">' +
      '<div style="font-size:18px;margin-bottom:8px">' + esc(title) + '</div>' +
      (multi ? '<textarea id="t" style="flex:1;font-size:15px;padding:8px;border-radius:6px;border:2px solid #7cb774;background:#14201a;color:#fff" placeholder="' + esc(hint) + '">' + esc(value) + '</textarea>'
             : '<input id="t" style="font-size:18px;padding:8px;border-radius:6px;border:2px solid #7cb774;background:#14201a;color:#fff" placeholder="' + esc(hint) + '" value="' + esc(value) + '">') +
      '<div style="margin-top:12px;display:flex;gap:10px;justify-content:flex-end">' +
      '<button id="c" style="font-size:16px;padding:8px 18px">취소</button><button id="o" style="font-size:16px;padding:8px 22px;background:#5aa05a;color:#fff;border:0;border-radius:4px">확인</button></div>' +
      '<script>var t=document.getElementById("t");t.focus();t.select&&t.select();' +
      'function done(v){parent.postMessage({mazu:1,id:' + JSON.stringify(id) + ',text:v},"*")}' +
      'document.getElementById("o").onclick=function(){done(t.value)};document.getElementById("c").onclick=function(){done(null)};' +
      't.addEventListener("keydown",function(e){if(e.key==="Escape")done(null);else if(e.key==="Enter"&&(' + (multi ? 'e.ctrlKey||e.metaKey' : 'true') + '))done(t.value)});<\/script></body></html>';
    wrap.appendChild(f); document.body.appendChild(wrap); promptBox = wrap;
    setTimeout(function () { try { f.contentWindow.document.getElementById('t').focus(); } catch (e) {} }, 60);
  }
  window.addEventListener('message', function (e) {
    var d = e.data;
    if (d && d.mazu) { closePrompt(); toLua({ t: 'prompt', id: d.id, text: d.text }); }
  });

  // ---- 클립보드
  var lastPaste = 0;
  function pasteText(t) {
    if (Date.now() - lastPaste < 400) return;
    lastPaste = Date.now(); toLua({ t: 'paste', text: t });
  }
  document.addEventListener('paste', function (e) {
    if (promptBox) return;
    var t = e.clipboardData && e.clipboardData.getData('text');
    if (t) { e.preventDefault(); pasteText(t); }
  });
  window.addEventListener('keydown', function (e) {       // SDL 이 Ctrl+V 의 paste 이벤트를 막는 경우를 대비
    if (promptBox) return;
    if ((e.ctrlKey || e.metaKey) && (e.key === 'v' || e.key === 'V') && navigator.clipboard && navigator.clipboard.readText) {
      navigator.clipboard.readText().then(function (t) { if (t) pasteText(t); }).catch(function () {
        setTimeout(function () { if (Date.now() - lastPaste > 400) openPrompt('paste', '붙여넣기', '', true, 'Ctrl+V 로 붙여넣고 [확인]'); }, 150);
      });
    }
  }, true);
  function copyText(t) {
    function fallback() {
      var a = document.createElement('textarea'); a.value = t; a.style.cssText = 'position:fixed;opacity:0';
      document.body.appendChild(a); a.select(); try { document.execCommand('copy'); } catch (e) {} a.remove(); window.focus();
    }
    if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(t).catch(fallback); else fallback();
  }

  // ---- WebSocket
  var lastMsgAt = 0;
  // 폰에서 화면을 껐다 켜면 연결이 조용히 죽어 있을 수 있음: 돌아왔을 때 한 번 찔러 보고, 답이 없으면 닫아서 게임이 다시 연결하게 함
  document.addEventListener('visibilitychange', function () {
    if (document.visibilityState !== 'visible' || !ws || ws.readyState !== 1) return;
    var t0 = Date.now(), mine = ws;
    try { ws.send(JSON.stringify({ t: 'hb' })); } catch (e) {}
    setTimeout(function () { if (ws === mine && lastMsgAt < t0) { try { mine.close(); } catch (e) {} } }, 3000);
  });
  // 이 브라우저 탭의 식별 토큰 (sessionStorage: 새로고침해도 유지, 탭을 닫으면 사라짐). 서버가 이걸로 같은 탭의 재연결을 알아봄
  function myToken() {
    try {
      var t = sessionStorage.getItem('mazupium_tok');
      if (!t) {
        var a = new Uint8Array(18); (window.crypto || window.msCrypto).getRandomValues(a);
        t = Array.prototype.map.call(a, function (b) { return 'abcdefghijklmnopqrstuvwxyz0123456789'[b % 36]; }).join('');
        sessionStorage.setItem('mazupium_tok', t);
      }
      return t;
    } catch (e) { return ''; }
  }
  function store(k, v) { try { if (v == null) localStorage.removeItem('mazupium_' + k); else localStorage.setItem('mazupium_' + k, v); } catch (e) {} }
  function load(k) { try { return localStorage.getItem('mazupium_' + k) || ''; } catch (e) { return ''; } }
  function connect(url) {
    try { if (ws) ws.close(); } catch (e) {}
    try { ws = new WebSocket(url); } catch (e) { toLua({ t: 'ws_err', why: String(e) }); return; }
    var mine = ws;
    ws.onopen = function () { toLua({ t: 'ws_open' }); };
    ws.onmessage = function (e) { lastMsgAt = Date.now(); try { toLua({ t: 'ws_msg', m: JSON.parse(e.data) }); } catch (x) {} };
    ws.onclose = function (e) { if (ws === mine) { ws = null; toLua({ t: 'ws_close', code: e.code }); } };
    ws.onerror = function () { toLua({ t: 'ws_err' }); };
  }

  // ---- 화면 크기: 장치 픽셀 기준으로 캔버스 크기를 정하고, 정수배로만 키워 도트·글자가 선명하게
  //   (960x540 이상이 되는 가장 큰 정수 k 로 나눈 크기를 게임에 알림. CSS 크기 = 게임 크기 × k ÷ devicePixelRatio)
  var luaReady = false, lastSize = null;
  function fit(quiet) {
    var dpr = window.devicePixelRatio || 1;
    var dw = Math.floor(window.innerWidth * dpr), dh = Math.floor(window.innerHeight * dpr);
    // 터치 기기(폰·태블릿)는 더 작은 기준(640x360)으로 확대해서 글자와 단추가 손가락 크기에 가깝게 나옴
    var touch = !!(window.matchMedia && window.matchMedia('(pointer: coarse)').matches);
    var portrait = touch && dh > dw;
    var baseW = touch ? (portrait ? 360 : 640) : 960, baseH = touch ? (portrait ? 560 : 360) : 540;
    var k = Math.max(1, Math.floor(Math.min(dw / baseW, dh / baseH)));
    var bw = Math.floor(dw / k), bh = Math.floor(dh / k);
    var c = document.getElementById('canvas');
    if (c) {
      // 게임 안의 그림 크기는 bw×bh (Lua 가 updateMode 로 맞춤). 화면에는 정수 k 배 ÷ dpr 로 키워 보여 줌.
      // (SDL 이 캔버스 CSS 크기를 건드릴 수 있어서, Lua 가 크기를 바꾼 뒤 'refit' 으로 한 번 더 적용)
      var sc = k / dpr;
      c.style.position = 'absolute';
      c.style.width = (bw * sc) + 'px'; c.style.height = (bh * sc) + 'px';
      c.style.left = Math.floor((window.innerWidth - bw * sc) / 2) + 'px';
      c.style.top = Math.floor((window.innerHeight - bh * sc) / 2) + 'px';
    }
    lastSize = { t: 'resize', w: bw, h: bh };
    if (luaReady && !quiet) toLua(lastSize);
  }
  window.addEventListener('resize', function () { if (tf.typing) return; fit(); });      // 글자 입력 중엔 키보드가 화면을 줄여도 배치를 그대로 둠
  document.addEventListener('fullscreenchange', function () { setTimeout(fit, 100); });
  document.addEventListener('webkitfullscreenchange', function () { setTimeout(fit, 100); });

  window.MazuBridge = {
    fit: fit,
    fromLua: function (c) {
      switch (c.c) {
        case 'init': toLua({ t: 'config', server: window.MAZUPIUM_SERVER || '', fullscreen: !!(document.fullscreenEnabled || document.webkitFullscreenEnabled), touch: !!(window.matchMedia && window.matchMedia('(pointer: coarse)').matches), saved: load('room'), tok: myToken() });
          luaReady = true; fit(); break;
        case 'connect': connect(c.url); break;
        case 'send': if (ws && ws.readyState === 1) ws.send(JSON.stringify(c.d)); break;
        case 'refit': fit(true); break;
        case 'store': store(c.k, c.v); break;
        case 'close': try { if (ws) ws.close(); } catch (e) {} break;
        case 'copy': copyText(c.text); break;
        case 'open': window.open(c.url, '_blank'); break;
        case 'prompt': openPrompt(c.id, c.title, c.value, c.multi, c.hint); break;
        case 'fullscreen': toggleFullscreen(); break;
        case 'quit': quitGame(); break;
        case 'tarm': tf.fields = c.fields || []; break;                     // 지금 화면에 보이는 입력칸 목록(게임 픽셀 좌표)
        case 'tset': if (tf.typing && tf.id === c.id) { var ti = tfInput(); if (ti && ti.value !== c.value) ti.value = c.value; } break;
        case 'tblur': { var tb = tfInput(); if (tb && tf.typing) tb.blur(); } break;
      }
    },
  };
})();
