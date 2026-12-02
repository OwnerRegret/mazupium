# 로고 일러스트 시안: 로고 + 숲(덩어리 잎·넓은 풀잎·게임 꽃 12종)을 하나의 그림으로, 왼쪽 위 햇빛 기준 라이트 프로세싱.
#  1단계 형태 명암: 풀잎은 빛 쪽/그늘 쪽 면으로 나눠 칠하고, 잎 덩어리는 구처럼 위·왼쪽이 밝게 (색 단계 = RAMP)
#  2단계 전체 빛: 로고가 풀 위에 드리우는 그림자, 대각선 빛줄기, 빛에서 멀수록 차갑고 어둡게, 빛 알갱이
# 원본(assets/board/title_backup.png)은 건드리지 않음.  python3 tools/gen_illust.py -> concepts/logo/title_illust*.png
import numpy as np, math, os
from PIL import Image
ROOT=os.path.join(os.path.dirname(__file__),'..'); OUT=os.path.join(ROOT,'concepts','logo')
logo=np.array(Image.open(os.path.join(ROOT,'assets/board/title_backup.png')).convert('RGBA'))
# 장면 좌표는 원래 256x256 기준. 잘리지 않게 사방에 여백을 둔 큰 캔버스에 그림 (OX, OY = 장면 원점의 위치)
OX,OY,PADR,PADB=64,32,64,40
logo=np.pad(logo,((OY,PADB),(OX,PADR),(0,0)))
H,W=logo.shape[:2]; LM=logo[...,3]>0
LMS=lambda y0,y1,x0,x1: LM[max(0,y0+OY):max(0,y1+OY),max(0,x0+OX):max(0,x1+OX)]   # 장면 좌표로 로고 영역 보기
rng=np.random.default_rng(7)
def C(h): return (int(h[1:3],16),int(h[3:5],16),int(h[5:7],16))
yy,xx=np.mgrid[0:H,0:W]
LX,LY=-0.6,-0.8                       # 빛이 오는 방향 (왼쪽 위)
SUN=(30+64,20+32)                           # 빛 원점 (도트)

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

# ---- 금테: 금속처럼 (주변을 비추는 띠 + 반짝임)
GOLDS={(0xC0,0x88,0x10):0.25,(0xDE,0xA2,0x24):0.5,(0xFF,0xD3,0x76):0.8}
GRAMP=[C(h) for h in ('#AE7A12','#C08810','#D29A1C','#DEA224','#EDB84A','#FBCD6E')]   # 원래 금색 근처에서만 (튀지 않게)
GOLD=np.zeros((H,W),bool)
for y in range(H):
    for x in range(W):
        if LM[y,x]:
            t=GOLDS.get(tuple(int(v) for v in logo[y,x,:3]))
            if t is None: continue
            GOLD[y,x]=True
            band=0.10*math.sin(y*0.62+x*0.10)+0.05*math.sin(x*0.21-y*0.3)    # 금속이 비추는 밝고 어두운 띠
            v=t+band+(0.05 if x<128+OX else -0.03)                                # 빛 쪽(왼쪽)이 더 밝게
            logo[y,x,:3]=GRAMP[max(0,min(5,int(v*5+0.5)))]

# ---- 색 단계: 차가운 그늘 → 따뜻한 빛
RAMP=[C(h) for h in ('#0B1E22','#11302E','#184533','#215C36','#2F7438','#468E3C','#68AA42','#93C64A','#C2DE5C','#EEF285')]
def rc(l): return RAMP[max(0,min(len(RAMP)-1,int(l*(len(RAMP)-1)+0.5)))]

class Canvas:
    """뒤/앞 레이어. px/stamp 는 꽃 그리기 함수가 그대로 씀"""
    def __init__(s): s.c=np.zeros((H,W,4),np.uint8)
    def px(s,x,y,col):
        x,y=int(x)+OX,int(y)+OY                     # 장면 좌표 → 캔버스 좌표
        if 0<=x<W and 0<=y<H: s.c[y,x,:3]=col; s.c[y,x,3]=255
    def stamp(s,cx,cy,r,col):
        if r<0.75: s.px(cx,cy,col); return
        for y in range(int(cy-r),int(cy+r)+1):
            for x in range(int(cx-r),int(cx+r)+1):
                if (x+.5-cx)**2+(y+.5-cy)**2<=r*r: s.px(x,y,col)
