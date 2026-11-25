"""Draws the app icon's layers (SVG) and icon.json. Run from the project folder: python3 tools/make_app_icon.py

Colours are made in OKLCH (perceptual lightness, chroma, hue) and pulled into the sRGB gamut by lowering chroma only."""
import json, math
SC=0.86; CX0=489
def T(x,y): return (512+(x-CX0)*SC, 512+(y-512)*SC)
S='<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">'
def wr(n,s): open(f"Chroma Shader Engine/AppIcon.icon/Assets/{n}.svg","w").write(s)
# ---- colour: OKLCH -> sRGB, pulled into gamut by lowering chroma (so hues stay true)
def _enc(c): return 12.92*c if c<=0.0031308 else 1.055*(c**(1/2.4))-0.055
def oklch(L,C,h):
    for _ in range(40):
        a,b=C*math.cos(math.radians(h)),C*math.sin(math.radians(h))
        l_=L+0.3963377774*a+0.2158037573*b; m_=L-0.1055613458*a-0.0638541728*b; s_=L-0.0894841775*a-1.2914855480*b
        l,m,s=l_**3,m_**3,s_**3
        r=4.0767416621*l-3.3077115913*m+0.2309699292*s; g=-1.2684380046*l+2.6097574011*m-0.3413193965*s; bl=-0.0041960863*l-0.7034186147*m+1.7076147010*s
        if all(-0.0005<=v<=1.0005 for v in (r,g,bl)): break
        C*=0.95
    r,g,bl=[min(max(v,0),1) for v in (r,g,bl)]
    return "#%02X%02X%02X"%tuple(round(_enc(v)*255) for v in (r,g,bl))
def lerp(a,b,t): return a+(b-a)*t
def grad(i,c1,c2,x1=0,y1=1,x2=1,y2=0,o1=1,o2=1):
    return f'<linearGradient id="{i}" x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}"><stop offset="0" stop-color="{c1}" stop-opacity="{o1}"/><stop offset="1" stop-color="{c2}" stop-opacity="{o2}"/></linearGradient>'
# ---- the dot field
xs=[476,556,650,760,884]; fs_=[0.51,0.60,0.71,0.84,1.0]; rad=[22,26,31,37,44]; step=128; rows=7
lit={(2,2),(2,3),(2,4)}
dots=[(j,k)+T(xs[j],512+(k-3)*step*fs_[j])+(rad[j]*SC,) for j in range(5) for k in range(rows)]
def dot_colors(j,k):
    t=j/4
    hue=lerp(215,338,t)+(k-3)*3.5                 # cyan-blue near the camera -> violet -> magenta far right
    L=lerp(0.76,0.66,t); C=lerp(0.165,0.23,t)
    return oklch(min(L+0.08,0.95),C,hue-10), oklch(L-0.09,C*1.05,hue+14)
def lit_colors(k):
    return oklch(0.70,0.21,358-6*(k-3)), oklch(0.84,0.17,72-8*(k-3))     # hot pink -> amber
