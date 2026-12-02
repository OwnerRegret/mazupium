# 로고 시안 생성기 (게임에는 아직 적용 안 함). python3 tools/gen_logo.py -> concepts/logo/
import numpy as np, math, os, random
from PIL import Image, ImageDraw, ImageFont
ROOT=os.path.join(os.path.dirname(__file__),'..'); OUT=os.path.join(ROOT,'concepts','logo'); os.makedirs(OUT,exist_ok=True)
W,H,S=256,168,5
cv=np.zeros((H,W,4),np.uint8)
def rgb(h): h=h.lstrip('#'); return tuple(int(h[i:i+2],16) for i in (0,2,4))
DK=rgb('#1E4D2B'); GR=rgb('#3E8E3E'); GL=rgb('#7CC24F'); GD=rgb('#E0A526'); GY=rgb('#FFD84A'); CR=rgb('#FFF3C4')
def blank(): return np.zeros((H,W),bool)
def put(m,c,a=255):
    cv[m]=(*c,a)
def sh(m,dx,dy):
    o=np.zeros_like(m); ys,xs=np.nonzero(m); ys=ys+dy; xs=xs+dx
    k=(ys>=0)&(ys<m.shape[0])&(xs>=0)&(xs<m.shape[1]); o[ys[k],xs[k]]=True; return o
def dil(m,n,oct_=True):
    for i in range(n):
        a=m|sh(m,1,0)|sh(m,-1,0)|sh(m,0,1)|sh(m,0,-1)
        if oct_ and i%2==1: a=a|sh(m,1,1)|sh(m,-1,1)|sh(m,1,-1)|sh(m,-1,-1)
        m=a
    return m
def circle(cx,cy,r):
    y,x=np.mgrid[0:H,0:W]; return (x+.5-cx)**2+(y+.5-cy)**2<=r*r
def ring(cx,cy,r,t=1):
    return circle(cx,cy,r+t/2)&~circle(cx,cy,r-t/2)
def line(p,q,t=1):
    m=Image.new('L',(W,H),0); ImageDraw.Draw(m).line([p,q],fill=255,width=t); return np.array(m)>127
def poly(pts):
    m=Image.new('L',(W,H),0); ImageDraw.Draw(m).polygon(pts,fill=255); return np.array(m)>127
def blit(img,x,y,outline=None):
    a=np.array(img.convert('RGBA')); h,w=a.shape[:2]
    full=np.zeros((H,W,4),np.uint8)
    y0,x0=max(0,y),max(0,x); y1,x1=min(H,y+h),min(W,x+w)
    full[y0:y1,x0:x1]=a[y0-y:y1-y,x0-x:x1-x]
    m=full[...,3]>127
    if outline: put(dil(m,1,False)&~m,outline)
    cv[m]=full[m]
def flip(img): return img.transpose(Image.FLIP_LEFT_RIGHT)
def A(p): return Image.open(os.path.join(ROOT,'assets',p))
def leaf(cx,cy,L,wd,deg,col=GR,hi=GL):
    y,x=np.mgrid[0:H,0:W]; a=math.radians(deg)
    u=(x+.5-cx)*math.cos(a)+(y+.5-cy)*math.sin(a); v=-(x+.5-cx)*math.sin(a)+(y+.5-cy)*math.cos(a)
    m=(np.abs(u)<=L/2)&(np.abs(v)<=wd/2*(1-(2*u/L)**2)**.8+.3)
    put(dil(m,1,False)&~m,DK); put(m,col); put(m&(v<-.2),hi); put(m&(np.abs(v)<.6)&(np.abs(u)<L/2-1),DK)
def petal_flower(cx,cy,r,col,hi,center=GY,n=5,rot=0):
    for i in range(n):
        a=rot+i*2*math.pi/n; px,py=cx+math.cos(a)*r*.62,cy+math.sin(a)*r*.62
        m=circle(px,py,r*.52); put(dil(m,1,False)&~m,DK) if False else None
    allm=blank()
    for i in range(n): a=rot+i*2*math.pi/n; allm|=circle(cx+math.cos(a)*r*.62,cy+math.sin(a)*r*.62,r*.52)
    put(dil(allm,1,False)&~allm,DK); put(allm,col)
    for i in range(n): a=rot+i*2*math.pi/n; put(circle(cx+math.cos(a)*r*.7,cy+math.sin(a)*r*.7-.4,r*.28)&allm,hi)
    put(circle(cx,cy,max(1.2,r*.28)),center)