back,front=Canvas(),Canvas()

def ground(x): return 206-14*max(0,(abs(x-128)-100)/40)**2+2*math.sin(x*0.45)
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

# ---- 잎 덩어리 (구처럼 빛을 받음 + 잎 뭉치 결)
def mass(L,cx,cy,R,seed):
    r2=np.random.default_rng(seed)
    blobs=[(cx,cy,R)]+[(cx+r2.uniform(-.8,.8)*R,cy+r2.uniform(-.7,.3)*R,r2.uniform(.4,.65)*R) for _ in range(int(R/3)+2)]
    x0,x1,y0,y1=int(cx-2*R),int(cx+2*R)+1,int(cy-2*R),int(cy+R)+1
    cell=r2.uniform(0,1,(H//2+2,W//2+2))
    for y in range(max(-OY,y0),min(H-OY,y1)):
        for x in range(max(-OX,x0),min(W-OX,x1)):
            best=None
            for bx,by,br in blobs:
                dx,dy=(x+.5-bx)/br,(y+.5-by)/br
                q=dx*dx+dy*dy
                # 가장자리 들쭉날쭉 (잎 끝)
                if q<=1+0.18*math.sin(math.atan2(dy,dx)*7+bx)*1.0:
                    if best is None or by>best[1]: best=(bx,by,br,dx,dy,q)   # 앞쪽(아래) 덩이가 위로
            if not best: continue
            _,_,_,dx,dy,q=best
            nz=math.sqrt(max(0,1-min(q,1)))
            dif=max(0,dx*LX+dy*LY)                                        # 표면이 빛 쪽을 볼수록 밝음
            l=0.08+0.75*dif+0.18*nz
            l+= (cell[(y+OY)//2,(x+OX)//2]-0.5)*0.22                                # 잎 뭉치
            L.px(x,y,rc(l))

# ---- 넓은 풀잎: 빛 쪽 면 / 그늘 쪽 면
def blade(L,bx,by,h,d):
    lean=rng.normal(0,0.22); bend=rng.normal(0,0.5)*(1 if rng.random()<0.5 else -1)
    tot=lean+bend
    if abs(tot)>0.32: lean,bend=lean*0.32/abs(tot),bend*0.32/abs(tot)     # 너무 옆으로 눕지 않게 (그림 밖으로 안 나가게)
    w0=1.0+d*1.8+rng.uniform(0,0.8)
    n=max(4,int(h*1.4)); prev=None
    for k in range(n+1):
        t=k/n
        x=bx+lean*h*t+bend*h*t*t; y=by-h*t*(1-0.18*abs(bend)*t)
        if prev is not None:
            tx,ty=x-prev[0],y-prev[1]; L_=math.hypot(tx,ty) or 1; nx,ny=-ty/L_,tx/L_
        else: nx,ny=1,0
        prev=(x,y)
        r=w0*(1-t)**0.8+0.4
        for py in range(int(y-r),int(y+r)+1):
            for px_ in range(int(x-r),int(x+r)+1):
                ox,oy=px_+.5-x,py+.5-y
                if ox*ox+oy*oy>r*r: continue
                s=(ox*nx+oy*ny)*(1 if (nx*LX+ny*LY)<0 else -1)          # 빛 쪽이면 양수
                l=0.02+0.40*t+0.22*d+(0.34 if s>0.15 else -0.12)
                L.px(px_,py,rc(l))

def meadow(L,x0,x1,hf,count,dmin,dmax,extra=()):
    ev=[(rng.uniform(dmin,dmax),'b',rng.uniform(x0,x1)) for _ in range(count)]+list(extra)
    ev.sort(key=lambda e:e[0])
    for x in range(int(x0),int(x1)):                                       # 바닥 그늘
        for y in range(int(ground(x)-hf(x)*0.5),int(ground(x))+2): L.px(x,y,RAMP[0] if y>ground(x)-4 else RAMP[1])
    for e in ev:
        if e[1]=='b':
            d,x=e[0],e[2]; h=hf(x)*rng.uniform(0.6,1.0)*(0.8+0.25*d)
            blade(L,x,ground(x)+rng.uniform(-2,2),h,d)
        elif e[1]=='f':
            _,_,key,x,y=e[:5]; stem(L,x,y+2,x+rng.uniform(-2,2),ground(x)); flower(L,key,x,y)
        elif e[1]=='t':
            _,_,x,y=e; stem(L,x,y+1,x,y+8); tiny_daisy(L,x,y)

def mound_left(x):  return 80*max(0,1-((x-30)/62)**2)**0.7+4     # 바깥쪽으로 갈수록 낮아지며 끝남
def mound_right(x): return 80*max(0,1-((x-226)/62)**2)**0.7+4

# ---- 장면
# 뒤 잎 덩어리 (판 뒤에서 솟은 덤불, 지붕 옆)
for i,(x,y,R) in enumerate([(14,128,16),(34,108,14),(56,92,11),(242,128,16),(222,108,14),(200,92,11),
                             (96,198,14),(128,200,16),(160,198,14),(6,160,12),(250,160,12)]):
    mass(back,x,y,R,i+30)
KEYS=['01_salgu','02_gaenari','03_halmi','04_cheoljjuk','05_neungso','06_geumnang',
      '07_mulmang','08_dalgaebi','09_yongdam','10_baekmok','11_heukjang','12_clover']
def scatter(x0,x1,hf,n,seed,taken):
    r2=np.random.default_rng(seed); out=[]; tries=0
    while len(out)<n and tries<5000:
        tries+=1
        x=r2.uniform(x0,x1); y=ground(x)-hf(x)*r2.uniform(0.25,0.85); xi,yi=int(x),int(y)
        if LMS(yi-5,yi+6,xi-5,xi+6).any(): continue
        if any((x-o[3])**2+(y-o[4])**2<70 for o in out+taken): continue
        out.append((r2.uniform(0.86,0.98),'f',KEYS[(len(out)+seed)%12],x,y))
    return out
FL_L=scatter(-14,100,mound_left,11,3,[]); FL_R=scatter(156,270,mound_right,11,4,[])
meadow(back,-24,106,mound_left,380,0.0,0.92,FL_L+[(0.6,'t',24,186),(0.8,'t',86,196)])
meadow(back,150,280,mound_right,380,0.0,0.92,FL_R+[(0.6,'t',232,190),(0.8,'t',170,198)])
meadow(back,62,194,lambda x:22,220,0.0,0.8,[(0.9,'t',100,194),(0.9,'t',128,197),(0.9,'t',156,195)])
def tuft(L,cx,by,wd,h,n):
    for _ in range(n):
        x=cx+rng.uniform(-wd,wd); blade(L,x,by+rng.uniform(-1,1),h*rng.uniform(0.5,1)*(1-abs(x-cx)/wd/2),rng.uniform(0.2,0.9))
tuft(back,64,100,12,15,60); tuft(back,192,100,12,15,60)
flower(back,'07_mulmang',60,90); flower(back,'01_salgu',196,88)
meadow(front,22,234,lambda x:14 if 66<=x<=180 else 24,110,0.35,0.8,[(0.9,'t',58,192),(0.9,'t',198,192)])
front.c[:186+OY,66+OX:181+OX]=0; front.c[:172+OY]=0

# ---- 합치기
def sh(m,dx,dy):
    o=np.zeros_like(m); ys,xs=np.nonzero(m); ys=ys+dy; xs=xs+dx
    k=(ys>=0)&(ys<H)&(xs>=0)&(xs<W); o[ys[k],xs[k]]=True; return o
def dil(m): return m|sh(m,1,0)|sh(m,-1,0)|sh(m,0,1)|sh(m,0,-1)
bm,fm=back.c[...,3]>0,front.c[...,3]>0
img=np.zeros((H,W,3),float)
img[bm]=back.c[bm,:3]; img[LM]=logo[LM,:3]; img[fm]=front.c[fm,:3]
alpha=bm|LM|fm
outline_white=LM&np.all(logo[...,:3]>=250,axis=2)&~dil(~LM)&False   # (로고 흰 테두리는 그대로 둠)
logo_edge=LM&np.all(logo[...,:3]>=245,axis=2)                        # 로고 흰 테두리/흰 글자: 빛 처리 약하게

# ---- 2단계: 전체 빛
img/=255
# (1) 로고(판·지붕)가 풀 위에 드리우는 그림자: 오른쪽 아래로
cast=np.zeros((H,W),bool)
for k in range(2,15): cast|=sh(LM,int(round(k*0.75)),k)
cast&=~LM
shade=np.zeros((H,W))
shade[cast&(bm|fm)]=1
shade[sh(LM,1,1)&~LM&(bm|fm)]=1.4                                   # 바로 밑은 더 진하게
# (2) 대각선 빛줄기 (왼쪽 위 → 오른쪽 아래), 3단계로 끊어서
u=(xx-OX)*0.80-(yy-OY)*0.60                                                     # 빛줄기에 수직인 좌표
v=(xx-OX)*0.60+(yy-OY)*0.80
shaft=np.zeros((H,W))
for c0,wd,st in [(-40,9,1.0),(-5,14,0.8),(40,7,1.0),(78,16,0.7),(130,10,0.9),(170,6,0.8)]:
    inside=np.clip(1-np.abs(u-c0)/wd,0,1)
    shaft=np.maximum(shaft,inside*st*np.clip(1.25-v/240,0,1))
shaft=np.floor(shaft*3)/3
# (2-1) 가운데 로고를 비추는 환한 햇빛 (4단계로 끊음)
spot=np.clip(1-np.hypot((xx-128-OX)/118,(yy-132-OY)/80),0,1)
spot=np.floor(spot*4)/4
# (3) 빛에서 먼 곳은 차갑고 어둡게
dist=np.hypot(xx-SUN[0],yy-SUN[1])/300
WARM=np.array([1.0,0.92,0.55]); COOL=np.array([0.10,0.20,0.34])
for y in range(H):
    for x in range(W):
        if not alpha[y,x]: continue
        c=img[y,x]
        k=0.35 if logo_edge[y,x] else 1.0
        if shade[y,x]>0: c=c*(1-0.55*min(1,shade[y,x])*k)+COOL*0.12*k
        kd=0.25 if LM[y,x] else 1.0                                          # 로고는 햇빛을 받아 덜 어두워짐
        f=1.0-0.75*max(0,dist[y,x]-0.22)*k*kd*(1-spot[y,x]*0.8)
        c=c*f+COOL*0.06*max(0,dist[y,x]-0.3)*k
        if shaft[y,x]>0: c=c+(WARM-c)*0.42*shaft[y,x]*k
        if spot[y,x]>0:
            if LM[y,x]: c=c*(1+0.22*spot[y,x]*k*(0.4 if GOLD[y,x] else 1))+(WARM-c)*0.16*spot[y,x]*k*(0.3 if GOLD[y,x] else 1)
            else: c=c+(WARM-c)*0.12*spot[y,x]
        img[y,x]=c
# (4) 로고 왼쪽 위 테두리 안쪽에 햇빛 테 (림 라이트)
rim=LM&~logo_edge&sh(~LM|logo_edge,1,1)
img[rim]=img[rim]+(WARM-img[rim])*np.where(GOLD[rim],0.12,0.45)[:,None]
# (5) 빛 알갱이 (빛줄기 안)
ys,xs=np.nonzero(alpha&(shaft>0.3)&~logo_edge)
for i in rng.choice(len(ys),size=min(len(ys),60),replace=False):
    img[ys[i],xs[i]]=img[ys[i],xs[i]]*0.3+np.array([1,0.98,0.78])*0.7
# (6) 금테 반짝임: 네 갈래 별
gy,gx=np.nonzero(GOLD&(xx<150+OX))
r3=np.random.default_rng(9)
for i in r3.choice(len(gy),size=2,replace=False):
    y,x=gy[i],gx[i]
    for dx,dy,a in ((0,0,.7),(1,0,.35),(-1,0,.35),(0,1,.35),(0,-1,.35)):
        if 0<=x+dx<W and 0<=y+dy<H and alpha[y+dy,x+dx]:
            img[y+dy,x+dx]=img[y+dy,x+dx]*(1-a)+np.array([1,1,0.9])*a
# 색 단계를 조금 정리 (도트 느낌 유지: 채널당 32단계)
img=np.clip(np.round(img*31)/31,0,1)

# ---- 외곽: 어두운 테두리 → 흰 테두리 (스티커)
out=np.zeros((H,W,4),np.uint8)
edge=dil(alpha)&~alpha
white=dil(edge)&~edge&~alpha
out[white]=(255,255,255,255); out[edge]=(*C('#0A1A14'),255)
out[alpha,:3]=(img[alpha]*255).astype(np.uint8); out[alpha,3]=255
# (7) 나비: 날개 두 쌍, 무늬 한 점. 스티커 테두리 없이 위에 얹음
BUTTER=["...O...O...",
        "....O.O....",
        "OOO..b..OOO",
        "OXXO.b.OXXO",
        "OXHXObOXHXO",
        "OXXXObOXXXO",
        ".OXXXbXXXO.",
        "..OOObOOO..",
        ".OXXObOXXO.",
        ".OXO.b.OXO.",
        "..O.....O.."]
def butterfly(x0,y0,col,hi,lit=1.0):
    for j,row in enumerate(BUTTER):
        for i,ch in enumerate(row):
            if ch=='.': continue
            c={'O':C('#2A1A24'),'X':col,'H':hi,'b':C('#3A2430')}[ch]
            out[y0+j+OY,x0+i+OX,:3]=np.clip(np.array(c)*lit,0,255); out[y0+j+OY,x0+i+OX,3]=255
butterfly(40,70,C('#FF9A3C'),C('#FFE6A8'))
butterfly(202,58,C('#7EC8FF'),C('#E6F6FF'),0.95)
butterfly(234,96,C('#F4F0E6'),C('#FFFFFF'),0.85)
butterfly(6,112,C('#F58AB8'),C('#FFDCEC'))
# (8) 반딧불이: 그늘진 곳에서 빛나는 점 (안쪽은 덧칠, 바깥 몇 개는 반투명 빛)
r4=np.random.default_rng(13)
GLOW=np.array([246,255,150]); HALO=np.array([200,235,90])
spots=[]
while len(spots)<26:
    x,y=int(r4.uniform(2,W-2)),int(r4.uniform(60,H-30))
    if LM[y,x]: continue
    inside=out[y,x,3]==255 and not np.all(out[y,x,:3]==255)
    if inside and dist[y,x]<0.35 and r4.random()<0.7: continue          # 밝은 곳보다 그늘에 많이
    if not inside and not (out[max(0,y-6):y+7,max(0,x-6):x+7,3]>0).any(): continue
    spots.append((x,y,inside))
for x,y,inside in spots:
    for dx,dy,a in ((0,0,1),(1,0,.55),(-1,0,.55),(0,1,.55),(0,-1,.55),(1,1,.25),(-1,1,.25),(1,-1,.25),(-1,-1,.25)):
        X,Y=x+dx,y+dy
        if not(0<=X<W and 0<=Y<H): continue
        col=GLOW if a==1 else HALO
        if out[Y,X,3]==255:
            out[Y,X,:3]=np.clip(out[Y,X,:3]*(1-a)+col*a,0,255)
        else:
            out[Y,X,:3]=col; out[Y,X,3]=max(out[Y,X,3],int(255*a*0.9))
M=6
ys,xs=np.nonzero(out[...,3])
assert xs.min()>=M and ys.min()>=M and xs.max()<W-M and ys.max()<H-M, '그림이 캔버스 가장자리에 닿음 (OX/OY/PAD 를 늘릴 것)'
M=6
out=out[ys.min()-M:ys.max()+M+1, xs.min()-M:xs.max()+M+1]       # 그림 전체 + 여백 6도트
Image.fromarray(out,'RGBA').save(os.path.join(OUT,'title_illust.png'))
im=Image.fromarray(out,'RGBA'); bg=Image.new('RGBA',im.size,(110,110,118,255)); bg.alpha_composite(im)
bg.resize((im.width*4,im.height*4),Image.NEAREST).save(os.path.join(OUT,'title_illust_preview.png'))
print('size',im.size)
print('ok')
