# 안드로이드용 APK 만들기 (테스트용 / 휴대폰에 직접 설치). python tools/build_android.py  [--simple] [--package com.xxx.yyy]
#   결과: dist/android/Mazupium.apk   (앱 이름 "마주피움", 아이콘 assets/title/icon.png)
#
#  1) game.love 를 새로 묶음 (build_win.py 와 같은 파일 목록)
#  2) 공식 LÖVE 11.5 안드로이드 APK, apktool, uber-apk-signer(zipalign+서명 포함) 를 tools/android_cache/ 에 받음 (처음 한 번)
#  3) APK 를 풀어서 앱 이름·아이콘을 바꾸고 assets/game.love 를 넣은 뒤 다시 묶음
#  4) 정렬(zipalign) + 디버그 키로 서명 → dist/android/Mazupium.apk
#
#  필요한 것: Python 3 + Pillow(pip install pillow), Java 8 이상 (Android Studio 가 있으면 그 안의 jbr 을 자동으로 찾음)
#  --simple : 이름·아이콘은 그대로(LÖVE) 두고 game.love 만 넣어 서명. 풀기/다시 묶기(apktool)가 실패할 때의 대비책
#  --package: 앱 고유 이름(applicationId). 기본은 LÖVE 그대로(org.love2d.android). 진짜 LÖVE 앱과 함께 깔고 싶을 때만 바꿈
#  서명은 uber-apk-signer 에 들어 있는 디버그 키입니다. 같은 키로 계속 서명되므로 새 APK 를 위에 덮어 설치할 수 있어요.
#  Google Play 에 올릴 때는 이 방식이 아니라 별도의 릴리스 키와 소스 빌드(love-android)가 필요합니다.
import os, sys, re, shutil, zipfile, subprocess, urllib.request, argparse, glob

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
CACHE = os.path.join(ROOT, 'tools', 'android_cache')
OUT = os.path.join(ROOT, 'dist', 'android')
APP_NAME = '마주피움'
ICON_SRC = os.path.join(ROOT, 'assets', 'title', 'icon.png')       # 36x36 도트. 정수 배로만 키움 (번지지 않게)
BG_COLOR = (58, 99, 201, 255)                                       # 적응형 아이콘 배경색 (타이틀 하늘색)
URLS = {
    'love.apk': 'https://github.com/love2d/love/releases/download/11.5/love-11.5-android.apk',
    'apktool.jar': 'https://github.com/iBotPeaches/Apktool/releases/download/v2.9.3/apktool_2.9.3.jar',
    'uber.jar': 'https://github.com/patrickfav/uber-apk-signer/releases/download/v1.3.0/uber-apk-signer-1.3.0.jar',
}

# 밀도별 (폴더 접미사, 배율 d)
DENS = [('mdpi', 1.0), ('hdpi', 1.5), ('xhdpi', 2.0), ('xxhdpi', 3.0), ('xxxhdpi', 4.0)]


