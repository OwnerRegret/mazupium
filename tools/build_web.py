# 웹판 만들기 (itch.io 에 올릴 수 있는 HTML5).  python3 tools/build_web.py  ->  dist/web/ , dist/Mazupium-web.zip
#  1) 게임 파일을 모아 web.love (conf 의 audio/sound 끄는 줄은 웹에서 멈춤이 나서 뺌)
#  2) love.js 11.4.1 (npm) 로 game.data/game.js/love.js/love.wasm 만들기  (처음 한 번만 tools/web_cache 에 npm 으로 설치)
#  3) tools/web/ 의 index 틀·bridge.js·server-config.js 를 합쳐 dist/web/ 에 놓고 zip (itch.io: "HTML" 로 올리고 "Play in browser" 체크)
#  4) docs/ 에도 같은 파일을 둠 (GitHub Pages: Settings > Pages > main / docs)
#  서버 주소는 dist/web/server-config.js 한 줄만 고치면 됩니다 (다시 빌드하지 않아도 됨).
import os, re, shutil, subprocess, sys, zipfile
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
DIST = os.path.join(ROOT, 'dist'); OUT = os.path.join(DIST, 'web'); TOOLS = os.path.join(ROOT, 'tools')
CACHE = os.path.join(TOOLS, 'web_cache'); SRC = os.path.join(TOOLS, 'web')
MEMORY = 134217728
os.makedirs(DIST, exist_ok=True)

def lovejs_cmd():
    exe = os.path.join(CACHE, 'node_modules', 'love.js', 'index.js')
    if not os.path.exists(exe):
        os.makedirs(CACHE, exist_ok=True)
        subprocess.check_call(['npm', 'install', '--prefix', CACHE, 'love.js@11.4.1'])
    return ['node', exe]

# 1) web.love
wl = os.path.join(DIST, 'web.love')
with zipfile.ZipFile(wl, 'w', zipfile.ZIP_DEFLATED) as z:
    conf = open(os.path.join(ROOT, 'conf.lua'), encoding='utf-8').read()
    conf = '\n'.join(l for l in conf.split('\n') if not re.search(r't\.modules\.(audio|sound)\s*=\s*false', l))
    conf = re.sub(r't\.window\.highdpi\s*=\s*true', 't.window.highdpi = false', conf)      # 웹: 배율은 CSS 가 맡음 (bridge.js fit)
    conf = re.sub(r't\.window\.resizable\s*=\s*true', 't.window.resizable = false', conf)    # 웹: SDL 이 캔버스 크기를 CSS 에 맞춰 바꾸지 않게
    conf = re.sub(r't\.window\.minwidth\s*=\s*\d+', 't.window.minwidth = 320', conf)       # 웹(폰): 작은 화면도 허용
    conf = re.sub(r't\.window\.minheight\s*=\s*\d+', 't.window.minheight = 240', conf)
    z.writestr('conf.lua', conf)
    for f in ('main.lua', 'config/default.json'): z.write(os.path.join(ROOT, f), f)
    for top in ('src', 'font', 'assets'):
        for d, _, fs in os.walk(os.path.join(ROOT, top)):
            if '_old' in d: continue
            for f in fs:
                if top == 'assets' and not f.endswith('.png'): continue
                p = os.path.join(d, f); z.write(p, os.path.relpath(p, ROOT).replace(os.sep, '/'))

# 2) love.js
tmp = os.path.join(DIST, '_web_tmp')
shutil.rmtree(tmp, ignore_errors=True)
subprocess.check_call(lovejs_cmd() + ['-c', '-m', str(MEMORY), '-t', 'Mazupium', wl, tmp])

# 3) 합치기
shutil.rmtree(OUT, ignore_errors=True); os.makedirs(OUT)
for f in ('game.data', 'game.js', 'love.js', 'love.wasm'): shutil.copy(os.path.join(tmp, f), OUT)
tpl = open(os.path.join(SRC, 'index.template.html'), encoding='utf-8').read().replace('__MEMORY__', str(MEMORY))
open(os.path.join(OUT, 'index.html'), 'w', encoding='utf-8').write(tpl)
for f in ('bridge.js', 'server-config.js'): shutil.copy(os.path.join(SRC, f), OUT)
# 캐시 우회: 배포할 때마다 주소 뒤에 빌드 번호를 붙여 폰이 옛 game.data/game.js 를 쓰지 않게 함
import time
stamp = str(int(time.time()))
gj = open(os.path.join(OUT, 'game.js'), encoding='utf-8').read().replace("REMOTE_PACKAGE_BASE = 'game.data'", "REMOTE_PACKAGE_BASE = 'game.data?v=" + stamp + "'")
open(os.path.join(OUT, 'game.js'), 'w', encoding='utf-8').write(gj)
ix = open(os.path.join(OUT, 'index.html'), encoding='utf-8').read()
for n in ('game.js', 'love.js', 'bridge.js', 'server-config.js'): ix = ix.replace('src="' + n + '"', 'src="' + n + '?v=' + stamp + '"')
open(os.path.join(OUT, 'index.html'), 'w', encoding='utf-8').write(ix)
shutil.rmtree(tmp, ignore_errors=True)
zp = os.path.join(DIST, 'Mazupium-web.zip')
with zipfile.ZipFile(zp, 'w', zipfile.ZIP_DEFLATED) as z:
    for f in os.listdir(OUT): z.write(os.path.join(OUT, f), f)
# GitHub Pages: 설정에서 Source 를 main / docs 로 두면 docs/ 가 그대로 웹 주소가 됨
PAGES = os.path.join(ROOT, 'docs')
shutil.rmtree(PAGES, ignore_errors=True); shutil.copytree(OUT, PAGES)
open(os.path.join(PAGES, '.nojekyll'), 'w').close()
print('ok', OUT, zp, round(os.path.getsize(zp) / 1e6, 1), 'MB')
