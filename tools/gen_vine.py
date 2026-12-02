# 로고(assets/board/title_backup.png)를 감싸며 아래에서 자라는 덩굴 시안. 게임에는 아직 안 씀.
# python3 tools/gen_vine.py -> concepts/logo/vine_back.png, vine_front.png, title_vine.png, title_vine_preview.png
import numpy as np, math, os
from PIL import Image
ROOT=os.path.join(os.path.dirname(__file__),'..'); OUT=os.path.join(ROOT,'concepts','logo')
logo=np.array(Image.open(os.path.join(ROOT,'assets/board/title_backup.png')).convert('RGBA'))
H,W=logo.shape[:2]; LM=logo[...,3]>0
def rgb(h): return tuple(int(h[i:i+2],16) for i in (1,3,5))
OUTL=rgb('#2A1A10'); BARK=rgb('#6B4528'); BARK_HI=rgb('#94653A'); BARK_DK=rgb('#4A2E19')
LEAF=rgb('#3E8E3E'); LEAF_HI=rgb('#7CC24F'); LEAF_DK=rgb('#1E5A2B'); VEIN=rgb('#245C30')
PINK=rgb('#F4A6C0'); PINK_HI=rgb('#FFE0EA'); WHITE=rgb('#FFF6E0'); YEL=rgb('#FFD84A')
yy,xx=np.mgrid[0:H,0:W]

def catmull(pts,n=40):
    P=[pts[0]]+pts+[pts[-1]]; out=[]
    for i in range(1,len(P)-2):
        p0,p1,p2,p3=[np.array(p,float) for p in P[i-1:i+3]]
        for k in range(n):
            t=k/n
            out.append(0.5*((2*p1)+(-p0+p2)*t+(2*p0-5*p1+4*p2-p3)*t*t+(-p0+3*p1-3*p2+p3)*t**3))
    out.append(np.array(pts[-1],float)); return out

class Layer:
    def __init__(s): s.c=np.zeros((H,W,4),np.uint8); s.m=np.zeros((H,W),bool)
    def put(s,m,col): s.c[m]=(*col,255); s.m|=m
layers={'back':Layer(),'front':Layer()}
def disc(cx,cy,r): return (xx+.5-cx)**2+(yy+.5-cy)**2<=r*r
def sh(m,dx,dy):
    o=np.zeros_like(m); ys,xs=np.nonzero(m); ys=ys+dy; xs=xs+dx
    k=(ys>=0)&(ys<H)&(xs>=0)&(xs<W); o[ys[k],xs[k]]=True; return o
def dil(m): return m|sh(m,1,0)|sh(m,-1,0)|sh(m,0,1)|sh(m,0,-1)

def side(x,y):   # 판(plaque) 위로 지나가면 앞, 둥근 지붕 쪽은 뒤
    return 'front' if (y>=100 and LM[min(H-1,int(y)),min(W-1,int(x))]) else 'back'

def stem(pts,r0,r1):
    path=catmull(pts); n=len(path)
    seg={'back':np.zeros((H,W),bool),'front':np.zeros((H,W),bool)}
    for i,p in enumerate(path):
        r=r0+(r1-r0)*(i/(n-1)); seg[side(*p)]|=disc(p[0],p[1],r)
    for k,L in layers.items():
        m=seg[k]
        if not m.any(): continue
        L.put(dil(m)&~m&~L.m,OUTL); L.put(m,BARK)
        L.put(m&~sh(m,1,0),BARK_HI)          # 왼쪽 빛
        L.put(m&~sh(m,-1,0)&~sh(m,0,-1),BARK_DK)
    return path

def leaf(cx,cy,ang,Lng,wd):
    k=side(cx,cy); Ly=layers[k]
    a=ang; u=(xx+.5-cx)*math.cos(a)+(yy+.5-cy)*math.sin(a); v=-(xx+.5-cx)*math.sin(a)+(yy+.5-cy)*math.cos(a)
    q=np.clip(1-((2*u-Lng)/Lng)**2,0,None)
    m=(u>=0)&(u<=Lng)&(np.abs(v)<=wd/2*q**0.7+.35)
    Ly.put(dil(m)&~m&~Ly.m,OUTL); Ly.put(m,LEAF); Ly.put(m&(v<-0.3),LEAF_HI); Ly.put(m&(v>wd*0.25),LEAF_DK)
    Ly.put(m&(np.abs(v)<0.55)&(u>1)&(u<Lng-1.5),VEIN)

