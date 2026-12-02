# 로고 시안 2: 나무 판 결 + 판을 감싸는 굵은 나뭇가지 + 지붕 위 꽃 화관. 게임에는 아직 안 씀.
# python3 tools/gen_tree.py -> concepts/logo/title_wood.png(결만 넣은 로고), tree_back.png, tree_front.png, title_tree.png, title_tree_preview.png
import numpy as np, math, os
from PIL import Image
ROOT=os.path.join(os.path.dirname(__file__),'..'); OUT=os.path.join(ROOT,'concepts','logo')
logo=np.array(Image.open(os.path.join(ROOT,'assets/board/title_backup.png')).convert('RGBA'))
H,W=logo.shape[:2]; LM=logo[...,3]>0
def rgb(h): return np.array([int(h[i:i+2],16) for i in (1,3,5)],np.uint8)
yy,xx=np.mgrid[0:H,0:W]
def hsh(*a):
    v=0
    for k in a: v=(v*1103515245+int(k)*2654435761+12345)&0x7fffffff
    return (v>>8)%1000/1000

# ---------------- 1. 나무 판 결 ----------------
WOOD=np.all(logo[...,:3]==rgb('#8F563B'),axis=2)&LM
GR_DK, GR_LT, KNOT = rgb('#774330'), rgb('#A3664A'), rgb('#663931')
wl=logo.copy()
for y in range(H):
    for x in range(W):
        if not WOOD[y,x]: continue
        w=y+round(1.4*math.sin(x/11+y*0.21)+0.8*math.sin(x/4.3+y))
        row=w//5
        if w%5==0 and hsh(x//9,row)>0.25: wl[y,x,:3]=GR_DK
        elif w%5==2 and hsh(x//5,row,7)>0.72: wl[y,x,:3]=GR_LT
# 옹이
for (kx,ky) in [(58,148),(190,116),(205,146),(150,173)]:
    for y in range(ky-3,ky+4):
        for x in range(kx-4,kx+5):
            if 0<=x<W and 0<=y<H and WOOD[y,x]:
                d=((x-kx)/4)**2+((y-ky)/2.4)**2
                if 0.45<d<=1.0: wl[y,x,:3]=KNOT
                elif d<=0.45: wl[y,x,:3]=GR_LT if d<0.15 else GR_DK
Image.fromarray(wl,'RGBA').save(os.path.join(OUT,'title_wood.png'))

# ---------------- 2. 가지 ----------------
OUTL=rgb('#2E1A10'); BODY=rgb('#7A4A2E'); SHADOW=rgb('#56301D'); TAN=rgb('#C8925A'); TAN2=rgb('#E0B07A')
class Layer:
    def __init__(s): s.c=np.zeros((H,W,4),np.uint8); s.m=np.zeros((H,W),bool)
    def put(s,m,col): s.c[m,:3]=col; s.c[m,3]=255; s.m|=m
back,front=Layer(),Layer()
def disc(cx,cy,r): return (xx+.5-cx)**2+(yy+.5-cy)**2<=r*r
def sh(m,dx,dy):
    o=np.zeros_like(m); ys,xs=np.nonzero(m); ys=ys+dy; xs=xs+dx
    k=(ys>=0)&(ys<H)&(xs>=0)&(xs<W); o[ys[k],xs[k]]=True; return o
def dil(m): return m|sh(m,1,0)|sh(m,-1,0)|sh(m,0,1)|sh(m,0,-1)
def catmull(pts,n=30):
    P=[pts[0]]+pts+[pts[-1]]; out=[]
    for i in range(1,len(P)-2):
        p0,p1,p2,p3=[np.array(p,float) for p in P[i-1:i+3]]
        for k in range(n):
            t=k/n; out.append(0.5*((2*p1)+(-p0+p2)*t+(2*p0-5*p1+4*p2-p3)*t*t+(-p0+3*p1-3*p2+p3)*t**3))
    out.append(np.array(pts[-1],float)); return out

def branch(pts,r0,r1,front_ranges=(),seed=0,twig=False):
    path=catmull(pts); n=len(path)
    for Ly,isF in ((back,False),(front,True)):
        m=np.zeros((H,W),bool); streak=np.zeros((H,W),bool)
        for i,p in enumerate(path):
            t=i/(n-1); inF=any(a<=t<=b for a,b in front_ranges)
            if inF!=isF: continue
            r=r0+(r1-r0)*t + 0.6*math.sin(i*0.37+seed)          # 울퉁불퉁
            m|=disc(p[0],p[1],max(0.7,r))
            if r>2.2 and (i//7+seed)%3!=0:                       # 나무껍질 결 (밝은 줄)
                q=path[min(n-1,i+1)]; d=q-p; L=math.hypot(*d) or 1; nx,ny=-d[1]/L,d[0]/L
                o=-r*0.35+((i//7)%2)*r*0.5
                xi,yi=int(p[0]+nx*o),int(p[1]+ny*o)
                if 0<=xi<W and 0<=yi<H: streak[yi,xi]=True
        if not m.any(): continue
        Ly.put(dil(m)&~m&~Ly.m,OUTL)
        Ly.put(m,TAN if twig else BODY)
        if not twig:
            Ly.put(m&~sh(m,1,1)&~sh(m,0,1),SHADOW)                 # 아래쪽 그늘
            Ly.put(m&~sh(m,-1,-1)&sh(m,1,1),TAN)                    # 위쪽 빛
            Ly.put(streak&m&sh(m,0,1)&sh(m,0,-1),TAN2)
        else:
            Ly.put(m&~sh(m,0,1),BODY)
    return path

# 왼쪽 큰 가지: 판 아래 모서리를 앞으로 움켜쥐고 옆을 타고 올라감
branch([(104,186),(78,184),(54,172),(40,154),(34,134),(38,116),(50,105),(66,99)],7,2.4,front_ranges=((0.12,0.42),),seed=1)
branch([(35,138),(20,128),(12,114)],3.0,1.0,seed=2)
branch([(38,118),(24,106),(22,92)],2.6,1.0,seed=3)
branch([(46,164),(28,172),(16,170)],2.8,1.0,seed=4)
branch([(16,120),(8,124)],1.6,0.8,seed=41,twig=True)
branch([(60,101),(62,88),(56,80)],1.8,0.8,seed=5,twig=True)
# 오른쪽 큰 가지
branch([(152,186),(178,184),(202,172),(216,154),(222,134),(216,114),(204,104),(188,98)],7,2.4,front_ranges=((0.12,0.42),),seed=7)
branch([(221,136),(236,126),(244,112)],3.0,1.0,seed=8)
branch([(217,116),(232,104),(234,90)],2.6,1.0,seed=9)
branch([(208,166),(228,174),(240,172)],2.8,1.0,seed=10)
branch([(240,118),(248,122)],1.6,0.8,seed=42,twig=True)
branch([(194,100),(192,88),(198,80)],1.8,0.8,seed=11,twig=True)
# 아래 뿌리 (작은 판 아래로 엉킴)
branch([(58,176),(82,188),(108,188),(128,184),(148,188),(174,188),(198,176)],4.2,4.2,seed=13)
branch([(92,189),(86,200),(78,204)],2.2,1.0,seed=14,twig=True)
branch([(164,189),(172,200),(182,203)],2.2,1.0,seed=15,twig=True)
branch([(128,186),(126,198)],2.0,1.0,seed=16,twig=True)

# ---------------- 3. 꽃 화관 (지붕 위, 판 뒤) ----------------
FC=[rgb(h) for h in ('#E0555F','#EE7A30','#FFD23E','#5A9BF0','#62CBEA','#F07FA8')]
LEAF,LEAF_HI=rgb('#4E9E3A'),rgb('#8CCB4E')
dome=LM&(yy<104)
cx0,cy0=126,104
rng=np.random.default_rng(3)
angs=np.linspace(math.radians(-170),math.radians(-10),13)
for k,a in enumerate(angs):
    # 지붕 가장자리 바로 바깥
    r=0                                        # 지붕 가장자리 = 그 방향의 마지막 지붕 도트
    for k2 in range(1,80):
        px,py=int(cx0+math.cos(a)*k2),int(cy0+math.sin(a)*k2)
        if 0<=px<W and 0<=py<H and dome[py,px]: r=k2
    rr=r+2+rng.uniform(-0.5,1.5)
    fx,fy=cx0+math.cos(a)*rr,cy0+math.sin(a)*rr
    if fy>100: continue
    # 잎 한 장
    la=a+rng.choice([-1,1])*0.9
    lm=disc(fx+math.cos(la)*5,fy+math.sin(la)*5,2.4)
    back.put(dil(lm)&~lm&~back.m,OUTL); back.put(lm,LEAF); back.put(lm&~sh(lm,1,1),LEAF_HI)
    # 꽃 덩이 (꽃잎 3~4개 뭉치)
    col=FC[k%len(FC)]; hi=np.minimum(255,col.astype(int)+60).astype(np.uint8); dk=(col*0.75).astype(np.uint8)
    fm=np.zeros((H,W),bool); R0=rng.uniform(3.6,4.8)
    for j in range(int(rng.integers(3,5))):
        b=rng.uniform(0,2*math.pi); fm|=disc(fx+math.cos(b)*R0*0.6,fy+math.sin(b)*R0*0.6,R0*0.75)
    back.put(dil(fm)&~fm&~back.m,OUTL); back.put(fm,col); back.put(fm&~sh(fm,1,1),dk); back.put(fm&disc(fx-1,fy-1,1.3),hi)

# ---------------- 합치기 ----------------
comp=np.zeros((H,W,4),np.uint8)
allm=back.m|front.m|LM
ring=dil(back.m|front.m)&~allm
comp[ring]=(255,255,255,255); comp[back.m]=back.c[back.m]
comp[LM]=wl[LM]; comp[front.m]=front.c[front.m]
for name,arr in (('tree_back.png',back.c),('tree_front.png',front.c),('title_tree.png',comp)):
    Image.fromarray(arr,'RGBA').save(os.path.join(OUT,name))
im=Image.fromarray(comp,'RGBA')
bg=Image.new('RGBA',(W,H),(110,110,118,255)); bg.alpha_composite(im)
ys,xs=np.nonzero(comp[...,3]); bb=(max(0,xs.min()-8),max(0,ys.min()-8),min(W,xs.max()+9),min(H,ys.max()+9))
bg=bg.crop(bb); bg.resize((bg.width*5,bg.height*5),Image.NEAREST).save(os.path.join(OUT,'title_tree_preview.png'))
print('ok',bb)
