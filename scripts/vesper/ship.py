"""Build the Vesper game layers at 2 world units per pixel. The only bitmap input is collision data."""
from pathlib import Path
from PIL import Image, ImageDraw
import math, random, json, numpy as np
from math import sin,cos,pi,sqrt
ROOT=Path(__file__).resolve().parents[2]
OUT=ROOT/'assets/ctf_vesper'
BUILD=ROOT/'build'
BUILD.mkdir(exist_ok=True)
data=json.loads(Path(__file__).with_name('conflict.json').read_text())
mask=np.array(Image.open(OUT/'walkmask.png').convert('RGBA'))[:,:,3]!=0
solid=mask.repeat(3,0).repeat(3,1)
H,W=solid.shape
R=random.Random(72391)
rand,choose=R.randint,R.choice
def sheet(w=W,h=H):
    global im,d
    im=Image.new('RGBA',(w,h))
    d=ImageDraw.Draw(im)
    return im
def col(c): return '#'+c if isinstance(c,str) else c
def rect(x,y,r,b,c):
    d.rectangle((int(x),int(y),int(r),int(b)),col(c))
def line(points,c,w=1):
    d.line(points,col(c),w)
def poly(points,c):
    d.polygon(points,col(c))
def oval(x,y,rx,ry,c):
    d.ellipse((x-rx,y-ry,x+rx,y+ry),col(c))
def box(x,y,r,b,z,c):
    poly([(x+z,y),(r-z,y),(r,y+z),(r,b-z),(r-z,b),(x+z,b),(x,b-z),(x,y+z)],c)
def lamp(x,y,w,c='a4fae1'):
    rect(x-w,y-1,x+w,y+1,'0e1829')
    rect(x-w+1,y,x+w-1,y,c)
def cable(x,y,r,b,dip,c,w=1):
    line([(round(x+(r-x)*i/48),round(y+(b-y)*i/48+dip*sin(i*pi/48))) for i in range(49)],c,w)
def star(x,y,s,c):
    rect(x-s,y,x+s,y,c)
    rect(x,y-s,x,y+s,c)
    if s>=3: rect(x-1,y-1,x+1,y+1,c)
def dots(x,y,n,dx,c):
    for k in range(n): rect(x+k*dx,y,x+k*dx+1,y+1,c)
def ships(x,y,size,base,accent):
    def shape(pts,c):
        poly([(x+a*size,y+b*size) for a,b in pts],c)
    shape([(-29,-4),(-12,-5),(-8,-10),(0,-10),(7,-5),(22,-4),(33,-1),(14,2),(7,6),(-11,6),(-17,3),(-26,3)],base)
    shape([(-23,-4),(8,-4),(31,-1),(1,-2)],accent)
    shape([(-11,3),(-6,13),(-5,4)],base)
    shape([(-21,-4),(-30,-14),(-15,-3)],base)
    for i in [-2,2]: line([(x-40*size,y+i*size),(x-25*size,y+i*size)],accent,max(1,int(size)))
    dots(x-6*size,y,4,max(3,round(3*size)),accent)
# A centered SGG parallax texture scrolls by 1/factor^2 of camera displacement.
sw,sh=1024,704
layers=[]
def layer(factor,fy=None):
    layers.append((sheet(sw,sh),factor,fy or factor))
