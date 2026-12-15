"""Run from the repository root. Render actual rig frames in three alternative swap passes."""
import subprocess
from pathlib import Path
from PIL import Image,ImageDraw,ImageFont
from shutil import which

out=Path("build")
out.mkdir(exist_ok=True)
cmd=Path(".tools/luau/luau.exe")
frames=subprocess.check_output([cmd if cmd.exists() else which("luau"),"tests/tools/ShiftPreview.luau"]).splitlines()
names=["GALE","MAGMA","ICE","BLOOM","WATER","TEMPEST","GEODE","GALE"]
ink="#141628"
white="#fff3d9"
mint="#73e6cf"
face=ImageFont.truetype("consolab.ttf",11)
small=ImageFont.truetype("consolab.ttf",10)
def cell(i,t,k):
    return Image.frombytes('RGBA',(76,60),bytes.fromhex(frames[(i*30+t)*3+k].decode()))
def tile(im,x,y,i,t,k):
    s=cell(i,t,k)
    im.paste(s,(x-38,y-44),s)
def compose(i,t):
    im=Image.new("RGB",(336,112),ink)
    d=ImageDraw.Draw(im)
    d.text((151,10),names[i],font=face,anchor="rm",fill=white)
    d.text((185,10),names[i+1],font=face,anchor="lm",fill=mint)
    d.line((159,10,176,10),fill=mint)
    for j in range(1,4):
        for s in (-1,1): d.point((176-j,10+s*j),fill=mint)
    for k,title in enumerate(["HELIX","ORBIT","SPLASH"]):
        x=56+112*k
        d.rectangle((x-53,21,x+52,105),fill="#21253b")
        d.rectangle((x-53,21,x+52,38),fill="#303550")
        d.text((x,29),"ABC"[k]+"  "+title,font=face,anchor="mm",fill=white)
        for off in (-49,49):
            d.line((x+off,47,x+off,87),fill="#323752")
            d.line((x+off,56,x+off,62),fill="#508587")
        d.rectangle((x-53,93,x+52,94),fill="#ffba80")
        d.rectangle((x-53,95,x+52,97),fill="#774454")
        d.rectangle((x-53,98,x+52,100),fill="#121426")
        d.rectangle((x-16,102,x+16,103),fill="#458288")
        tile(im,x,93,i,t,k)
    return im.resize((1008,336),0)

def animation(name,indices,speed):
    seq=[compose(i,t) for i in indices for t in range(30)]
    seq[0].save(out/name,save_all=True,append_images=seq[1:],duration=[x*speed for x in [30,40,30]*10*len(indices)],loop=0,disposal=2)
animation("CoreOptions.gif",range(7),1)
animation("CoreOptionsSlow.gif",range(7),3)
sheet=Image.new("RGB",(76*7,56*3),"#21253b")
for k in range(3):
    for j,t in enumerate([0,4,6,8,10,12,16]):
        tile(sheet,j*76+38,k*56+49,1,t,k)
sheet.resize((1596,504),0).save(out/"CoreOptionsFrames.png")
compose(1,8).save(out/"CoreOptionsMid.png")
