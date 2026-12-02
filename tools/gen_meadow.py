# 로고(assets/board/title_backup.png) 아래에 우거진 풀숲과 게임 꽃 12종을 '그려 넣은' 시안. 원본은 건드리지 않음.
# 풀잎을 한 장씩 (뒤 → 앞) 쌓고, 꽃은 종마다 모양을 따로 그려 풀 사이에 끼움.
# python3 tools/gen_meadow.py -> concepts/logo/meadow_back.png, meadow_front.png, title_meadow.png, title_meadow_preview.png
import numpy as np, math, os
from PIL import Image
ROOT=os.path.join(os.path.dirname(__file__),'..'); OUT=os.path.join(ROOT,'concepts','logo')
logo=np.array(Image.open(os.path.join(ROOT,'assets/board/title_backup.png')).convert('RGBA'))
H,W=logo.shape[:2]; LM=logo[...,3]>0
rng=np.random.default_rng(11)
def C(h): return (int(h[1:3],16),int(h[3:5],16),int(h[5:7],16))

# ---- 나무 판 결
def hsh(*a):
    v=0
    for k in a: v=(v*1103515245+int(k)*2654435761+12345)&0x7fffffff
    return (v>>8)%1000/1000
WOOD=np.all(logo[...,:3]==(0x8F,0x56,0x3B),axis=2)&LM
for y in range(H):
    for x in range(W):
        if WOOD[y,x]:
            w=y+round(1.4*math.sin(x/11+y*0.21)+0.8*math.sin(x/4.3+y)); row=w//5
            if w%5==0 and hsh(x//9,row)>0.25: logo[y,x,:3]=(0x77,0x43,0x30)
            elif w%5==2 and hsh(x//5,row,7)>0.72: logo[y,x,:3]=(0xA3,0x66,0x4A)

# ---- 캔버스
class Layer:
    def __init__(s): s.c=np.zeros((H,W,4),np.uint8)
    def px(s,x,y,col):
        x,y=int(x),int(y)
        if 0<=x<W and 0<=y<H: s.c[y,x,:3]=col; s.c[y,x,3]=255
    def stamp(s,cx,cy,r,col):
        if r<0.75: s.px(cx,cy,col); return
        for y in range(int(cy-r),int(cy+r)+1):
            for x in range(int(cx-r),int(cx+r)+1):
                if (x+.5-cx)**2+(y+.5-cy)**2<=r*r: s.px(x,y,col)
back,front=Layer(),Layer()

# 풀 색: 깊이 0(뒤, 어두움) → 1(앞, 밝음)
DEEP=C('#0F2A18')
TONES=[C('#16391F'),C('#1F4A27'),C('#295C2E'),C('#336F33'),C('#3F8338'),C('#4E9940'),C('#62AE48'),C('#7EC254')]
HILITE=[C('#2A5A30'),C('#3A7238'),C('#4A8A3E'),C('#5BA046'),C('#6DB34C'),C('#85C557'),C('#A3D466'),C('#C4E37C')]
def tone(d): i=min(len(TONES)-1,int(d**1.3*(len(TONES)-1)+0.5)); return TONES[i],HILITE[i]

def blade(L,bx,by,h,d):
    body,hi=tone(d)
    lean=rng.normal(0,0.22); bend=rng.normal(0,0.5)*(1 if rng.random()<0.5 else -1)
    w0=1.0+d*1.3+rng.uniform(0,0.7)
    n=max(4,int(h*1.3))
    side=-1 if (lean+bend)>0 else 1          # 빛 받는 쪽 (위·왼쪽 빛)
    for k in range(n+1):
        t=k/n
        x=bx+lean*h*t+bend*h*t*t; y=by-h*t*(1-0.18*abs(bend)*t)
        r=w0*(1-t)**0.8+0.35
        L.stamp(x,y,r,body)
        if t>0.2 and t<0.8 and r>1.0 and d>0.3: L.px(x+side*(r-0.6),y,hi)
    if d>0.55 and rng.random()<0.3: L.px(bx+lean*h+bend*h,by-h*(1-0.18*abs(bend)),HILITE[-1])

# ---- 꽃 (종마다 모양). FL: 꽃잎색, 밝은색, 어두운색
FL={k:(C(c),C(l),C(dk)) for k,c,l,dk in [
 ('01_salgu','#FFC49B','#FFE6D2','#E39A73'),('02_gaenari','#FFD400','#FFF08A','#D9A200'),
 ('03_halmi','#7A2848','#A6466B','#521630'),('04_cheoljjuk','#F14451','#FF8A92','#B52634'),
 ('05_neungso','#FF6F20','#FFA866','#C9480C'),('06_geumnang','#FF9AA2','#FFD0D4','#D9677A'),
 ('07_mulmang','#4FC3F7','#B3E8FF','#2A8FC4'),('08_dalgaebi','#5F9DF0','#A9CCFF','#3A6CC0'),
 ('09_yongdam','#6F70E9','#A7A8FF','#4A48B8'),('10_baekmok','#F2EFE9','#FFFFFF','#C9C2B6'),
 ('11_heukjang','#2B262D','#5A4B5E','#140F16'),('12_clover','#F4F2E8','#FFFFFF','#C9D2B8')]}
YEL=C('#FFD84A'); STEM=C('#2E6B35'); STEM_HI=C('#4E9940')

def stem(L,x0,y0,x1,y1):
    n=int(max(abs(x1-x0),abs(y1-y0)))+1
    for k in range(n+1):
        t=k/n; L.px(x0+(x1-x0)*t+math.sin(t*3)*0.6,y0+(y1-y0)*t,STEM)

def flower(L,key,x,y,s=1.3):
    c,l,dk=FL[key]
    if key in ('01_salgu','04_cheoljjuk','10_baekmok'):           # 다섯 꽃잎
        r=2.2*s
        for i in range(5):
            a=-math.pi/2+i*2*math.pi/5; L.stamp(x+math.cos(a)*r,y+math.sin(a)*r*0.85,1.4*s,c)
        for i in range(5):
            a=-math.pi/2+i*2*math.pi/5; L.px(x+math.cos(a)*r-0.5,y+math.sin(a)*r*0.85-0.5,l)
        L.px(x+1,y+1.5,dk); L.px(x-1.5,y+1,dk)
        L.stamp(x,y,0.9,YEL if key!='04_cheoljjuk' else C('#7A1020'))
    elif key=='02_gaenari':                                        # 가는 가지에 네 갈래 노란 꽃 여러 개
        for k in range(3):
            fx,fy=x+k*2.2-2,y+k*2.6
            for dx,dy in ((0,-1),(1,0),(0,1),(-1,0)): L.px(fx+dx*1.2,fy+dy*1.2,c)
            L.px(fx,fy,dk); L.px(fx-1,fy-1,l)
    elif key=='03_halmi':                                          # 고개 숙인 종
        for k in range(4): L.px(x-2+k,y-3+abs(k-1.5)*0.4,STEM)
        L.stamp(x+2,y,1.6*s,c); L.stamp(x+2,y+1.5,1.4*s,dk); L.px(x+1,y-1,l)
        L.px(x+1,y+3,C('#E8D9E0')); L.px(x+3,y+3,C('#E8D9E0'))     # 솜털
    elif key=='05_neungso':                                        # 나팔
        for k in range(4): L.stamp(x+k*0.9,y-k*0.5,0.6+k*0.45,c if k<3 else l)
        L.px(x+3,y-1.5,YEL); L.px(x,y+0.5,dk)
    elif key=='06_geumnang':                                       # 휜 줄기에 매달린 하트
        for k in range(9): L.px(x-4+k,y-3+((k-4)/4)**2*3,STEM_HI if k%2 else STEM)
        for k,hx in enumerate((-3,0,3)):
            hy=y-1+((hx)/4)**2*3+1
            L.px(hx+x-0.6,hy,c); L.px(hx+x+0.6,hy,c); L.px(hx+x,hy+1,c); L.px(hx+x-0.6,hy,l); L.px(hx+x,hy+2,C('#FFFFFF'))
    elif key=='07_mulmang':                                        # 작은 파란 꽃 송이 무리
        for dx,dy in ((0,0),(2,1),(-2,1),(1,-2),(-1,3),(3,-1)):
            L.px(x+dx,y+dy,c); L.px(x+dx-1,y+dy,c if (dx+dy)%2 else l); L.px(x+dx,y+dy-1,l)
        for dx,dy in ((0,0),(2,1),(1,-2)): L.px(x+dx-0.4,y+dy-0.4,YEL)
    elif key=='08_dalgaebi':                                       # 두 장의 파란 귀 꽃잎
        L.stamp(x-1.3,y-0.5,1.3*s,c); L.stamp(x+1.3,y-0.5,1.3*s,c)
        L.px(x-1.6,y-1.2,l); L.px(x+1,y-1.2,l); L.px(x,y+1,YEL); L.px(x,y+2,C('#E8F0FF'))
    elif key=='09_yongdam':                                        # 위로 핀 종
        for yy_ in range(4):
            wd=1+yy_*0.35
            for xx_ in range(int(-wd),int(wd)+1): L.px(x+xx_,y-yy_,c if xx_<wd-0.5 else dk)
        L.px(x-1,y-3,l); L.px(x+1,y-3,l); L.px(x,y-4,C('#3A3890'))
    elif key=='11_heukjang':                                       # 검은 장미 (나선)
        L.stamp(x,y,2.4*s,c)
        for a in np.linspace(0,4.5,10): L.px(x+math.cos(a)*a*0.38,y+math.sin(a)*a*0.38,l)
        L.px(x-2,y-1,dk)
    elif key=='12_clover':                                         # 흰 공 모양 꽃 + 세잎
        L.stamp(x,y,2.0*s,c)
        for dx,dy in ((-1,-1),(1,0),(0,1)): L.px(x+dx,y+dy,dk)
        L.px(x-1,y-2,l)
        for a in (-2.4,-0.7,0.9):
            L.stamp(x+5+math.cos(a)*1.6,y+5+math.sin(a)*1.6,1.1,C('#5FAE55'))
        L.px(x+5,y+5,C('#2E6B35'))

def tiny_daisy(L,x,y):
    for dx,dy in ((0,-1),(1,0),(0,1),(-1,0)): L.px(x+dx,y+dy,C('#F7F4EA'))
    L.px(x,y,YEL)

# ---- 풀숲 영역: (x0, x1, 바닥 y, 높이 함수)
def mound_left(x):  return 84*max(0,1-((x-14)/80)**2)**0.6+8
def mound_right(x): return 84*max(0,1-((x-242)/80)**2)**0.6+8
def ground(x):      return 204-14*max(0,(abs(x-128)-96)/32)**2

def meadow(L,x0,x1,hf,count,dmin,dmax,flowers=()):
    ev=[]
    for _ in range(count):
        x=rng.uniform(x0,x1); d=rng.uniform(dmin,dmax)
        h=hf(x)*rng.uniform(0.6,1.0)*(0.8+0.25*d)
        ev.append((d,'b',x,h))
    for f in flowers: ev.append(f)
    ev.sort(key=lambda e:e[0])
    # 바닥 어두운 그늘
    for x in range(int(x0),int(x1)):
        top=ground(x)-hf(x)*0.55
        for y in range(int(top),int(ground(x))+2): L.px(x,y,DEEP)
    for e in ev:
        if e[1]=='b': blade(L,e[2],ground(e[2])+rng.uniform(-2,2),e[3],e[0])
        elif e[1]=='f':
            _,_,key,x,y=e[:5]; gy=ground(x)
            stem(L,x,y+2,x+rng.uniform(-2,2),gy); flower(L,key,x,y)
        elif e[1]=='t':
            _,_,x,y=e; stem(L,x,y+1,x,y+8); tiny_daisy(L,x,y)

# 뒤: 양쪽 무덤 + 가운데 낮은 풀
FLB=[(0.92,'f','03_halmi',10,132),(0.9,'f','01_salgu',26,146),(0.95,'f','02_gaenari',6,158),
     (0.93,'f','05_neungso',18,178),(0.94,'f','06_geumnang',44,190),(0.91,'f','12_clover',34,166),
     (0.92,'f','09_yongdam',246,134),(0.9,'f','08_dalgaebi',230,146),(0.95,'f','07_mulmang',244,160),
     (0.93,'f','10_baekmok',226,176),(0.94,'f','11_heukjang',212,192),(0.91,'f','04_cheoljjuk',236,190)]
KEYS=list(FL.keys())
def scatter(x0,x1,hf,n,seed):
    r2=np.random.default_rng(seed); out=[]
    tries=0
    while len(out)<n and tries<4000:
        tries+=1
        x=r2.uniform(x0,x1); gy=ground(x); y=gy-hf(x)*r2.uniform(0.25,0.85)
        xi,yi=int(x),int(y)
        if LM[max(0,yi-5):yi+6,max(0,xi-5):xi+6].any(): continue
        if any((x-o[3])**2+(y-o[4])**2<64 for o in out+FLB): continue
        out.append((r2.uniform(0.86,0.98),'f',KEYS[len(out)%len(KEYS)],x,y))
    return out
FLB+=scatter(0,100,mound_left,10,21)+scatter(156,256,mound_right,10,22)
meadow(back,0,108,mound_left,320,0.0,0.9,[f for f in FLB if f[3]<128]+[(0.5,'t',20,182),(0.8,'t',88,194),(0.4,'t',40,168)])
meadow(back,148,256,mound_right,320,0.0,0.9,[f for f in FLB if f[3]>=128]+[(0.5,'t',232,190),(0.8,'t',168,196),(0.4,'t',214,166)])
meadow(back,60,196,lambda x:24,200,0.0,0.75,[(0.9,'t',100,194),(0.9,'t',128,196),(0.9,'t',160,195)])
# 지붕 양옆 작은 풀 (판 위쪽 모서리 뒤)
def tuft(L,cx,by,wd,h,n):
    for _ in range(n):
        x=cx+rng.uniform(-wd,wd); d=rng.uniform(0.1,0.9); blade(L,x,by+rng.uniform(-1,1),h*rng.uniform(0.5,1)*(1-abs(x-cx)/wd/2),d)
tuft(back,62,100,12,16,70); tuft(back,194,100,12,16,70)
flower(back,'07_mulmang',58,88); flower(back,'01_salgu',198,86)
# 앞: 판 아래쪽을 살짝 덮는 앞풀 (글자는 가리지 않게)
def front_h(x):
    if 66<=x<=180: return 14                      # mazupium 글자 아래
    return 26
meadow(front,22,234,front_h,110,0.35,0.8,[(0.9,'t',60,192),(0.9,'t',196,192)])
# 앞풀이 판 글자 영역을 넘지 않게 자름
front.c[:186,66:181]=0
front.c[:170]=0

# ---- 합치기
def mask(L): return L.c[...,3]>0
def sh(m,dx,dy):
    o=np.zeros_like(m); ys,xs=np.nonzero(m); ys=ys+dy; xs=xs+dx
    k=(ys>=0)&(ys<H)&(xs>=0)&(xs<W); o[ys[k],xs[k]]=True; return o
def dil(m): return m|sh(m,1,0)|sh(m,-1,0)|sh(m,0,1)|sh(m,0,-1)
bm,fm=mask(back),mask(front)
comp=np.zeros((H,W,4),np.uint8)
veg=bm|fm; allm=veg|LM
edge=dil(veg)&~allm                     # 풀숲 바깥: 어두운 테두리 → 흰 테두리
comp[dil(edge|allm)&~(edge|allm)&dil(edge)]=(255,255,255,255)
comp[edge]=(*C('#0B1F12'),255)
comp[bm]=back.c[bm]; comp[LM]=logo[LM]; comp[fm]=front.c[fm]
for name,arr in (('meadow_back.png',back.c),('meadow_front.png',front.c),('title_meadow.png',comp)):
    Image.fromarray(arr,'RGBA').save(os.path.join(OUT,name))
im=Image.fromarray(comp,'RGBA'); bg=Image.new('RGBA',(W,H),(110,110,118,255)); bg.alpha_composite(im)
ys,xs=np.nonzero(comp[...,3]); bb=(max(0,xs.min()-6),max(0,ys.min()-6),min(W,xs.max()+7),min(H,ys.max()+7))
bg=bg.crop(bb); bg.resize((bg.width*5,bg.height*5),Image.NEAREST).save(os.path.join(OUT,'title_meadow_preview.png'))
print('ok',bb)
