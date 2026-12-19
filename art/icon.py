from PIL import Image, ImageDraw, ImageFilter
S=4; N=512*S
img=Image.new('RGBA',(N,N),(0,0,0,0))
# vertical gradient background
grad=Image.new('RGBA',(N,N))
gd=ImageDraw.Draw(grad)
top=(46,204,113); bot=(10,110,70)
for y in range(N):
    t=y/(N-1); gd.line([(0,y),(N,y)],fill=tuple(int(top[i]*(1-t)+bot[i]*t) for i in range(3))+(255,))
mask=Image.new('L',(N,N),0); ImageDraw.Draw(mask).rounded_rectangle([0,0,N-1,N-1],radius=int(N*0.225),fill=255)
img.paste(grad,(0,0),mask)
d=ImageDraw.Draw(img)
# speech bubble
bx0,by0,bx1,by1=int(N*0.17),int(N*0.2),int(N*0.83),int(N*0.72)
shadow=Image.new('RGBA',(N,N),(0,0,0,0)); sd=ImageDraw.Draw(shadow)
sd.rounded_rectangle([bx0,by0+N*0.02,bx1,by1+N*0.02],radius=int(N*0.13),fill=(0,0,0,70))
sd.polygon([(N*0.27,by1-N*0.05+N*0.02),(N*0.22,N*0.86+N*0.02),(N*0.42,by1-N*0.02+N*0.02)],fill=(0,0,0,70))
shadow=shadow.filter(ImageFilter.GaussianBlur(N*0.015)); img.alpha_composite(shadow); d=ImageDraw.Draw(img)
d.rounded_rectangle([bx0,by0,bx1,by1],radius=int(N*0.13),fill=(255,255,255,255))
d.polygon([(N*0.27,by1-N*0.05),(N*0.22,N*0.86),(N*0.42,by1-N*0.02)],fill=(255,255,255,255))
# slider lines with knobs (mods)
g=(16,140,82)
lw=int(N*0.035)
rows=[(0.335,0.62),(0.46,0.36),(0.585,0.55)]
for ry,kx in rows:
    y=N*ry; x0=N*0.28; x1=N*0.72
    d.rounded_rectangle([x0,y-lw/2,x1,y+lw/2],radius=lw/2,fill=(200,230,212,255))
    d.rounded_rectangle([x0,y-lw/2,N*kx,y+lw/2],radius=lw/2,fill=g+(255,))
    r=N*0.048
    d.ellipse([N*kx-r,y-r,N*kx+r,y+r],fill=g+(255,))
    r2=r*0.45; d.ellipse([N*kx-r2,y-r2,N*kx+r2,y+r2],fill=(255,255,255,255))
out=img.resize((512,512),Image.LANCZOS)
import sys
o=sys.argv[1]
out.save(o+'/icon_512.png')
for s,n in [(29,'icon.png'),(58,'icon@2x.png'),(87,'icon@3x.png')]:
    out.resize((s,s),Image.LANCZOS).save(o+'/'+n)
out.resize((256,256),Image.LANCZOS).save(o+'/repo_icon.png')
