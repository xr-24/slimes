"""Generate one pixel-art atlas for the Roblox UI from the supplied ZIPs and game rigs."""
from pathlib import Path
import io, base64, zipfile, subprocess, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont

root=Path(__file__).resolve().parents[1]
out=root/'build'
out.mkdir(exist_ok=True)
folder=Path(sys.argv[1]) if len(sys.argv)>1 else Path.home()/'Downloads'
def face(file,member):
    with zipfile.ZipFile(folder/(file+'.zip')) as z:
        return z.read(member)
pixel=face('pixelsplitter','PixelSplitter-Bold.ttf')
arcade=face('karmatic_arcade','ka1.ttf')
atlas=Image.new('RGBA',(768,1024))
x=y=row=0
regions={}
def add(im,name=None):
    global x,y,row
    w,h=im.size
    if x+w>767:
        x,y,row=0,y+row+2,0
    assert y+h<1024
    rect=[x,y,w,h]
    atlas.paste(im,(x,y))
    x+=w+2
    row=max(h,row)
    if name: regions[name]=rect
    return rect

# One shared baseline per size. Trim side bearings to give narrow letters a
# natural advance. A small set of punctuation is absent from the originals.
fonts=[]
for data,size in [(pixel,11),(pixel,13),(pixel,16),(pixel,20),(arcade,20),(arcade,26)]:
    font=ImageFont.truetype(io.BytesIO(data),size)
    top,bottom=font.getbbox('AYgp0')[1::2]
    glyphs=[]
    for code in range(32,127):
        ch=chr(code)
        a,b,r,t=font.getbbox(ch)
        im=Image.new('L',(max(1,r-a+4),size*2+5))
        d=ImageDraw.Draw(im)
        d.text((2-a,2),ch,255,font)
        im=im.point(lambda v: 255 if v>=112 else 0)
        bounds=im.getbbox()
        if not bounds and code!=32 and ch in '[]<>|_-=+':
            d=ImageDraw.Draw(im)
            l,v=1,top+2
            h=bottom-top
            if ch in '[]':
                q=1 if ch=='[' else 4
                d.line([(1,v),(4,v),(q,v),(q,v+h-1),(1,v+h-1),(4,v+h-1)],255)
            elif ch in '<>':
                q=1 if ch=='<' else 5
                d.line([(6-q,v+1),(q,v+h//2),(6-q,v+h-1)],255)
            elif ch=='|': d.line((1,v,1,v+h),255)
            else: d.line((1,v+h//2,5,v+h//2),255)
            bounds=im.getbbox()
        if not bounds:
            glyphs.append([0,0,0,0,0,max(3,size//3) if code==32 else 0])
            continue
        mask=im.crop(bounds)
        tile=Image.new('RGBA',mask.size,'white')
        tile.putalpha(mask)
        glyphs.append(add(tile)+[bounds[1]-2-top,mask.width+max(1,size//10)])
    fonts.append([bottom-top,glyphs])
def shape(d,w,h,n,c,inset=0):
    a=inset
    b,r=h-1-a,w-1-a
    d.polygon([(a+n,a),(r-n,a),(r,a+n),(r,b-n),(r-n,b),(a+n,b),(a,b-n),(a,a+n)],c)
ink='#0b1020'
def panel(name,w,h):
    im=Image.new('RGBA',(w,h))
    d=ImageDraw.Draw(im)
    for a,c in enumerate([ink,'#4f6077','#222d44','#131d31']):
        shape(d,w,h,6-a,c,a)
    d.line((7,2,w-8,2),'#899bb1')
    d.line((7,h-4,w-8,h-4),'#25334c')
    for u in (6,w-8):
        for v in (5,h-7):
            d.rectangle((u,v,u+1,v+1),ink)
            d.point((u,v),'#7385a2')
    for i in range(3):
        u=w-21+i*4
        d.line((u,4,u-2,6),'#617898')
    add(im,name)
panel('Vitals',168,48)
panel('Kit',154,48)
panel('Match',224,37)
panel('Notice',194,22)
panel('Pause',53,16)

colors=['#65fbd6','#ff786e','#7ad7ff','#ffcf73']
for name,accent in zip(['You','Enemy Slime','Ally Slime','Watching'],colors):
    glyphs=fonts[1][1]
    seq=[glyphs[ord(ch)-32] for ch in name]
    width=max(116,sum(g[-1] for g in seq)+28)
    im=Image.new('RGBA',(width,43))
    d=ImageDraw.Draw(im)
    shape(d,width,35,5,ink)
    shape(d,width,35,4,accent,1)
    shape(d,width,35,3,'#10192c',2)
    pad=(width-sum(g[-1] for g in seq)-28)//2
    u=19+pad
    for x0,y0,w,h,v,adv in seq:
        if w:
            mask=atlas.crop((x0,y0,x0+w,y0+h)).getchannel('A')
            im.paste(accent,(u,5+v,u+w,5+v+h),mask)
        u+=adv
    if name in ('You','Watching'):
        d.polygon([(pad+6,7),(pad+10,10),(pad+14,7),(pad+14,10),(pad+10,14),(pad+6,10)],accent)
    elif name=='Enemy Slime':
        for k in [-1,1]:
            d.line([(pad+10+k*4,14),(pad+10-k*4,6)],accent,2)
    else:
        d.rectangle((pad+9,6,pad+11,14),accent)
        d.rectangle((pad+6,9,pad+14,11),accent)
    # Recessed gauge with a separate numeric well and quarter ticks.
    d.rectangle((6,19,81,29),'#050a15')
    d.rectangle((8,21,79,27),'#383b52')
    for u in (26,44,62):
        d.line((u,18,u,19),accent)
        d.line((u,29,u,30),accent)
    d.rectangle((84,17,width-6,30),'#0a1120')
    m=width//2
    d.polygon([(m-8,34),(m+8,34),(m,42)],ink)
    d.polygon([(m-5,34),(m+5,34),(m,39)],accent)
    add(im,name)
# A bevel, quarter dividers and a glint travel with the health fill.
for name in ['Health','Recovery']:
    im=Image.new('RGBA',(72,7))
    d=ImageDraw.Draw(im)
    for u in range(72):
        for v in range(7):
            light=[255,255,224,224,224,183,146][v]
            if u in (18,36,54): light=92
            if name=='Recovery' and (u+v)%8<3: light=light*2//3
            d.point((u,v),(light,light,light,255))
    add(im,name)
# A low split reticle keeps the tracked actor readable under overlapping rigs.
im=Image.new('RGBA',(36,8))
d=ImageDraw.Draw(im)
for side in (0,1):
    for i,c in [(0,ink),(1,'#65fbd6')]:
        pts=[(1,1),(4,1),(4,4),(9,4),(9,6),(1,6)]
        if not i: pts=[(0,0),(5,0),(5,3),(10,3),(10,7),(0,7)]
        d.polygon([(35-a if side else a,b) for a,b in pts],c)
add(im,'Brackets')
rigs=subprocess.check_output([root/'.tools/luau/luau.exe',root/'scripts/hud_portraits.luau']).decode().splitlines()
for line in rigs:
    name,hexdata=line.split()
    pose=Image.frombytes('RGBA',(76,60),bytes.fromhex(hexdata))
    tile=Image.new('RGBA',(38,38))
    d=ImageDraw.Draw(tile)
    for r,color in [(18,ink),(17,'#617591'),(16,'#2e405b'),(14,'#101829')]:
        d.ellipse((19-r,19-r,19+r,19+r),color)
    for a in (9,15,21,27): d.line((a,27,a+8,11),'#1d2940')
    tile.alpha_composite(pose,(-19,-16))
    add(tile,name)
atlas=atlas.crop((0,0,768,y+row))
atlas.save(out/'HudAtlas.png')
a=np.array(atlas).copy().view('<u4')[:,:,0]
palette,idx=np.unique(a,return_inverse=True)
assert len(palette)<4095
idx=idx.reshape(a.shape)+1
idx[1:][a[1:]==a[:-1]]=0
parts=[]
for line in idx:
    at=np.flatnonzero(np.diff(np.r_[-1,line,-1]))
    parts.append((np.diff(at)<<12)|line[at[:-1]])
tokens=np.concatenate(parts).astype('>u4').view('u1').reshape(-1,4)[:,1:].tobytes()
runs=base64.b64encode(tokens).decode()
def nums(row): return '{'+','.join(map(str,row))+'}'
source=['--!strict','-- Generated by scripts/hud.py. PixelSplitter by Manfred Klein, Karmatic Arcade by Vic Fieger.',
'local sprites: {[string]: {number}} = {']
for name,rect in regions.items(): source.append('  ["'+name+'"]='+nums(rect)+',')
source+=['}','local fonts: {{height: number, glyphs: {{number}}}} = {']
for h,letters in fonts:
    source.append('  {height='+str(h)+',glyphs={'+','.join(map(nums,letters))+'}},')
source+=['}','return {sprites=sprites,fonts=fonts,sheet={x=0,y=0,fx=1,fy=1,w=768,h='+str(atlas.height)+',',
'palette="'+palette.tobytes().hex()+'",runs="'+runs+'"}}']
code='\n'.join(source)+'\n'
assert len(code)<190000
(root/'src/client/UI/HudAtlas.luau').write_text(code)
print(atlas.size,len(code))
