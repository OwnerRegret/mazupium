# 나무 판 + 금테 UI (9-slice). 가운데는 투명 → widgets.lua 가 *_fill.png 나뭇결 타일을 깔고 테두리를 덮음
# python3 tools/gen_ui_wood.py -> assets/ui/panel.png, panel_fill.png, button*.png, button*_fill.png
import numpy as np, math, os
from PIL import Image
ROOT=os.path.join(os.path.dirname(__file__),'..'); UI=os.path.join(ROOT,'assets','ui')
def C(h): return (int(h[1:3],16),int(h[3:5],16),int(h[5:7],16),255)
T=(0,0,0,0)
OUT=C('#2A1A10'); G_HI=C('#F2C55A'); G=C('#D29A1C'); G_DK=C('#8E5E0C'); IN=C('#4A2A18')
LEAF=C('#3E8E3E'); LEAF_HI=C('#7CC24F'); LEAF_DK=C('#245C30')

def frame(n,corner,gold=(G_HI,G,G_DK),leaves=False,lip=False):
    """n x n, 바깥 1 어두운 선 → 금테(위 밝게, 아래 어둡게) → 안쪽 1 어두운 선 → 가운데 투명"""
    a=[[T]*n for _ in range(n)]
    def put(x,y,c):
        if 0<=x<n and 0<=y<n: a[y][x]=c
    r=2                                  # 둥근 모서리 크기
    for y in range(n):
        for x in range(n):
            d=min(x,y,n-1-x,n-1-y)
            cx=min(x,n-1-x); cy=min(y,n-1-y)
            if cx+cy<r-1: continue       # 모서리 깎기
            if d==0 or cx+cy==r-1: put(x,y,OUT)
            elif d<=corner//3 and corner>=6 or (d==1 and corner<6):
                put(x,y,gold[0] if (y<n/2 and y<=x and y<=n-1-x) or (x<n/2 and x<y and x<n-1-y and y<n/2) else (gold[2] if y>n/2 and n-1-y<=min(x,n-1-x) else gold[1]))
            elif d==corner//3+1 and corner>=6 or (d==2 and corner<6): put(x,y,IN)
    if leaves:                           # 네 모서리에 작은 잎
        for (x,y,fx,fy) in ((1,1,1,1),(n-2,1,-1,1),(1,n-2,1,-1),(n-2,n-2,-1,-1)):
            for dx,dy,c in ((0,0,LEAF),(fx,0,LEAF_HI),(0,fy,LEAF),(2*fx,fy*0,LEAF_DK),(fx,fy,LEAF_HI),(0,2*fy,LEAF_DK)):
                put(x+dx,y+dy,c)
    return Image.fromarray(np.array(a,np.uint8),'RGBA')

def wood(w,h,base,dk,lt,seed):
    rng=np.random.default_rng(seed); a=np.zeros((h,w,4),np.uint8); a[...]=base
    for y in range(h):
        for x in range(w):
            g=y+round(1.2*math.sin(x/w*2*math.pi*2+y*0.4))
            if g%4==0 and ((x*7+y*3)%11)>2: a[y,x]=dk
            elif g%4==2 and ((x*5+y)%13)>9: a[y,x]=lt
    return Image.fromarray(a,'RGBA')

frame(18,6,leaves=True).save(os.path.join(UI,'panel.png'))
wood(32,16,C('#7A4A32'),C('#663C28'),C('#8E5A3E'),1).save(os.path.join(UI,'panel_fill.png'))
variants={
 'button':          ((G_HI,G,G_DK),            (C('#8F563B'),C('#774330'),C('#A3664A'))),
 'button_hover':    ((C('#FFE08A'),C('#E8B030'),G), (C('#A3664A'),C('#8F563B'),C('#B87A58'))),
 'button_down':     ((G,G_DK,G_DK),            (C('#6E4330'),C('#5E3826'),C('#7A4A32'))),
 'button_disabled': ((C('#8A7A5A'),C('#6E6248'),C('#54493A')),(C('#5A4A40'),C('#4E4038'),C('#64544A'))),
 'button_active':   ((C('#FFE08A'),C('#E8B030'),G),(C('#3E7A3A'),C('#336A32'),C('#4E9446'))),
 'button_green':    ((G_HI,G,G_DK),            (C('#3F8A3A'),C('#347632'),C('#56A048'))),
 'button_green_hover':((C('#FFE08A'),C('#E8B030'),G),(C('#4E9E46'),C('#3F8A3A'),C('#6CB656'))),
}
for name,(gold,wd) in variants.items():
    frame(12,4,gold).save(os.path.join(UI,name+'.png'))
    wood(16,8,*wd,seed=len(name)).save(os.path.join(UI,name+'_fill.png'))
print('ok')