# ------------------------------------------------------------------ 아이콘
def _center(canvas_size, art):
    from PIL import Image
    c = Image.new('RGBA', (canvas_size, canvas_size), (0, 0, 0, 0))
    c.paste(art, ((canvas_size - art.size[0]) // 2, (canvas_size - art.size[1]) // 2), art)
    return c


def gen_icons(res_dir, src=ICON_SRC):
    """res_dir/mipmap-*/mazupium_icon.png (옛 폰), mazupium_fg.png (적응형 앞면), mazupium_bg.png (뒷면) + anydpi-v26 xml"""
    from PIL import Image
    base = Image.open(src).convert('RGBA')
    w = base.size[0]
    made = []
    for name, d in DENS:
        folder = os.path.join(res_dir, 'mipmap-' + name)
        os.makedirs(folder, exist_ok=True)
        # 옛 아이콘: 48dp 칸, 그림은 정수 배 (칸 안에 들어가는 가장 큰 배율)
        size = int(round(48 * d))
        k = max(1, size // w)
        _center(size, base.resize((w * k, w * k), Image.NEAREST)).save(os.path.join(folder, 'mazupium_icon.png'))
        # 적응형 앞면: 108dp 칸, 그림은 약 61dp 를 목표로 가장 가까운 정수 배 (가운데 66dp 안쪽만 보임)
        csize = int(round(108 * d))
        k2 = max(1, int(round(61 * d / w)))
        _center(csize, base.resize((w * k2, w * k2), Image.NEAREST)).save(os.path.join(folder, 'mazupium_fg.png'))
        Image.new('RGBA', (csize, csize), BG_COLOR).save(os.path.join(folder, 'mazupium_bg.png'))
        made.append((name, size, k, csize, k2))
    any26 = os.path.join(res_dir, 'mipmap-anydpi-v26')
    os.makedirs(any26, exist_ok=True)
    with open(os.path.join(any26, 'mazupium_icon.xml'), 'w', encoding='utf-8') as f:
        f.write('<?xml version="1.0" encoding="utf-8"?>\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
                '    <background android:drawable="@mipmap/mazupium_bg"/>\n    <foreground android:drawable="@mipmap/mazupium_fg"/>\n</adaptive-icon>\n')
    return made


# ------------------------------------------------------------------ 매니페스트·문자열
def patch_manifest(text, package=None):
    """android:icon / roundIcon 을 새 아이콘으로, android:label 을 앱 이름으로. 없으면 <application> 에 추가."""
    text = re.sub(r'android:icon="[^"]*"', 'android:icon="@mipmap/mazupium_icon"', text)
    text = re.sub(r'android:roundIcon="[^"]*"', 'android:roundIcon="@mipmap/mazupium_icon"', text)
    text = re.sub(r'android:label="[^"]*"', 'android:label="%s"' % APP_NAME, text)
    m = re.search(r'<application\b[^>]*>', text)
    if m:
        tag = m.group(0)
        add = ''
        if 'android:icon=' not in tag: add += ' android:icon="@mipmap/mazupium_icon"'
        if 'android:roundIcon=' not in tag: add += ' android:roundIcon="@mipmap/mazupium_icon"'
        if 'android:label=' not in tag: add += ' android:label="%s"' % APP_NAME
        if add: text = text.replace(tag, tag[:-1] + add + '>', 1)
    if package:
        text = re.sub(r'(<manifest\b[^>]*?\bpackage=")[^"]*(")', r'\g<1>%s\g<2>' % package, text, count=1)
    return text


def patch_strings(dec):
    n = 0
    for p in glob.glob(os.path.join(dec, 'res', 'values*', '*.xml')):
        t = open(p, encoding='utf-8').read()
        t2 = re.sub(r'(<string\s+name="app_name"[^>]*>)[^<]*(</string>)', r'\g<1>%s\g<2>' % APP_NAME, t)
        if t2 != t:
            open(p, 'w', encoding='utf-8').write(t2); n += 1
    return n


# ------------------------------------------------------------------ 도구
def find_java():
    cands = []
    if os.environ.get('JAVA_HOME'): cands.append(os.path.join(os.environ['JAVA_HOME'], 'bin', 'java'))
    w = shutil.which('java')
    if w: cands.append(w)
    for base in (r'C:\Program Files\Android\Android Studio\jbr', r'C:\Program Files\Android\Android Studio\jre',
                 os.path.expanduser(r'~\AppData\Local\Programs\Android Studio\jbr')):
        cands.append(os.path.join(base, 'bin', 'java.exe'))
    for c in cands:
        if c and (os.path.exists(c) or os.path.exists(c + '.exe')): return c
    sys.exit('Java 를 찾지 못했어요. JDK(또는 Android Studio)를 설치하거나 JAVA_HOME 을 지정해 주세요.')


def fetch():
    os.makedirs(CACHE, exist_ok=True)
    for name, url in URLS.items():
        p = os.path.join(CACHE, name)
        if os.path.exists(p) and os.path.getsize(p) > 100000: continue
        print('받는 중:', url)
        urllib.request.urlretrieve(url, p)
        print('  ->', name, os.path.getsize(p), 'bytes')


def build_love():
    os.makedirs(OUT, exist_ok=True)
    lp = os.path.join(OUT, 'game.love')
    with zipfile.ZipFile(lp, 'w', zipfile.ZIP_DEFLATED) as z:
        for f in ('main.lua', 'conf.lua', 'config/default.json'): z.write(os.path.join(ROOT, f), f)
        for top in ('src', 'font', 'assets'):
            for d, _, fs in os.walk(os.path.join(ROOT, top)):
                if '_old' in d: continue
                for f in fs:
                    if top == 'assets' and not f.endswith('.png'): continue
                    p = os.path.join(d, f); z.write(p, os.path.relpath(p, ROOT).replace(os.sep, '/'))
    return lp


def run(cmd):
    print('>', ' '.join('"%s"' % c if ' ' in c else c for c in cmd))
    r = subprocess.run(cmd)
    if r.returncode != 0: sys.exit('실패 (코드 %d)' % r.returncode)


def sign(java, unsigned, final):
    run([java, '-jar', os.path.join(CACHE, 'uber.jar'), '--allowResign', '-a', unsigned])      # 결과: <이름>-aligned-debugSigned.apk (같은 폴더)
    outs = glob.glob(os.path.join(os.path.dirname(unsigned), '*-aligned-debugSigned.apk'))
    if not outs: sys.exit('서명된 APK 를 찾지 못했어요. 위 도구 출력과 %s 폴더를 확인해 주세요.' % os.path.dirname(unsigned))
    shutil.move(outs[0], final)


def simple(java, lp):
    src = os.path.join(CACHE, 'love.apk')
    un = os.path.join(OUT, 'tmp_unsigned.apk')
    with zipfile.ZipFile(src) as zi, zipfile.ZipFile(un, 'w') as zo:
        for it in zi.infolist():
            n = it.filename
            if n.startswith('META-INF/') and n.endswith(('.MF', '.SF', '.RSA', '.DSA', '.EC')): continue
            zo.writestr(it, zi.read(n), compress_type=it.compress_type)
        i = zipfile.ZipInfo('assets/game.love'); i.compress_type = zipfile.ZIP_STORED
        zo.writestr(i, open(lp, 'rb').read())
    return un


def full(java, lp, package):
    dec = os.path.join(OUT, 'tmp_dec')
    if os.path.isdir(dec): shutil.rmtree(dec)
    run([java, '-jar', os.path.join(CACHE, 'apktool.jar'), 'd', '-f', '-s', '-o', dec, os.path.join(CACHE, 'love.apk')])
    mp = os.path.join(dec, 'AndroidManifest.xml')
    t = open(mp, encoding='utf-8').read()
    open(mp, 'w', encoding='utf-8').write(patch_manifest(t, package))
    print('app_name 문자열 고친 파일 수:', patch_strings(dec))
    for r in gen_icons(os.path.join(dec, 'res')): print('아이콘', r)
    os.makedirs(os.path.join(dec, 'assets'), exist_ok=True)
    shutil.copy(lp, os.path.join(dec, 'assets', 'game.love'))
    un = os.path.join(OUT, 'tmp_unsigned.apk')
    run([java, '-jar', os.path.join(CACHE, 'apktool.jar'), 'b', '--use-aapt2', '-o', un, dec])
    shutil.rmtree(dec, ignore_errors=True)
    return un


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--simple', action='store_true')
    ap.add_argument('--package')
    a = ap.parse_args()
    java = find_java()
    print('Java:', java)
    fetch()
    lp = build_love()
    un = simple(java, lp) if a.simple else full(java, lp, a.package)
    final = os.path.join(OUT, 'Mazupium.apk')
    if os.path.exists(final): os.remove(final)
    sign(java, un, final)
    for f in glob.glob(os.path.join(OUT, 'tmp_*')): os.remove(f) if os.path.isfile(f) else shutil.rmtree(f, ignore_errors=True)
    print('완료:', final, os.path.getsize(final), 'bytes')
    print('휴대폰으로 옮겨 설치하세요. (출처를 알 수 없는 앱 설치 허용 필요)')


if __name__ == '__main__':
    main()
