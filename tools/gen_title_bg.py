# 타이틀 배경 일러스트 (480x270, 도트 1:1). 로고(assets/title/logo.png)와 같은 빛: 왼쪽 위 햇빛, 숲, 풀, 꽃.
# python3 tools/gen_title_bg.py -> assets/title/bg.png (+ concepts/logo/title_bg_preview.png)
import numpy as np, math, os
from PIL import Image
ROOT=os.path.join(os.path.dirname(__file__),'..')
W,H=480,270
rng=np.random.default_rng(21)
def C(h): return (int(h[1:3],16),int(h[3:5],16),int(h[5:7],16))
yy,xx=np.mgrid[0:H,0:W]
LX,LY=-0.6,-0.8
SUN=(70,-20)
img=np.zeros((H,W,3),float)
class Canvas:
    def px(s,x,y,col):
        x,y=int(x),int(y)
        if 0<=x<W and 0<=y<H: img[y,x]=np.array(col)/255
    def stamp(s,cx,cy,r,col):
        if r<0.75: s.px(cx,cy,col); return
        for y in range(int(cy-r),int(cy+r)+1):
            for x in range(int(cx-r),int(cx+r)+1):
                if (x+.5-cx)**2+(y+.5-cy)**2<=r*r: s.px(x,y,col)
L=Canvas()
RAMP=[C(h) for h in ('#0B1E22','#11302E','#184533','#215C36','#2F7438','#468E3C','#68AA42','#93C64A','#C2DE5C','#EEF285')]
def rc(l): return RAMP[max(0,min(len(RAMP)-1,int(l*(len(RAMP)-1)+0.5)))]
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

# ---- 1. 하늘·숲 안개 (왼쪽 위가 환함), 4단계 + 디더
SKY=[C(h) for h in ('#FFF4C8','#E6F0B0','#BFDDA6','#97C4A8','#7AA9A6')]
for y in range(H):
    for x in range(W):
        t=math.hypot((x-SUN[0])/520,(y-SUN[1])/300)*4.2
        i=int(t); f=t-i
        if (x+y)%2==0 and f>0.5: i+=1
        img[y,x]=np.array(SKY[max(0,min(4,i))])/255
# ---- 2. 먼 나무 (푸르스름한 줄기와 덩어리)
FAR=[C(h) for h in ('#6E9C92','#5C8A84','#4E7A76')]
for k in range(9):
    x0=rng.uniform(60,440); wd=rng.uniform(5,12); col=FAR[k%3]
    for y in range(30,230):
        for x in range(int(x0-wd/2-y*0.01),int(x0+wd/2+y*0.01)):
            if 0<=x<W: img[y,x]=np.array(col)/255*(1.06 if x<x0-wd*0.2 else 1)
    for j in range(3):
        cx,cy,R=x0+rng.uniform(-24,24),rng.uniform(20,70),rng.uniform(16,28)
        m=(xx+.5-cx)**2/(R*1.3)**2+(yy+.5-cy)**2/R**2<=1
        img[m]=np.array(col)/255*1.08