def sparkle(cx,cy,r,col=CR):
    put(line((cx-r,cy),(cx+r,cy))|line((cx,cy-r),(cx,cy+r)),col); put(circle(cx,cy,1.2),(255,255,255))
def grapes(cx,cy,col1,col2):
    pts=[(0,0),(-4,2),(4,2),(-2,5),(2,5),(0,8),(-6,5),(6,5),(0,3)]
    m=blank()
    for dx,dy in pts: m|=circle(cx+dx,cy+dy,2.6)
    put(dil(m,1,False)&~m,DK); put(m,col1)
    for dx,dy in pts: put(circle(cx+dx-.7,cy+dy-.7,1)&m,col2)

# ---- 1. 햇살 + 배지 ----
CX,CY,R=128,70,50
rays=blank()
for i,ang in enumerate(range(-160,-19,20)):
    a=math.radians(ang); L=(10 if i%2==0 else 6); r0=R+7
    p=(CX+math.cos(a)*r0,CY+math.sin(a)*r0); q=(CX+math.cos(a)*(r0+L),CY+math.sin(a)*(r0+L))
    rays|=line(p,q,3)
put(dil(rays,1,False)&~rays,DK); put(rays,GY)
badge=circle(CX,CY,R+3)
put(badge,DK); put(circle(CX,CY,R+1),GD); put(circle(CX,CY,R-1),GR)
yy,xx=np.mgrid[0:H,0:W]
put(circle(CX,CY,R-1)&(yy>CY+8)&((xx+yy)%2==0),DK)           # 아래쪽 점 음영
fol=blank()
for dx,dy in [(0,0)]+[(math.cos(k*math.pi/3)*17,math.sin(k*math.pi/3)*17) for k in range(6)]:
    fol|=ring(CX+dx,CY+dy,17,1)
put(fol&circle(CX,CY,R-3),(190,230,140))
put(ring(CX,CY,R-3,1),GD)
# ---- 2. 핀 ----
put(line((CX,CY-R-1),(CX,CY-R+12),2),(120,120,135)); put(circle(CX,CY-R-6,5)&True,DK); put(circle(CX,CY-R-6,4),GY); put(circle(CX-1,CY-R-7,1.5),(255,255,255))
# ---- 3. 뒤쪽 잎/꽃 ----
for (x,y,L,w,d) in [(40,92,18,8,-30),(30,104,16,7,20),(54,110,16,7,60),(216,92,18,8,210),(226,104,16,7,160),(202,110,16,7,120),(60,70,14,6,-70),(196,68,14,6,250)]: leaf(x,y,L,w,d)
grapes(214,96,(150,130,220),(205,190,250))
# ---- 4. 글자 ----
fnt=ImageFont.truetype(os.path.join(ROOT,'font','Galmuri11.ttf'),33)
def glyph(ch):
    im=Image.new('L',(64,64),0); d=ImageDraw.Draw(im); d.fontmode='1'; d.text((14,10),ch,font=fnt,fill=255); return np.array(im)>127
def rot(m,deg):
    n=m.shape[0]; big=np.kron(m,np.ones((4,4),bool)); N=n*4; a=math.radians(deg); c=N/2
    y,x=np.mgrid[0:N,0:N]; dx,dy=x+.5-c,y+.5-c
    sx=np.floor(dx*math.cos(a)+dy*math.sin(a)+c).astype(int); sy=np.floor(-dx*math.sin(a)+dy*math.cos(a)+c).astype(int)
    ok=(sx>=0)&(sy>=0)&(sx<N)&(sy<N); r=np.zeros((N,N),bool); r[ok]=big[sy[ok],sx[ok]]
    return r.reshape(n,4,n,4).sum((1,3))>=8