layer(7)
for y in range(sh):
    rect(0,y,sw,y,['121328','171632','1b193b','201d43','262049','302350','3d2956','492d59','5c355e','714266','885366'][min(10,max(0,(y-38)//48))])
# Subtle star dust and long, wind-torn banks of nebula.
for k in range(490):
    x=rand(0,sw)
    y=int(405-x*.24+22*sin(x*.02)+R.gauss(0,32))
    w=rand(6,64)
    poly([(x-w,y+4),(x,y-rand(2,9)),(x+w,y-8),(x+15,y+1)],choose(['352356','302350','432659','3c2858']))
for _ in range(1550):
    x,y=rand(0,sw),rand(0,sh)
    star(x,y,choose([0]*29+[1,2,3]),choose(['52517c','726490','c1b4d1','8baed0','ffd6a6']))
layer(4)
for x,y,r in [(725,205,25),(330,342,13),(252,147,6)]:
    oval(x,y,r,r,'b47b94')
    oval(x-1,y+2,r-1,r-1,'80547d')
    oval(x-4,y+4,r-4,r-4,'493964')
    oval(x+r//3,y-r//2,max(1,r//6),max(1,r//8),'986681')
for _ in range(44):
    x,y=rand(0,sw),rand(150,420)
    line([(x,y),(x+rand(3,14),y-3)],'61507a')
# Gas giant. Sample a tilted banded sphere and its inclined ring plane.
layer(2.24,2.4)
Y,X=np.indices((sh,sw))
x,y=X-489,Y-241
u,v=x*.958-y*.287,y*.958+x*.287
rr=np.hypot(u,v)
ringDist=np.hypot(u,v*5.3)
for lim,c in [(226,'64577c'),(220,'b68895'),(215,'785879'),(212,'e4ac9c'),(208,'ad7590'),(197,None),(190,'886387'),(185,'bb8095'),(181,None),(170,'65567c'),(161,None)]:
    a=np.asarray(im).copy()
    a[ringDist<lim]=list(bytes.fromhex(c+'ff')) if c else [0]*4
    im.paste(Image.fromarray(a))
ring=np.asarray(im).copy()
a=ring.copy()
radius=106
z=np.sqrt(np.maximum(0,radius**2-rr**2))
lat=v+.16*z+2*np.sin(u/17+v*.2)+1.3*np.cos(u/8+v*.5)
band=(np.sin(lat*.13)+.48*np.sin(lat*.44)+.28*np.cos(lat*1.7)+.3*np.sin(u*.029+lat*.19))
light=(-v*.8+u*.5+z*.36)/radius
colors=['2b2453','352b65','40377a','454987','47619c','4f81ab','63aabb','83c8c7','b7e1d2']
idx=np.clip(np.floor(3.1+light*3.9+band*.72),0,len(colors)-1)
for i,c in enumerate(colors): a[(idx==i)&(rr<=radius)]=list(bytes.fromhex(c+'ff'))
for border,c,minlight in [(4,'94d7cd',.24),(2,'def5cf',.38),(1,'77aebb',-.12)]:
    a[(rr>radius-border)&(rr<=radius)&(light>minlight)]=list(bytes.fromhex(c+'ff'))
front=(v>0)&(ring[:,:,3]>0)
a[front]=ring[front]
im.paste(Image.fromarray(a))
del a,ring
layer(1.85)
for x,y,s in [(235,269,1.1),(334,194,.55),(700,316,1.5),(770,297,.61),(823,331,.4),(550,399,.72),(205,405,.63)]:
    ships(x,y,s,'302745','926881')
# Far hull seen through the hangar openings.
layer(1.55)
for k in range(22):
    x=k*51
    y=rand(369,475)
    rect(x,y,x+51,sh,'342643')
    for _ in range(5):
        a=x+rand(0,50)
        rect(a,y-rand(2,26),a+rand(2,9),y,'342643')
    rect(x+30,y-52,x+31,y,'342643')
    star(x+30,y-52,1,'e78187')
    for j in range(4): dots(x+5,y+6+j*5,rand(1,10),4,choose(['694560','b46e79']))
for x,y,s in [(384,361,1.55),(655,389,.9),(939,359,1.25)]: ships(x,y,s,'28233e','93607a')
layer(1.33)
for x in [44,190,852,992]:
    box(x-21,192,x+21,580,16,'25233e')
    poly([(x-5,213),(x+3,129),(x+5,218)],'25233e')
    for j in range(3):
        box(x-32,241+j*18,x+32,254+j*18,6,'343152')
        lamp(x,247+j*18,18,'659dab')
    rect(x-8,320,x+8,540,'161e36')
    rect(x-1,320,x+1,540,'44647b')
    cable(x,308,x+145,332,55,'26233c',3)
    cable(x,308,x+145,332,66,'26233c')
layer(1.13)
for x in range(0,sw,112):
    box(x,505,x+108,sh,9,'1b2139')
    for i in range(3):
        rect(x+12,520+6*i,x+97,522+6*i,'323250')
    rect(x+18,481,x+23,505,'24243e')
    lamp(x+20,482,3,'e99278')
line([(0,490),(sw,490)],'1f243d',3)
for i,(art,_,_) in enumerate(layers): art.save(OUT/f'bg_layer{i}.png')

# Back walls, vista openings, under-deck machinery.
back=sheet()
ink='111424'
seam='1b1d32'
metal='3d4054'
brass='ac6853'
mint='78e5cc'
def rib(x,y,r,b,width=8):
    line([(x,y),(r,b)],ink,width+4)
    line([(x,y),(r,b)],'515367',width)
    line([(x,y),(r,b)],'31354a',max(1,width-3))
def portal(x,y,w,h):
    # Heavy chamfered window surround with an inset rubber seal.
    for i,c in [(0,ink),(2,'47485f'),(5,'28283f'),(9,'151a2d'),(11,'616079'),(12,(0,0,0,0))]:
        box(x+i,y+i,x+w-i,y+h-i,18-i//2,c)
    for u in range(x+82,x+w-26,106):
        rib(u,y+3,u-18,y+h-3,5)
    for u in range(x+19,x+w-18,13):
        rect(u,y+5,u+1,y+6,ink)
def wall(x,y,r,b):
    rect(x,y,r,b,'2d2d45')
    for q in range(x,r-30,58):
        edge=min(r,q+56)
        rect(q,y,edge,b,'414057')
        rect(q+1,y,q+2,b,'525065')
        for u in range(y+7,b-24,57):
            rect(q+5,u,edge-4,u+1,'34334b')
            dots(q+7,u+5,2,4,'28293e')
            line([(edge-4,u+5),(edge-4,u+19),(edge-9,u+24)],'34354b')
    rect(x,b-22,r,b,seam)
    rect(x,b-24,r,b-23,'676078')
    rect(x,y,r,y+12,'252538')
    rect(x,y+13,r,y+15,'4e5068')
def vent(x,y,w,h):
    box(x,y,x+w,y+h,3,'575169')
    box(x+1,y+1,x+w-1,y+h-1,2,ink)
    for j in range(y+3,y+h-1,4): rect(x+3,j,x+w-3,j+1,'38394c')
def rail(x,y,r):
    for xx in range(x,r,22):
        rect(xx,y-16,xx+2,y,seam)
    rect(r-2,y-16,r,y,seam)
    for h in [7,16]:
        rect(x,y-h,r,y-h+1,'1e2335')
        rect(x,y-h-1,r,y-h-1,'777284')
def conduit(x,y,r,b):
    for i in [0,9]:
        pts=[(x,y+i),(r-23,y+i),(r-i,b-19),(r-i,b)]
        line(pts,ink,8)
        line(pts,'635671',5)
        line(pts,'3e3d56',3)
        for j in range(x+13,r-28,29): rect(j,y+i-4,j+3,y+i+4,'262337')
# Symmetric ship crest. Explicit pixel rows keep the pupil and negative
# space intact even on the smallest airlocks.
crest = (
    ".......#.......",
    "......###......",
    ".....#####.....",
    "..#...###...#..",
    ".###...#...###.",
    "###..#####..###",
    ".#..#######..#.",
    "...###...###...",
    "..###.#.#.###..",
    "..###.#.#.###..",
    "...###...###...",
    "....#######....",
    ".....#####.....",
    "......###......",
    ".......#.......",
)
def glyph(x,y,s,c):
    z=max(1,int((s+2)//8))
    for j,row in enumerate(crest):
        for i,ch in enumerate(row):
            if ch=='#':
                u,v=x-15*z//2+i*z,y-15*z//2+j*z
                rect(u,v,u+z-1,v+z-1,c)
def door(x,y,w,h,accent):
    # Pressure frame, paired shutters and an inset round iris. Keep the
    # sill flush to the floor so it doesn't bleed into the service duct.
    under=im.crop((x-w,y,x+w+1,y+11))
    top=y-h
    for i,c in [(0,'19182c'),(2,'676073'),(3,'423f54'),(6,'181a2d'),(9,'555165'),(10,'27283d')]:
        box(x-w+i,top+i,x+w-i,y+10,13-i//2,c)
    im.paste(under,(x-w,y))

    cy=top+h//2+1
    for side in [-1,1]:
        u=x+side*(w-4)
        rect(u-2,top+18,u+2,y-5,ink)
        rect(u-1,top+20,u+1,top+27,accent)
        for d0 in range(top+31,y-7,6): rect(u-1,d0,u+1,d0+2,'666174')
        a=x+side*(w-12)
        poly([(x+side,top+12),(a-side*7,top+12),(a,top+19),(a,y-4),(x+side,y-4)],'39384c')
        line([(a,y-4),(a,y-11),(a-side*6,y-17)],'222439',2)
        line([(x+side*4,top+13),(a-side*7,top+13)],'655b67')
    rect(x-1,top+11,x+1,y-3,ink)
    r=min(15,w-10)
    for rad,c in [(r,'141526'),(r-2,'686076'),(r-3,'262438'),(r-5,'111628')]:
        box(x-rad,cy-rad,x+rad,cy+rad,rad//2,c)
    glyph(x,cy,8,accent)
    lamp(x,top+6,min(14,w-15),accent)
    rect(x-w,y-3,x+w,y-1,ink)
    rect(x-w+2,y-3,x+w-2,y-3,'595265')
def pod(x,y,s,accent):
    # Specimen suspended in a viewing tube.
    def B(x1,y1,x2,y2,z,c): box(x+x1*s,y+y1*s,x+x2*s,y+y2*s,z*s,c)
    B(-18,-71,18,4,9,ink)
    B(-15,-68,15,1,7,'4a5366')
    B(-13,-62,13,-5,6,'183347')
    B(-11,-58,11,-10,4,'205265')
    B(-8,-50,9,-13,6,'2d7778')
    for i in range(6):
        a=x+rand(-9,9)*s
        b=y-rand(17,54)*s
        oval(a,b,s,s,accent)
    oy=y-29*s
    oval(x,oy,7*s,9*s,'123c47')
    for k in [-1,0,1]:
        cable(x+k*4*s,oy+4*s,x+(k*6-1)*s,oy+12*s,2,'154451',max(1,int(2*s)))
    oval(x,oy-3*s,3*s,3*s,accent)
    B(-11,-52,-10,-24,0,'83cdbf')
    for h in [-65,-7]:
        B(-19,h-4,19,h+4,3,'202335')
        B(-13,h-1,13,h+1,0,accent)
def console(x,y):
    box(x-14,y-29,x+14,y,4,'1a1d31')
    rect(x-12,y-26,x+12,y-14,'324659')
    for k in range(3): rect(x-10,y-24+k*4,x+rand(-4,9),y-23+k*4,'70bdb6')
    dots(x-9,y-9,5,4,'dc956b')
def beacon(x,y):
    rect(x-1,y-22,x+1,y,ink)
    rect(x-4,y-20,x+4,y-15,'7d485a')
    lamp(x,y-20,4,'ffc681')
def truss(x,y,r,b):
    for k in range(x,r-15,24):
        line([(k,y),(k+23,b),(k+23,y),(k,b),(k,y)],seam,4)
        line([(k,y),(k+23,b),(k+23,y),(k,b)],'575871',1)
    rib(x,y,r,y,5)
    rib(x,b,r,b,4)
# Lower maintenance corridor, mostly open to the starboard chasm.
wall(0,357,1050,655)
wall(1170,357,1872,636)
wall(1000,320,1230,694)
for x,y,w,h in [(4,385,184,78),(227,405,128,81),(333,470,211,134),(704,507,184,103),(1300,492,207,102),(1549,488,142,114),(1734,419,129,146)]:
    portal(x,y,w,h)
for x in [221,326,548,692,888,1283,1520,1696,1865]:
    rib(x,372,x,656,12)
for x,y,r,b in [(20,422,200,465),(565,532,692,587),(746,514,941,557),(1297,524,1350,576),(1630,520,1703,617)]:
    conduit(x,y,r,b)
for x,y,r in [(22,441,173),(287,460,327),(731,621,899),(1338,621,1488),(1763,588,1860)]:
    rail(x,y,r)
for x,y in [(752,616),(832,619),(1423,598),(578,617),(1680,620),(1250,674)]:
    pod(x,y,1.05,'6ed4b6')
for x,y in [(777,621),(141,440),(1598,480),(1258,663),(306,475)]: console(x,y)
for x,y,r,b,h in [(0,390,200,390,23),(218,383,367,403,21),(708,496,928,507,36),(1285,490,1502,495,42),(1546,503,1680,503,25),(1335,520,1512,571,56),(1727,440,1858,400,78)]:
    cable(x,y,r,b,h,ink,2)
    cable(x,y+3,r,b+2,h*.72,'212138')
# Bow and stern. Silhouettes and the observation glass frame the zero-G upper crossing.
wall(0,129,612,386)
wall(1620,0,2228,417)
for x,y,w,h in [(12,151,275,84),(400,167,188,102),(1653,175,195,97),(1978,26,235,109),(1898,177,245,89),(1748,282,193,71)]:
    portal(x,y,w,h)
for x,y in [(321,207),(356,207),(1927,209),(1963,207),(2184,207),(2094,126),(2025,131)]:
    pod(x,y,.78,mint)
for x,y in [(0,357),(174,360),(1823,333),(2090,377),(1035,634),(1210,658)]:
    vent(x,y,61,24)
# Angular iris doors and docking runes behind the two intel stands.
for x,accent in [(510,'fe9664'),(1746,'73dddd')]:
    door(x,370,49,101,accent)
    for k in [-1,1]:
        if (x==510 and k==1) or (x==1746 and k==-1): pod(x+65*k,361,.85,accent)
    for k in range(3): lamp(x-13+k*13,264,5,accent)
for x,y in [(390,198),(605,180),(1635,169),(1860,176),(2012,360)]:
    rib(x,y,x,459,9)
    for k in range(5): lamp(x,y+9+k*41,4,'bd8664')
for x,y,r,b,dip in [(132,155,376,154,29),(392,155,610,154,40),(1660,176,1931,176,22),(1930,171,2210,175,32)]:
    cable(x,y,r,b,dip,ink,3)
    cable(x,y,r,b,dip*1.25,seam)
# Cloning bays. A warm tube bank at port, green bioluminescence at starboard.
for x,accent in [(688,'ff9969'),(1555,'72ebcd')]:
    wall(x-91,365,x+91,471)
    # Recess the whole assembly into a single bank of dark armor.
    box(x-90,389,x+90,467,14,'1a1b30')
    box(x-88,391,x+88,466,13,'49465b')
    box(x-87,392,x+87,465,13,'2b2c42')
    for side in (-1,1):
        u=x+side*49
        box(u-16,397,u+16,460,6,ink)
        box(u-14,399,u+14,459,5,'32374d')
    rect(x-10,456,x+10,485,'15182a')
    for u in (x-8,x+8): rect(u,456,u+1,485,'525369')
    for v in range(460,485,6): rect(x-6,v,x+7,v+1,'484457')
    rect(x-72,400,x+73,406,'292943')
    rect(x-72,405,x+73,406,accent)
    door(x,456,29,64,accent)
    for side in [-1,1]:
        pod(x+side*49,454,.75,accent)
        console(x+side*74,455)
# The bridge reactor sits directly below the zip lines.
portal(1043,355,142,114)
for side in [-1,1]:
    rib(1115+side*80,347,1115+side*50,439,5)
    conduit(1077 if side<0 else 1144,388,1109 if side<0 else 1180,440)
    u=1115+side*40
    box(u-13,371,u+13,432,6,ink)
    box(u-11,373,u+11,429,5,'333346')
    rect(u-12,421,u+12,426,ink)
    pod(u,422,.55,mint)
door(1115,423,24,55,mint)
# Two towers carry the zipline sockets. The glowing filaments are behind the path.
for x,y in [(906,249),(1324,260)]:
    for side in [-1,1]:
        rib(x+side*13,y+8,x+side*14,374,4)
    truss(x-17,y+54,x+17,369)
    cable(x+12,y+51,x+59,377,29,ink,3)
    beacon(x-13,y)
for x,y in [(620,361),(1611,366),(1108,309)]:
    beacon(x,y)
for x in [111,290,467,592,1808,2020,2150]:
    vent(x,175 if x<610 else 399,28,13)
# Service capsules on the far right-hand drop.
for x,y in [(1463,721),(1751,774),(1944,724)]:
    cable(x-43,y-214,x,y,24,seam,6)
    rib(x-3,y-218,x-3,y+23,9)
    for i in range(8): lamp(x-3,y-178+i*21,3,mint)
# Service rails connect the airlocks to the exterior pylons.
for x,r,y in [(802,906,373),(922,1010,395),(1241,1323,390),(1340,1440,374)]:
    rail(x,y,r)
    rib(x,y+2,r,y+2,5)
    cable(x,y+6,r,y+6,25,ink,3)
    cable(x,y+6,r,y+6,17,'564659',2)
for x,r,y in [(550,610,364),(1458,1620,364),(841,887,373),(1342,1400,374)]:
    truss(x,y+4,r,y+15)
for x,y in [(906,249),(1324,260)]:
    cable(x,y+55,x+70,y+128,28,'312539',2)
    cable(x,y+55,x-86,y+128,26,'181b2c',2)
# Bulkhead at the middle follows the sloping roofline.
for x in range(995,1233):
    ys=np.flatnonzero(solid[300:359,x])
    if len(ys) and ys[0]>0: rect(x,300,x,299+ys[0],(0,0,0,0))
# Shadow ribs framing a lamp, with a cone terminating on the next deck.
for x,y in [(776,507),(1457,501),(1634,504),(138,396),(442,274),(580,274),(988,431),(1237,431)]:
    rib(x,y,x,y+134,6)
# Preserve the stock lighting positions, and give the emitted light a physical source.
lights=[e for e in data['entities'] if e['type']=='light']
for e in lights:
    x,y=e['x']//2,e['y']//2
    if y<100 or (1680<x<1800 and y<240) or (450<x<580 and y<230): continue
    if 1120<=x<=1160 and 390<=y<=395: x,y=(1075 if x==1132 else 1155),377
    box(x-10,y-6,x+10,y-1,2,ink)
    lamp(x,y-2,8,'ffe6ad')
    rect(x-5,y-1,x+5,y-1,'ffc472')

# Solid hull. Use the mask as level geometry, including each 3-pixel stair
# and the narrow trusses, rather than resampling the old level painting.
hull=sheet()
rect(0,0,W,H,'131728')
for row in range(18):
    y=row*49-9
    for i in range(-1,24):
        x=i*104+(row%2)*52
        box(x,y,x+102,y+47,7,'2e3046')
        box(x+1,y+2,x+101,y+47,7,choose(['202339','23263a','202438','222638']))
        line([(x+6,y+35),(x+11,y+40),(x+88,y+40),(x+95,y+33)],'191c30')
        for u in [11,91]:
            dots(x+u,y+6,1,2,'3f4051')
            dots(x+u,y+8,1,2,'141829')
        if rand(0,4)==0 and not (335<y<430 and 780<x<1420) and solid[y+9:y+32,x+10:x+50].all(): vent(x+15,y+12,30,16)
        if rand(0,5)==0 and solid[y+29:y+39,x+65:x+94].all(): lamp(x+79,y+33,9,'578685')
# Reinforced walls and beveled status plates.
for x,y,rx,ry in [(144,292,98,54),(448,430,54,33),(1116,551,82,46),(2075,296,95,49),(338,709,153,41),(738,718,77,43),(1074,715,104,35),(2122,557,128,64)]:
    for i,c in [(0,'34364e'),(2,ink),(6,'45465a'),(7,'222539'),(11,'1c2033')]:
        box(x-rx+i,y-ry+i,x+rx-i,y+ry-i,14-i//2,c)
    for side in [-1,1]:
        for k in range(-2,3):
            u=x+side*(rx-17)
            rect(u-1,y+k*6,u+1,y+k*6+2,'414256')
    if y>555: glyph(x,y,16,'767588')
    else: continue
    for side in [-1,1]:
        for j in range(2):
            xx=x+side*(rx*.57+j*7)
            line([(xx-side*6,y-7),(xx,y),(xx-side*6,y+7)],'5a5363',3)
# Large screen-printed bay IDs, using the map pixel grid.
digits=['111101101101111','010110010010111','111001111100111','111001111001111','101101111001001','111100111001111','111100111101111','111001010010010','111101111101111','111101111001111']
def stencil(x,y,n,k,c):
    for j,digit in enumerate(n):
        for i,px in enumerate(digits[int(digit)]):
            if px=='1':
                u=x+k*(4*j+i%3)
                v=y+k*(i//3)
                rect(u,v,u+k-1,v+k-1,c)
for x,y,accent,num in [(144,292,'bc7357','01'),(2075,296,'539c9a','02')]:
    box(x-78,y-39,x+78,y+39,11,'2b293e')
    rect(x-47,y-28,x-46,y+28,'73606d')
    stencil(x-34,y-20,num,8,accent)
    glyph(x+51,y,18,accent)
    for u in range(x-71,x-56,5):
        line([(u,y-16),(u+4,y-22)],accent,2)
    for v in range(-2,3): lamp(x-61,y+5*v+7,5,accent)
    for side in [-1,1]:
        for k in range(3):
            u=x+side*(99+k*9)
            line([(u+side*6,y-16),(u,y),(u+side*6,y+16)],accent,3)
for x,y,c in [(448,430,'9c604e'),(1777,417,'508389'),(1116,551,'6a6580')]:
    for j in range(3):
        box(x-37+j*3,y-20+j*3,x+37-j*3,y+20-j*3,7,[ink,c,'252337'][j])
    for u in range(-2,3):
        rect(x+u*9-2,y-10,x+u*9+2,y+10,'161c30')
        rect(x+u*9-1,y-8,x+u*9+1,y+8,c)
# Two different direction markers, set into the top deck.
for x,y,side,c in [(886,423,1,'c37456'),(1340,423,-1,'55949a')]:
    box(x-35,y-13,x+35,y+13,7,ink)
    for k in [-1,0,1]:
        u=x+k*13
        line([(u-4*side,y-7),(u+4*side,y),(u-4*side,y+7)],c,4)
# Colored bands taper toward the floor on the two ends.
for x,r,y,c in [(0,321,342,'844843'),(1920,2228,344,'3b7379'),(57,275,513,'844843'),(1990,2170,493,'3b7379')]:
    for u in range(x,r,17):
        poly([(u,y),(u+12,y),(u+6,y+8),(u-6,y+8)],c)
    rect(x,y+11,r,y+12,c)
for x,y in [(907,248),(1324,259)]:
    box(x-25,y-2,x+25,y+76,5,ink)
    for k in range(-2,3):
        u=x+k*7
        rect(u-2,y+8,u+2,y+66,'4f536a')
        rect(u-1,y+11,u+1,y+58,'36969b')
        rect(u,y+11,u,y+58,'95e9cc')
    for v in (y+14,y+49):
        rect(x-27,v,x+26,v+4,'25293c')
        dots(x-14,v+1,5,7,'9a8373')
# Hull engines below the keel.
for x,y,r in [(110,606,76),(579,729,64),(900,730,50),(2140,709,74)]:
    for radius,c in [(r+10,'444454'),(r+8,ink),(r,'46485d'),(r-2,'26293f'),(r-9,ink)]:
        oval(x,y,radius,radius,c)
    for j in range(18):
        a=j*pi/9
        q=[(x+cos(a+da)*rr,y+sin(a+da)*rr) for rr,da in [(r-13,0),(r-13,.25),(r*.36,.6),(r*.36,.4)]]
        poly(q,'383e55')
        line(q[1:3],'57707b')
    for radius,c in [(r*.5,'152635'),(r*.4,'235461'),(r*.32,'3fb5af'),(r*.24,'1d344b')]:
        oval(x,y,radius,radius,c)
    oval(x,y,round(r*.14),round(r*.14),'6bdbcc')
    oval(x,y,round(r*.08),round(r*.08),'204057')
# Distinct horizontal material bands, with warm navigable rims.
A=np.array(hull)
def paint(test,c): A[test]=list(bytes.fromhex(c+'ff'))
def exposed(distance,axis):
    a=np.roll(solid,distance,axis=axis)
    if axis==0 and distance>0:a[:distance,:]=True
    if axis==1 and distance>0:a[:,:distance]=True
    if axis==0 and distance<0:a[distance:,:]=True
    if axis==1 and distance<0:a[:,distance:]=True
    return ~a
X=np.arange(W)[None,:]
Y=np.arange(H)[:,None]
paint(exposed(-8,0),'16192c')
paint(exposed(-4,0),'101425')
paint(exposed(4,1)|exposed(-4,1),'383950')
paint(exposed(-1,1)|exposed(1,1),'151629')
paint(exposed(12,0),'131529')
paint(exposed(11,0),'514857')
paint(exposed(9,0),'333546')
paint(exposed(9,0)&((X+Y)%61<4),'191c32')
paint(exposed(9,0)&((X+Y)%61==4),'665668')
# Only fit a running light where a complete fixture clears the slope.
fixtures=np.zeros_like(solid)
for u in range(10,W-18,91):
    rows=np.flatnonzero((~solid[:-9,u-3:u+21]).all(axis=1)&solid[1:-8,u-3:u+21].all(axis=1))
    for v in rows:
        if v>116 and solid[v+1:v+10,u-3:u+21].all(): fixtures[v+7:v+9,u:u+18]=True
paint(fixtures,'407e84')
paint(fixtures&exposed(7,0),'79c9b2')
paint(exposed(6,0),'181929')
paint(exposed(4,0),'935a4c')
paint(exposed(2,0),'e3955b')
paint(exposed(1,0),'ffcd87')
# Avoid bright stripes inside narrow latticework.
thin=(exposed(-3,1)&exposed(4,1)) | (exposed(3,0)&exposed(-4,0))
paint(thin,'635669')
paint(thin&exposed(1,0),'a8998c')
paint(thin&exposed(-1,0),'252638')
# Raking cuts on the broken underside show darker exposed conduits.
breach=(X>=1317)&(Y>580)
paint(breach&exposed(8,0),'343852')
paint(breach&exposed(3,0),'62647a')
paint(breach&exposed(1,0),'ca9877')
# Thin scaffolds use continuous steel rails instead of stair stripes.
for x,y,r,b in [(380,222,435,342),(42,446,237,477),(612,543,750,625),(1818,177,1925,230),(1545,547,1610,574)]:
    frame=(X>=x)&(X<r)&(Y>=y)&(Y<b)&((exposed(-3,1)&exposed(3,1))|(exposed(-3,0)&exposed(3,0)))
    paint(frame,'34384c')
    paint(frame&exposed(-1,0),'161a2d')
    paint(frame&exposed(1,0),'827788')
    paint(frame&exposed(1,0)&~exposed(3,1)&~exposed(-3,1),'ffc28a')
A[~solid]=0
hull=Image.fromarray(A)
base=Image.alpha_composite(back,hull)
base.save(OUT/'background.png')
# A small foreground lip below ceilings, kept away from player silhouettes.
fg=sheet()
for x,y,r in [(0,152,606),(1894,39,2228),(647,380,799),(1504,377,1615),(5,389,194),(1908,390,2066)]:
    for u in range(x+6,r-13,47):
        if solid[y-2,u] and not solid[y+2,u]:
            box(u,y-3,u+11,y+3,2,'19182a')
            rect(u+3,y,u+8,y,'825657')
fg.save(OUT/'bg_foreground.png')
# Keep the two interactive SGG sprite behaviors with new ship-specific artwork.
sheet(24,64)
for y in (0,32):
    pod(12,y+29,.39,mint if y==0 else 'a2ff99')
im.save(OUT/'enforc.png')
sheet(252,162)
wall(0,0,251,161)
for x in (12,120,225): vent(x,56,21,40)
for x in (54,91,161,198): pod(x,125,1.32,mint)
glyph(126,26,18,'918583')
im.save(OUT/'jungle.png')
data['name']='ctf_vesper'
data['metadata'].update(weather='none',background='14142b',void='0c1021',lightRimColor='custom',lightRimCustomColor='73edd3')
for desc,(_,fx,fy) in zip(data['parallaxLayers'],layers):
    desc.update(xFactor=fx,yFactor=fy)
(OUT/'ctf_vesper.json').write_text(json.dumps(data,indent=2)+'\n')
# Self-lit Practice artwork. SGG uses the original 36 dynamic lights instead.
rgb=np.asarray(base).copy()
acc=np.zeros((H,W),dtype=float)
for light in lights:
    x,y=light['x']//2,light['y']//2
    p=light['properties']
    radius=min(142,int(p['radius'])//2)
    y0,y1=max(0,y-radius),min(H,y+radius)
    x0,x1=max(0,x-radius),min(W,x+radius)
    dist=np.hypot(X[:,x0:x1]-x,Y[y0:y1]-y)/radius
    acc[y0:y1,x0:x1]+=np.clip(1-dist,0,1)**2*float(p['intensity'])/45
bloom=np.minimum(acc,1.35)
for i,intensity in enumerate([53,33,13]):
    rgb[:,:,i]=np.minimum(255,rgb[:,:,i]+np.round(bloom*14)/14*intensity)
lit=Image.alpha_composite(Image.fromarray(rgb),fg)

# Only the Roblox practice version has drop-through hatch covers.
d=ImageDraw.Draw(lit)
for x in (678,1545):
    rect(x,456,x+20,458,ink)
    for i in range(0,21,3):
        rect(x+i,456,x+i+1,457,'aa7c65')
        rect(x+i,456,x+i+1,456,'ffd18a')
lit.save(BUILD/'Hull.png')
def view(cx,cy,width,height):
    result=Image.new('RGBA',(width,height),'#121328')
    for art,fx,fy in layers:
        left=round((width-sw)/2-(cx-W/2)/fx**2)
        top=round((height-sh)/2-(cy-H/2)/fy**2)
        for x in range(left%sw-sw,width,sw):
            result.alpha_composite(art,(x,top))
    result.alpha_composite(lit,(round(width/2-cx),round(height/2-cy)))
    return result.convert('RGB')
view(W/2,H/2,W,H).save(BUILD/'Vesper.png')
view(1100,305,578,318).resize((1156,636),0).save(BUILD/'VesperBridge.png')


view(688,421,418,184).resize((1254,552),0).save(BUILD/'VesperBay.png')
