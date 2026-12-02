# 로고(assets/board/title_backup.png, 직접 그린 나무 포함)에 수풀과 게임 꽃 12종을 더한 시안. 원본은 건드리지 않음.
# python3 tools/gen_bush.py -> concepts/logo/bush_back.png, bush_front.png, title_bush.png, title_bush_preview.png
import numpy as np, math, os
from PIL import Image
ROOT=os.path.join(os.path.dirname(__file__),'..'); OUT=os.path.join(ROOT,'concepts','logo')
logo=np.array(Image.open(os.path.join(ROOT,'assets/board/title_backup.png')).convert('RGBA'))
H,W=logo.shape[:2]; LM=logo[...,3]>0
yy,xx=np.mgrid[0:H,0:W]
# 나무 판(#8F563B)에 결 넣기 (gen_tree.py 와 같은 방식)
def hsh(*a):
    v=0
    for k in a: v=(v*1103515245+int(k)*2654435761+12345)&0x7fffffff
    return (v>>8)%1000/1000
WOOD=np.all(logo[...,:3]==(0x8F,0x56,0x3B),axis=2)&LM
for y in range(H):
    for x in range(W):
        if not WOOD[y,x]: continue
        w=y+round(1.4*math.sin(x/11+y*0.21)+0.8*math.sin(x/4.3+y)); row=w//5
        if w%5==0 and hsh(x//9,row)>0.25: logo[y,x,:3]=(0x77,0x43,0x30)
        elif w%5==2 and hsh(x//5,row,7)>0.72: logo[y,x,:3]=(0xA3,0x66,0x4A)
def rgb(h): return np.array([int(h[i:i+2],16) for i in (1,3,5)],np.uint8)
OUTL=rgb('#1C3A22'); G0=rgb('#2E6B35'); G1=rgb('#3E8E3E'); G2=rgb('#5FAE55'); G3=rgb('#88C65A'); G4=rgb('#B5DC6A')
def disc(cx,cy,r): return (xx+.5-cx)**2+(yy+.5-cy)**2<=r*r
def sh(m,dx,dy):
    o=np.zeros_like(m); ys,xs=np.nonzero(m); ys=ys+dy; xs=xs+dx
    k=(ys>=0)&(ys<H)&(xs>=0)&(xs<W); o[ys[k],xs[k]]=True; return o
def dil(m): return m|sh(m,1,0)|sh(m,-1,0)|sh(m,0,1)|sh(m,0,-1)
class Layer:
    def __init__(s): s.c=np.zeros((H,W,4),np.uint8); s.m=np.zeros((H,W),bool)
    def put(s,m,col): s.c[m,:3]=col; s.c[m,3]=255; s.m|=m
back,front=Layer(),Layer()
rng=np.random.default_rng(5)

def bush(Ly,cx,cy,R,n=None):
    """둥근 잎 덩이 여러 개를 겹친 수풀. 위·왼쪽이 밝고 아래가 어두움, 잎 무늬 점"""
    n=n or max(3,int(R*0.9))
    blobs=[]
    for k in range(n):
        a=rng.uniform(math.pi*1.05,math.pi*1.95) if k else 0     # 위쪽으로 봉긋
        d=rng.uniform(0.2,0.75)*R if k else 0
        blobs.append((cx+math.cos(a)*d*1.3,cy+math.sin(a)*d*0.8,rng.uniform(0.45,0.7)*R if k else R*0.75))
    m=np.zeros((H,W),bool)
    for bx,by,br in blobs: m|=disc(bx,by,br)
    m&=yy<=cy+R*0.55                                              # 밑은 평평하게
    Ly.put(dil(m)&~m&~Ly.m,OUTL); Ly.put(m,G1)
    for bx,by,br in sorted(blobs,key=lambda b:b[1]):              # 덩이마다 윗부분 밝게
        bm=disc(bx,by,br)&m
        Ly.put(bm&disc(bx-br*0.25,by-br*0.3,br*0.75),G2)
        Ly.put(bm&disc(bx-br*0.35,by-br*0.45,br*0.4),G3)
        Ly.put(bm&~disc(bx,by,br-1)&(yy>by),G0)                  # 덩이 아래 테두리 그늘 → 겹친 느낌
    Ly.put(m&~sh(m,0,-2)&(yy>cy),G0)
    # 잎 무늬 점
    ys,xs=np.nonzero(m)
    for i in rng.choice(len(ys),size=max(1,len(ys)//22),replace=False):
        y,x=ys[i],xs[i]
        if y<cy: Ly.c[y,x,:3]=G4 if rng.random()<0.5 else G3
        else: Ly.c[y,x,:3]=G0

def flower(Ly,key,cx,cy,outline=True):
    im=np.array(Image.open(os.path.join(ROOT,'assets/flowers',key,'icon.png')).convert('RGBA'))
    h,w=im.shape[:2]; x0,y0=int(cx-w/2),int(cy-h/2)
    full=np.zeros((H,W,4),np.uint8)
    full[y0:y0+h,x0:x0+w]=im
    m=full[...,3]>127
    if outline: Ly.put(dil(m)&~m&~(Ly.m&~(Ly.c[...,:3]==OUTL).all(2)|m),OUTL) if False else Ly.put(dil(m)&~m,OUTL)
    Ly.c[m]=full[m]; Ly.m|=m

# ---- 뒤 수풀 (판 뒤에서 삐져나옴)
for (x,y,R) in [(30,166,15),(52,182,13),(16,148,9),(222,166,15),(204,182,13),(238,148,9),
                (82,96,11),(70,92,8),(176,96,11),(190,94,8),(128,192,10),(104,194,8),(152,194,8)]:
    bush(back,x,y,R)
# ---- 앞 수풀 (판 아래 모서리를 살짝 가림)
for (x,y,R) in [(46,180,10),(212,180,10),(88,192,8),(168,192,8)]:
    bush(front,x,y,R)

# ---- 게임 꽃 12종 (아이콘 16x16)
KEYS=['01_salgu','02_gaenari','03_halmi','04_cheoljjuk','05_neungso','06_geumnang',
      '07_mulmang','08_dalgaebi','09_yongdam','10_baekmok','11_heukjang','12_clover']
spots=[ # (key, x, y, 앞/뒤)
 ('01_salgu',24,152,back),('02_gaenari',36,166,front),('03_halmi',14,140,back),('04_cheoljjuk',56,176,front),
 ('05_neungso',74,86,back),('06_geumnang',180,88,back),
 ('07_mulmang',232,152,back),('08_dalgaebi',218,166,front),('09_yongdam',242,140,back),('10_baekmok',200,176,front),
 ('11_heukjang',112,188,front),('12_clover',146,188,front)]
for k,x,y,Ly in spots: flower(Ly,k,x,y)

# ---- 합치기: 뒤 → 로고 → 앞, 바깥 흰 테두리
comp=np.zeros((H,W,4),np.uint8)
allm=back.m|front.m|LM
ring=dil(back.m|front.m)&~allm
comp[ring]=(255,255,255,255); comp[back.m]=back.c[back.m]; comp[LM]=logo[LM]; comp[front.m]=front.c[front.m]
for name,arr in (('bush_back.png',back.c),('bush_front.png',front.c),('title_bush.png',comp)):
    Image.fromarray(arr,'RGBA').save(os.path.join(OUT,name))
im=Image.fromarray(comp,'RGBA'); bg=Image.new('RGBA',(W,H),(110,110,118,255)); bg.alpha_composite(im)
ys,xs=np.nonzero(comp[...,3]); bb=(max(0,xs.min()-8),max(0,ys.min()-8),min(W,xs.max()+9),min(H,ys.max()+9))
bg=bg.crop(bb); bg.resize((bg.width*5,bg.height*5),Image.NEAREST).save(os.path.join(OUT,'title_bush_preview.png'))
print('ok',bb)