T=blank(); X0=128-72-14; offs=[(0,3,-3),(1,-4,2),(2,1,-2),(3,-3,3)]
for i,dy,deg in offs:
    g=rot(glyph('마주피움'[i]),deg) if deg else glyph('마주피움'[i]); ys,xs=np.nonzero(g); ys=ys+82-32+dy; xs=xs+X0+i*36
    k=(ys>=0)&(ys<H)&(xs>=0)&(xs<W); T[ys[k],xs[k]]=True
put(dil(sh(T,0,3),4)&~T,(15,45,25),120)        # 그림자
o3=dil(T,4); o2=dil(T,2)
put(o3,DK); put(o2,GD); put(dil(T,1),(255,226,140)) if False else None
put(T,CR)
up=T&~sh(T,0,1); dn=T&~sh(T,0,-1); dn2=T&~sh(T,0,-2)&~dn
put(dn,(236,200,112)); put(up,(255,255,240))
# ---- 5. 앞쪽 꽃/잎 ----
for (x,y,L,w,d) in [(70,118,18,8,200),(188,118,18,8,-20),(46,86,14,6,-100),(206,84,14,6,-80)]: leaf(x,y,L,w,d)
blit(A('flowers/01_salgu/small.png'),30,98,DK)
blit(A('flowers/10_baekmok/small.png'),44,82,DK)
blit(A('flowers/05_neungso/small.png'),206,100,DK)
blit(A('flowers/07_mulmang/small.png'),222,78,DK)
petal_flower(170,50,7,(255,150,190),(255,205,225),GY)   # 움 위에 얹힌 분홍 꽃
leaf(163,56,10,5,150); leaf(178,56,10,5,30)
# ---- 6. 이름판 ----
px0,px1,py0,py1=84,172,130,148
pl=poly([(px0+3,py0),(px1-3,py0),(px1,py0+3),(px1,py1-3),(px1-3,py1),(px0+3,py1),(px0,py1-3),(px0,py0+3)])
put(dil(pl,2),GD); put(dil(pl,1),DK) if False else None
put(dil(pl,1),DK); put(pl,rgb('#245C30'))
put(ring(0,0,0)) if False else None
f2=ImageFont.truetype(os.path.join(ROOT,'font','Galmuri11.ttf'),11)
t=Image.new('L',(W,H),0); d=ImageDraw.Draw(t); d.fontmode='1'
txt='Mazupium'; wtot=len(txt)*7-1; x=128-wtot/2
for c in txt: d.text((round(x),py0+3),c,font=f2,fill=255); x+=7
tm=np.array(t)>127; put(sh(tm,0,1),DK); put(tm,CR)
leaf(px0+7,py0+9,8,4,-30); leaf(px1-7,py0+9,8,4,210)
# ---- 7. 나비, 꽃잎, 반짝이 ----
b0=A('garden/butterfly_0.png'); b1=A('garden/butterfly_1.png')
def tint(im,c,c2):
    a=np.array(im.convert('RGBA')).astype(int); l=a[...,:3].sum(2)
    a[...,:3]=np.where((l>600)[...,None],c,np.where((l>200)[...,None],c2,a[...,:3])); return Image.fromarray(a.astype(np.uint8))
b0=tint(b0.resize((18,14),Image.NEAREST),(255,170,40),(230,110,30)); b1=tint(b1.resize((18,14),Image.NEAREST),(120,190,255),(70,120,220))
blit(b0,50,30,DK); blit(flip(b1),190,26,DK)
for cx,cy in [(100,22),(34,62),(228,56),(150,16)]: sparkle(cx,cy,3 if (cx+cy)%2 else 2)
for (x,y,a) in [(212,34,30),(238,66,-20),(24,124,10),(236,128,50),(90,12,0)]:
    leaf(x,y,6,4,a,(255,170,200),(255,215,230))
# 나비 꼬리(점선)
for i in range(6): put(circle(62-i*5,46+i*3+(i%2),0.9),(255,255,255),200)
# ---- 저장 ----
im=Image.fromarray(cv,'RGBA'); im.save(os.path.join(OUT,'logo_1x.png'))
big=im.resize((W*S,H*S),Image.NEAREST); big.save(os.path.join(OUT,'logo.png'))
g=Image.new('RGBA',big.size,(172,172,182,255)); g.alpha_composite(big); g.save(os.path.join(OUT,'logo_preview.png'))
print('ok')