# ---- 3. 가까운 큰 줄기 (양쪽), 빛 쪽 테두리 밝게
def trunk(x0,wd,lean):
    for y in range(-5,H):
        cx=x0+lean*(H-y)/H*20
        for x in range(int(cx-wd/2),int(cx+wd/2)+1):
            if not 0<=x<W or y<0: continue
            u=(x-(cx-wd/2))/wd
            base=np.array(C('#3A2418'))/255
            if u<0.18: base=np.array(C('#8C6239'))/255            # 빛 받는 왼쪽
            elif u<0.35: base=np.array(C('#5E3A22'))/255
            if (y//6+int(u*5))%4==0 and 0.3<u<0.9: base=base*0.8   # 껍질 결
            img[y,x]=base
trunk(26,30,-0.6); trunk(454,34,0.5)
# ---- 4. 잎 덩어리 (구처럼 위·왼쪽 밝게)
def mass(cx,cy,R,seed):
    r2=np.random.default_rng(seed)
    blobs=[(cx,cy,R)]+[(cx+r2.uniform(-.9,.9)*R,cy+r2.uniform(-.6,.5)*R,r2.uniform(.4,.7)*R) for _ in range(int(R/3)+3)]
    cell=r2.uniform(0,1,(H//2+2,W//2+2))
    for y in range(max(0,int(cy-2*R)),min(H,int(cy+1.6*R))):
        for x in range(max(0,int(cx-2*R)),min(W,int(cx+2*R))):
            best=None
            for bx,by,br in blobs:
                dx,dy=(x+.5-bx)/br,(y+.5-by)/br; q=dx*dx+dy*dy
                if q<=1+0.18*math.sin(math.atan2(dy,dx)*7+bx):
                    if best is None or by>best[1]: best=(bx,by,br,dx,dy,q)
            if not best: continue
            _,_,_,dx,dy,q=best
            nz=math.sqrt(max(0,1-min(q,1)))
            l=0.08+0.75*max(0,dx*LX+dy*LY)+0.18*nz+(cell[y//2,x//2]-0.5)*0.22
            L.px(x,y,rc(l))
for i,(x,y,R) in enumerate([(10,10,40),(60,0,30),(110,-6,22),(470,14,42),(420,0,32),(372,-6,22),
                             (6,120,26),(474,120,28),(40,70,22),(440,70,24)]):
    mass(x,y,R,i+50)
def tiny_daisy(L,x,y):
    for dx,dy in ((0,-1),(1,0),(0,1),(-1,0)): L.px(x+dx,y+dy,C('#F7F4EA'))
    L.px(x,y,YEL)
# ---- 5. 풀숲: 넓은 풀잎, 빛 쪽 / 그늘 쪽 면
def ground(x): return 262+3*math.sin(x*0.05)
def hf(x):
    a=78*max(0,1-((x-40)/120)**2)**0.7; b=78*max(0,1-((x-440)/120)**2)**0.7
    return 26+max(a,b)+8*math.sin(x*0.07)
def blade(bx,by,h,d):
    lean=rng.normal(0,0.22); bend=rng.normal(0,0.5)*(1 if rng.random()<0.5 else -1)
    tot=lean+bend
    if abs(tot)>0.32: lean,bend=lean*0.32/abs(tot),bend*0.32/abs(tot)
    w0=1.0+d*1.8+rng.uniform(0,0.8); n=max(4,int(h*1.4)); prev=None
    for k in range(n+1):
        t=k/n; x=bx+lean*h*t+bend*h*t*t; y=by-h*t*(1-0.18*abs(bend)*t)
        if prev is not None:
            tx,ty=x-prev[0],y-prev[1]; L_=math.hypot(tx,ty) or 1; nx,ny=-ty/L_,tx/L_
        else: nx,ny=1,0
        prev=(x,y); r=w0*(1-t)**0.8+0.4
        for py in range(int(y-r),int(y+r)+1):
            for px_ in range(int(x-r),int(x+r)+1):
                ox,oy=px_+.5-x,py+.5-y
                if ox*ox+oy*oy>r*r: continue
                s=(ox*nx+oy*ny)*(1 if (nx*LX+ny*LY)<0 else -1)
                L.px(px_,py,rc(0.02+0.40*t+0.22*d+(0.34 if s>0.15 else -0.12)))
for x in range(W):
    for y in range(int(ground(x)-hf(x)*0.5),H): L.px(x,y,RAMP[1])
KEYS=list(FL.keys())
ev=[(rng.uniform(0,0.92),'b',rng.uniform(-10,W+10)) for _ in range(1700)]
r5=np.random.default_rng(5)
for k in range(34):
    x=r5.uniform(8,W-8); y=ground(x)-hf(x)*r5.uniform(0.3,0.85)
    ev.append((r5.uniform(0.86,0.98),'f',KEYS[k%12],x,y))
for k in range(26):
    x=r5.uniform(8,W-8); ev.append((r5.uniform(0.5,0.95),'t',x,ground(x)-hf(x)*r5.uniform(0.2,0.7)))
ev.sort(key=lambda e:e[0])
for e in ev:
    if e[1]=='b':
        d,x=e[0],e[2]; blade(x,ground(x)+rng.uniform(-2,2),hf(x)*rng.uniform(0.6,1.0)*(0.8+0.25*d),d)
    elif e[1]=='f':
        _,_,key,x,y=e; stem(L,x,y+2,x+rng.uniform(-2,2),ground(x)); flower(L,key,x,y)
    else:
        _,_,x,y=e; stem(L,x,y+1,x,y+8); tiny_daisy(L,x,y)
# ---- 6. 전체 빛: 대각선 빛줄기, 빛에서 멀수록 차갑고 어둡게, 가운데(로고 자리)는 환하게
WARM=np.array([1.0,0.92,0.55]); COOL=np.array([0.10,0.20,0.34])
u=xx*0.80-yy*0.60; v=xx*0.60+yy*0.80
shaft=np.zeros((H,W))
for c0,wd,st in [(-30,14,1.0),(20,22,0.8),(80,12,1.0),(140,26,0.7),(210,16,0.9),(280,10,0.8)]:
    shaft=np.maximum(shaft,np.clip(1-np.abs(u-c0)/wd,0,1)*st*np.clip(1.2-v/420,0,1))
shaft=np.floor(shaft*3)/3
dist=np.hypot(xx-SUN[0],yy-SUN[1])/520
spot=np.floor(np.clip(1-np.hypot((xx-240)/200,(yy-110)/120),0,1)*4)/4
f=(1.0-0.8*np.clip(dist-0.3,0,None)*(1-spot*0.7))[...,None]
img=img*f+COOL*0.08*np.clip(dist-0.35,0,None)[...,None]
img=img+(WARM-img)*(0.38*shaft)[...,None]+(WARM-img)*(0.10*spot)[...,None]
# 빛 알갱이
ys,xs=np.nonzero(shaft>0.3)
for i in rng.choice(len(ys),size=90,replace=False): img[ys[i],xs[i]]=img[ys[i],xs[i]]*0.3+np.array([1,0.98,0.78])*0.7
img=np.clip(np.round(img*31)/31,0,1)
out=(img*255).astype(np.uint8)
Image.fromarray(out,'RGB').save(os.path.join(ROOT,'assets/title/bg.png'))
Image.fromarray(out,'RGB').resize((W*3,H*3),Image.NEAREST).save(os.path.join(ROOT,'concepts/logo/title_bg_preview.png'))
print('ok')
