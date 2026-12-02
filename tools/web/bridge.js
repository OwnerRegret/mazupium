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
  window.addEventListener('resize', function () { fit(); });
  document.addEventListener('fullscreenchange', function () { setTimeout(fit, 100); });

  window.MazuBridge = {
    fit: fit,
    fromLua: function (c) {
      switch (c.c) {
        case 'init': toLua({ t: 'config', server: window.MAZUPIUM_SERVER || '', fullscreen: !!(document.fullscreenEnabled), saved: load('room'), tok: myToken() });
          luaReady = true; fit(); break;
        case 'connect': connect(c.url); break;
        case 'send': if (ws && ws.readyState === 1) ws.send(JSON.stringify(c.d)); break;
        case 'refit': fit(true); break;
        case 'store': store(c.k, c.v); break;
        case 'close': try { if (ws) ws.close(); } catch (e) {} break;
        case 'copy': copyText(c.text); break;
        case 'open': window.open(c.url, '_blank'); break;
        case 'prompt': openPrompt(c.id, c.title, c.value, c.multi, c.hint); break;
        case 'fullscreen':
          var cv = document.getElementById('canvas');
          if (document.fullscreenElement) document.exitFullscreen(); else if (cv.requestFullscreen) cv.requestFullscreen();
          break;
      }
    },
  };
})();