defs_dots=""; body=""; defs_lit=""; bodylit=""
for j,k,x,y,r in dots:
    gid=f"d{j}_{k}"
    if (j,k) in lit:
        c1,c2=lit_colors(k); defs_lit+=grad(gid,c1,c2); bodylit+=f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{r+6*SC:.1f}" fill="url(#{gid})"/>'
    else:
        c1,c2=dot_colors(j,k); defs_dots+=grad(gid,c1,c2,0.2,1,0.8,0); body+=f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{r:.1f}" fill="url(#{gid})"/>'
wr('dots',S+'<defs>'+defs_dots+'</defs>'+body+'</svg>')
wr('lit',S+'<defs>'+defs_lit+'</defs>'+bodylit+'</svg>')
# ---- the camera, aimed along the beams: seen mostly from the side, a little from behind
def rrect(x,y,w,h,r): 
    x0,y0=T(x,y); return f'x="{x0:.1f}" y="{y0:.1f}" width="{w*SC:.1f}" height="{h*SC:.1f}" rx="{r*SC:.1f}"'
def poly(pts): return "M "+" L ".join("%.1f,%.1f"%T(*p) for p in pts)+" Z"
by0,bh=452,120                                   # body: the long side face
bx0,bx1=104,248
wr('cam_back',S+'<defs>'+grad('g',oklch(0.40,0.16,284),oklch(0.27,0.12,288),1,0,0,1)+'</defs>'+
   f'<path d="{poly([(bx0,by0),(bx0,by0+bh),(bx0-30,by0+bh-12),(bx0-30,by0+12)])}" fill="url(#g)"/></svg>')
wr('cam_body',S+'<defs>'+grad('g',oklch(0.72,0.15,268),oklch(0.50,0.21,285),0.3,0,0.7,1)+'</defs>'+
   f'<rect {rrect(bx0,by0,bx1-bx0,bh,18)} fill="url(#g)"/></svg>')
wr('cam_lens',S+'<defs>'+grad('g',oklch(0.36,0.13,268),oklch(0.18,0.08,280),0,0,0,1)+'</defs>'+
   f'<rect {rrect(bx1-6,by0+bh/2-38,52,76,12)} fill="url(#g)"/></svg>')
fx,fs=bx1-6,52+6                                  # where the beams start: the lens's front
# ---- beams
startx=bx1+46-12          # inside the barrel's end, so the beams come out of the lens
w=36*SC
beams=[]
for k,off in [(2,-13),(3,0),(4,13)]:
    j=2; x=xs[j]; y=512+(k-3)*step*fs_[j]; r=rad[j]+6
    a=T(startx,512+off); b=T(x-r-12,y)
    dx,dy=b[0]-a[0],b[1]-a[1]; L=math.hypot(dx,dy); ang=math.degrees(math.atan2(dy,dx)); beams.append((a,L,ang))
def beam_rect(a,L,ang): return f'<rect x="{a[0]:.1f}" y="{a[1]-w/2:.1f}" width="{L:.1f}" height="{w:.1f}" rx="{w/2:.1f}" transform="rotate({ang:.1f} {a[0]:.1f} {a[1]:.1f})"'
wr('rays',S+'<defs>'+grad('g',oklch(0.99,0.012,215),oklch(0.93,0.05,300),0,0,1,0,0.96,0.80)+'</defs>'+"".join(beam_rect(a,L,ang)+' fill="url(#g)"/>' for a,L,ang in beams)+'</svg>')
lens='<defs>'+defs_dots
for i,(a,L,ang) in enumerate(beams): lens+=f'<clipPath id="c{i}">{beam_rect(a,L,ang)}/></clipPath>'
lens+='</defs>'
for i,(a,L,ang) in enumerate(beams):
    bodyl='<rect x="0" y="0" width="1024" height="1024" fill="#0B0A22"/>'
    ca,sa=math.cos(math.radians(ang)),math.sin(math.radians(ang))
    for j,k,cx,cy,r in dots:
        if j>1 or (j,k) in lit: continue
        t=(cx-a[0])*ca+(cy-a[1])*sa; ax,ay=a[0]+t*ca,a[1]+t*sa
        if 0<=t<=L and math.hypot(cx-ax,cy-ay)<w/2+r:
            px,py=ax+(cx-ax)*0.45,ay+(cy-ay)*0.45
            bodyl+=f'<ellipse cx="{px:.1f}" cy="{py:.1f}" rx="{r*0.8:.1f}" ry="{r*1.45:.1f}" fill="url(#d{j}_{k})" transform="rotate({ang:.1f} {px:.1f} {py:.1f})"/>'
    lens+=f'<g clip-path="url(#c{i})">{bodyl}</g>'
wr('lens',S+lens+'</svg>')
def lay(n,i,glass=True): return {"glass":glass,"image-name":i,"name":n}
def grp(layers,trans,shadow,spec=True): return {"layers":layers,"shadow":{"kind":"neutral","opacity":shadow},"translucency":{"enabled":trans>0,"value":trans},"specular":spec}
bgc=oklch(0.19,0.09,285)     # a deep indigo; Icon Composer turns it into the background gradient
def srgb(hexc): return [int(hexc[i:i+2],16)/255 for i in (1,3,5)]
r,g,b=srgb(bgc)
json.dump({"fill":{"automatic-gradient":"srgb:%.5f,%.5f,%.5f,1.00000"%(r,g,b)},
 "groups":[grp([lay("Back","cam_back.svg"),lay("Body","cam_body.svg"),lay("Lens","cam_lens.svg")],0.3,0.45),grp([lay("Beams","rays.svg")],0.35,0.25),
           grp([lay("Lens","lens.svg",False)],0,0,False),grp([lay("Lit","lit.svg"),lay("Dots","dots.svg")],0.4,0.28)],
 "supported-platforms":{"squares":"shared"}},open('Chroma Shader Engine/AppIcon.icon/icon.json','w'),indent=2)
print("bg",bgc)
