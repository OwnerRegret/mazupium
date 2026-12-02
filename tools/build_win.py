# 윈도우용 배포 파일 만들기 (LÖVE 없는 사람도 실행). python3 tools/build_win.py -> dist/Mazupium/, dist/Mazupium-win64.zip, dist/game.love
#  1) 게임 파일만 모아 game.love(zip)  2) LÖVE 11.5 win64 의 love.exe 뒤에 game.love 를 붙여 Mazupium.exe  3) dll 과 함께 압축
#  LÖVE 파일은 tools/love-11.5-win64/ 에 두거나, 없으면 github 공식 릴리스에서 받음
import os, shutil, zipfile, urllib.request, io
ROOT=os.path.abspath(os.path.join(os.path.dirname(__file__),'..')); DIST=os.path.join(ROOT,'dist')
LOVE=os.path.join(ROOT,'tools','love-11.5-win64')
if not os.path.isdir(LOVE):
    data=urllib.request.urlopen('https://github.com/love2d/love/releases/download/11.5/love-11.5-win64.zip').read()
    zipfile.ZipFile(io.BytesIO(data)).extractall(os.path.join(ROOT,'tools'))
os.makedirs(DIST,exist_ok=True)
lp=os.path.join(DIST,'game.love')
with zipfile.ZipFile(lp,'w',zipfile.ZIP_DEFLATED) as z:
    for f in ('main.lua','conf.lua','config/default.json'): z.write(os.path.join(ROOT,f),f)
    for top in ('src','font','assets'):
        for d,_,fs in os.walk(os.path.join(ROOT,top)):
            if '_old' in d: continue
            for f in fs:
                if top=='assets' and not f.endswith('.png'): continue
                p=os.path.join(d,f); z.write(p,os.path.relpath(p,ROOT).replace(os.sep,'/'))
out=os.path.join(DIST,'Mazupium'); os.makedirs(out,exist_ok=True)      # 있으면 덮어씀
with open(os.path.join(out,'Mazupium.exe'),'wb') as w:
    w.write(open(os.path.join(LOVE,'love.exe'),'rb').read()); w.write(open(lp,'rb').read())
for f in os.listdir(LOVE):
    if f.endswith('.dll') or f=='license.txt': shutil.copy(os.path.join(LOVE,f),out)
open(os.path.join(out,'읽어주세요.txt'),'w',encoding='utf-8').write('마주피움 (Mazupium)\n\nMazupium.exe 를 실행하세요. LÖVE를 따로 설치할 필요가 없습니다.\n같은 폴더의 .dll 파일들은 지우지 마세요.\n\n기록과 설정 저장 위치: %APPDATA%\\mazupium\n(예전 이름 flower_of_life_turn_puzzle 폴더의 기록은 처음 실행할 때 자동으로 옮겨 옵니다)\n\nThis game is made with LOVE (love2d.org). See license.txt.\n')
zp=os.path.join(DIST,'Mazupium-win64.zip')
with zipfile.ZipFile(zp,'w',zipfile.ZIP_DEFLATED) as z:
    for f in os.listdir(out): z.write(os.path.join(out,f),'Mazupium/'+f)
print('ok',zp)