def flower(cx,cy,col=PINK,hi=PINK_HI):
    Ly=layers[side(cx,cy)]
    m=np.zeros((H,W),bool)
    for dx,dy in [(0,-1),(1,0),(0,1),(-1,0)]: m|=disc(cx+dx*1.6,cy+dy*1.6,1.3)
    Ly.put(dil(m)&~m&~Ly.m,OUTL); Ly.put(m,col); Ly.put(m&disc(cx-1,cy-1,1.6),hi); Ly.put(disc(cx,cy,0.9),YEL)

def curl(x,y,ang,r=4,turns=1.3,dirn=1):
    Ly=layers[side(x,y)]; m=np.zeros((H,W),bool)
    for k in range(80):
        t=k/79; th=ang+dirn*t*turns*2*math.pi; rr=r*(1-t*0.8)
        cx=x+math.cos(ang+dirn*math.pi/2)*r; cy=y+math.sin(ang+dirn*math.pi/2)*r
        px=cx-math.cos(th+dirn*math.pi/2)*rr; py=cy-math.sin(th+dirn*math.pi/2)*rr
        m[int(py)%H,int(px)%W]=True
    Ly.put(dil(m)&~m&~Ly.m,OUTL); Ly.put(m,LEAF_HI if False else BARK_HI)

def dress(path,every,start,size0,size1,flowers=(),seed=0):
    rng=np.random.default_rng(seed); n=len(path); s=1
    acc=0; i=start
    while i<n-6:
        p=path[i]; q=path[min(n-1,i+3)]; d=q-p; a=math.atan2(d[1],d[0])
        t=i/n; size=size0+(size1-size0)*t
        leaf(p[0],p[1],a+s*1.05+rng.uniform(-.2,.2),size,size*0.55)
        s=-s; i+=every+int(rng.integers(-2,3))
    for f in flowers:
        p=path[int(f*(n-1))]; flower(p[0],p[1])

# ---- 덩굴 경로 (256 도트 좌표). 판: x39~216 y103~162, 지붕: x70~177 y66~103, 작은 판: y162~179
L=stem([(72,258),(60,230),(44,204),(36,182),(40,166),(50,152),(40,136),(32,120),(40,108),(54,104),(68,96),(76,82),(90,68),(106,60),(118,62)],3.2,0.8)
R=stem([(184,258),(198,230),(214,204),(222,182),(216,164),(206,154),(218,138),(224,122),(214,108),(202,104),(186,97),(176,84),(164,70),(148,60),(136,62)],3.2,0.8)
S1=stem([(104,258),(100,228),(90,204),(78,190),(76,180),(86,172)],2.0,0.7)
S2=stem([(152,258),(158,230),(168,206),(178,190),(178,180),(168,172)],2.0,0.7)
dress(L,11,90,9,6,flowers=(0.42,0.7),seed=1); dress(R,11,96,9,6,flowers=(0.47,0.74),seed=2)
dress(S1,9,70,7,5,seed=3); dress(S2,9,74,7,5,seed=4)
def tip(path,dirn):
    p=path[-1]; q=path[-4]; a=math.atan2(p[1]-q[1],p[0]-q[0]); curl(p[0],p[1],a,3.5,1.25,dirn)
tip(L,1); tip(R,-1); tip(S1,1); tip(S2,-1)
for p in [L[int(len(L)*0.83)],R[int(len(R)*0.86)]]: flower(p[0]+3,p[1]-4,WHITE,(255,255,255))

def img(c): return Image.fromarray(c,'RGBA')
back,front=layers['back'],layers['front']
img(back.c).save(os.path.join(OUT,'vine_back.png')); img(front.c).save(os.path.join(OUT,'vine_front.png'))
# 합치기: 뒤 덩굴 → 로고 → 앞 덩굴, 바깥에 로고처럼 흰 테두리 한 겹
comp=np.zeros((H,W,4),np.uint8)
allm=back.m|front.m|LM
ring=dil(back.m|front.m)&~allm
comp[ring]=(255,255,255,255); comp[back.m]=back.c[back.m]
comp[LM]=logo[LM]; comp[front.m]=front.c[front.m]
im=img(comp); im.save(os.path.join(OUT,'title_vine.png'))
bg=Image.new('RGBA',(W,H),(172,172,182,255)); bg.alpha_composite(im); bg.resize((W*4,H*4),Image.NEAREST).save(os.path.join(OUT,'title_vine_preview.png'))
print('ok')
