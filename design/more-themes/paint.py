#!/usr/bin/env python3
"""Draws the scenery of "Before nightfall" and "Beyond the door": Resources/Scenes/THEME-WEATHER-light|dark-PART.webp.

The clouds are FXer's own, from Resources/Clouds, in other colours. Everything else is drawn here from curves, dots and noise.
Nothing comes from a film or from anywhere else. Needs numpy, Pillow, node, and Playwright's Chromium (PLAYWRIGHT=its folder).

Parts, all at twice the size, with their places in points:
  air     640 x 320, bottom left. Sky that belongs behind the ground: glow, stars, clouds, comet. Fades out above and on the right.
  ground  640 x 172, bottom left, in front of the air. Its right end continues its left one, so it is repeated along the window.
  top     620 x 56, top right, behind the toolbar.

  paint.py [NAME...]   only those whose name begins so
"""
import base64,io,json,math,os,random,subprocess,sys,tempfile
import numpy as np
from PIL import Image
UP=os.path.dirname(os.path.abspath(__file__))+'/../../'
TILE=640
W,H=980,600
C={'rainFar':(-4,-247,243,97,.7),'rainNear':(-84,-220,317,156,1),'rainTop':(-428,-15,457,90,.95),'clearLow':(-23,-158,225,71,.9),'stormFar':(-61,-301,317,163,.8),'stormNear':(-113,-196,335,168,1),'stormTop':(-505,-23,531,97,1),'stillTop':(-227,12,128,38,.9),'strip':(0,-74,640,74,.95)}
def hx(s):return np.array([[int(c[i:i+2],16) for i in(0,2,4)] for c in s.split()],float)
def cloud(n,ramp,op=None,dx=0,dy=0,flip=False):
    a=np.asarray(Image.open(UP+f'Resources/Clouds/{n}.png').convert('L'));h=a.shape[0]//2;t,s=a[:h]/255,a[h:]
    r=hx(ramp);o=np.dstack([np.interp(t,np.linspace(0,1,len(r)),r[:,i]) for i in range(3)]+[s]).round().astype('u1')
    b=io.BytesIO();Image.fromarray(o,'RGBA').save(b,'PNG');x,y,w,hh,k=C[n]
    X=(W+x if n.endswith('Top') else x)+dx;Y=(y if n.endswith('Top') else H+y)+dy
    out='';reps=[0,640] if n=='strip' else [0]
    for q in reps: out+=f'<image x="{X+q}" y="{Y}" width="{w}" height="{hh}" opacity="{op or k}" href="data:image/png;base64,{base64.b64encode(b.getvalue()).decode()}"/>'
    return out
def lg(i,stops,x1=0,y1=0,x2=0,y2=1,units=''):
    return f'<linearGradient id="{i}" x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" {units}>'+''.join(f'<stop offset="{o}" stop-color="{c}" stop-opacity="{a}"/>' for o,c,a in stops)+'</linearGradient>'
USER='gradientUnits="userSpaceOnUse"'
BLUR=''.join(f'<filter id="b{n}" x="-100%" y="-100%" width="300%" height="300%"><feGaussianBlur stdDeviation="{n}"/></filter>' for n in(1,2,4,9,18))
def stars(seed,n,col,top=.9,low=True):
    r=random.Random(seed);o=''
    for i in range(n*2):
        if i%2: x,y=r.uniform(W-600,W),r.uniform(3,50)
        else:
            x,y=r.uniform(3,600)*r.uniform(.35,1),r.uniform(290,500)
        s=r.choice([.5,.6,.7,.9,1.2]);o+=f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{s}" fill="{col}" opacity="{r.uniform(.35,top):.2f}"/>'
    return o
T=2*math.pi/TILE
def ridge(seed,base,amp,rough=1):
    r=random.Random(seed);p=[r.uniform(0,6.28) for _ in range(6)];pts=[]
    for x in range(-12,TILE*2,4):
        y=base-amp*(.5*math.sin(2*T*x+p[0])+.3*math.sin(4*T*x+p[1])+.14*rough*math.sin(9*T*x+p[2])+.08*rough*math.sin(20*T*x+p[3]));pts.append(f'{x},{y:.1f}')
    return 'M'+' L'.join(pts)+f' L{TILE*2},{H+20} L-20,{H+20}Z'
def comet(x,y,x2,y2,w,core,tail,edge,i,bend=18,op=1,head=3.2):
    """head at x,y; the tail widens and fades towards x2,y2"""
    dx,dy=x2-x,y2-y;L=math.hypot(dx,dy);nx,ny=-dy/L,dx/L
    mx,my=(x+x2)/2+nx*bend,(y+y2)/2+ny*bend
    def fan(a,b,c,k):
        return f'<path d="M{x-nx*a:.1f},{y-ny*a:.1f} Q{mx-nx*b:.1f},{my-ny*b:.1f} {x2-nx*c:.1f},{y2-ny*c:.1f} L{x2+nx*c:.1f},{y2+ny*c:.1f} Q{mx+nx*b:.1f},{my+ny*b:.1f} {x+nx*a:.1f},{y+ny*a:.1f}Z" {k}/>'
    u=f'{USER}';d=lg(f'c{i}a',[(0,tail,.85),(.35,tail,.45),(1,tail,0)],x,y,x2,y2,u)+lg(f'c{i}b',[(0,core,1),(.5,core,.6),(1,core,0)],x,y,x2,y2,u)
    d+=f'<radialGradient id="c{i}g"><stop offset="0" stop-color="{core}" stop-opacity=".95"/><stop offset=".3" stop-color="{tail}" stop-opacity=".5"/><stop offset="1" stop-color="{tail}" stop-opacity="0"/></radialGradient>'
    s=f'<g opacity="{op}"><defs>{d}</defs>'+fan(w*.35,w,w*1.7,f'fill="url(#c{i}a)" filter="url(#b2)"')+fan(1,1.1,.6,f'fill="url(#c{i}b)"')
    s+=f'<path d="M{x},{y} Q{mx+nx*w*1.2:.1f},{my+ny*w*1.2:.1f} {x2+nx*w*2.6:.1f},{y2+ny*w*2.6:.1f}" stroke="{edge}" stroke-width="1.1" fill="none" opacity=".55" stroke-dasharray="1000" filter="url(#b1)"/>'
    return s+f'<circle cx="{x}" cy="{y}" r="{head*5}" fill="url(#c{i}g)"/><circle cx="{x}" cy="{y}" r="{head}" fill="{core}"/></g>'
def thread(col,lit,dark):
    a='M-8,366 C30,330 62,342 88,362 S140,388 156,362 S132,322 118,346 S150,398 214,350 S300,300 352,330 S392,372 420,352';b='M-8,372 C34,342 60,350 86,368 S146,392 160,362 S130,316 113,346 S152,408 214,358 S298,310 346,338 S384,366 404,382'
    end='M146,410 C136,428 150,440 138,458';top='M500,30 C540,8 570,46 612,26 S668,4 690,24 S664,46 652,34 S690,10 742,30 S820,34 850,14'
    o=''
    for p,w in((a,1.9),(b,1.2),(top,1.7)): o+=f'<path d="{p}" stroke="{dark}" stroke-width="{w+1}" opacity=".25" transform="translate(0,2)"/><path d="{p}" stroke="{col}" stroke-width="{w}"/><path d="{p}" stroke="{lit}" stroke-width=".7" stroke-dasharray="5 4" opacity=".75"/>'
    return f'<g fill="none" stroke-linecap="round">{o}</g>'
# ---------- Before nightfall
def dusk(wx,n):
    st=wx=='storm'
    ramp={(0,0):'9A86C4 C9A6D0 F0C4CF FFE6D0 FFFAF0',(1,0):'2E1F4E 4E336C 80507E BC7688 F2B494',(0,1):'36253F 553750 7C4C5C AC6E66 DCA080',(1,1):'1C1126 361E36 5A3042 86484C B4705E'}[n,int(st)]
    far,mid,near=[('#B497C8','#8E76B2','#6A5B99'),('#4A2F62','#33224F','#20163A'),('#5E3F58','#48304A','#33233A'),('#341D34','#24142A','#170D1E')][n+2*st]
    glow=['#FFD9A0','#F59A6C','#E8835C','#B34A3E'][n+2*st];lake1,lake2=[('#FFEBCB','#C9A9DA'),('#F6B48C','#5C3C78'),('#F0A57E','#6A4560'),('#B85A48','#3A2038')][n+2*st]
    defs=f'<defs><radialGradient id="gl"><stop offset="0" stop-color="{glow}" stop-opacity=".9"/><stop offset="1" stop-color="{glow}" stop-opacity="0"/></radialGradient>{lg("lk",[(0,lake1,1),(1,lake2,1)])}</defs>'
    o=f'<ellipse cx="120" cy="528" rx="260" ry="105" fill="url(#gl)" opacity="{.8 if not n else .75}"/>'
    if n or st:o+=stars(5,95 if not st else 45,'#FFF3E6')
    else:o+=stars(5,30,'#FFFFFF',.9)
    if wx=='still':o+=cloud('stillTop',ramp)
    if wx=='rain':o+=cloud('rainTop',ramp)+cloud('rainFar',ramp,.8,0,-14)
    if st:o+=cloud('stormTop',ramp,.85)
    core='#FFFFFF' if not n else '#FFF8EC';tl='#FFFFFF' if not n else '#A9D4FF';ed='#E0527C' if not n else '#FF8FA8'
    if wx=='clear':
        o+=comet(48,404,232,284,6.5,core,tl,ed,1)+comet(640,38,850,-8,4,core,tl,ed,2,6,.95,2.3)
    if st:
        o+=comet(40,424,214,286,5,'#FFF4E4','#FFC8A0','#FF6B6B',1)+comet(88,436,226,312,4,'#FFF4E4','#FFB08C','#FF6B6B',2,14,1,2.5)+comet(27,383,120,300,2.4,'#FFF4E4','#FFC8A0','#FF6B6B',3,8,.8,1.5)
        o+=''.join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="#FFE0C4" opacity=".9"/>' for x,y,r in((62,428,1.1),(70,417,.8),(57,412,1.2),(79,425,.7)))
    if wx=='rain':o+=cloud('rainNear',ramp,1,0,-6)+thread('#D23A5E' if not n else '#EE5A78','#FF9DB0','#3A1030')
    air=defs+o;o=defs+f'<path d="{ridge(3,496,17)}" fill="{far}"/>'
    o+=f'<path d="{ridge(8,527,12)}" fill="{mid}"/>'
    if wx in('clear','still'):o+=cloud('clearLow',ramp,.55,20,42)
    # a round lake that keeps the last light
    lake='M-9,558 C14,547 50,549 78,544 S128,541 150,547 S192,549 214,556 L214,574 H-9Z'
    o+=f'<path d="{lake}" fill="url(#lk)"/><path d="{lake}" fill="none" stroke="{near}" stroke-opacity=".35" stroke-width="1"/><path d="M60,552h30M84,557h48M126,551h30M100,562h30M150,560h22" stroke="#fff" stroke-opacity="{.55 if not n else .26}" stroke-width=".9" stroke-linecap="round"/>'
    rr=random.Random(4);fir='';shore=lambda x,t=TILE:bump(x%t if x%t<t-60 else x%t-t)
    bump=lambda x:572-9*math.exp(-(x/38)**2)-7*math.exp(-((x-196)/40)**2)+3*math.sin(5*T*x)
    for i in range(170):
        x=rr.uniform(0,TILE);y=shore(x)+rr.uniform(0,5);h=rr.uniform(9,21) if x<44 or 150<x<240 else rr.uniform(4,9)
        for x in((x-TILE,x,x+TILE)):
          for k in(1,.72,.46): fir+=f'M{x-h*.22*k:.1f},{y-h*(1-k):.1f}L{x:.1f},{y-h*(1-k)-h*.5:.1f}L{x+h*.22*k:.1f},{y-h*(1-k):.1f}Z'
    return air,o+f'<path d="{fir}M-9,{shore(-9):.1f}'+''.join(f'L{x},{shore(x):.1f}' for x in range(-6,TILE*2,6))+f'V605H-9Z" fill="{near}"/>'
# ---------- Beyond the door
def door(wx,n):
    st=wx=='storm';X,Y,w,h=66,438,50,104
    wood,shade,lit,line=[('#F4F1E4','#C9CFC4','#FFFFFF','#8FA39C'),('#A9BCC4','#62788C','#DCE9EA','#3A4C66'),('#C9C8BE','#8B9290','#E6E4DA','#565F62'),('#8E99A2','#525D6C','#B8C2C6','#2C3444')][n+2*st]
    o=f'<ellipse cx="{X+w/2+8}" cy="{Y+h+1}" rx="48" ry="6" fill="#0A2A2A" opacity="{.18 if not n else .4}" filter="url(#b2)"/>'
    r=w/2;arch=f'M{X},{Y+h}V{Y+r}A{r},{r} 0 0 1 {X+w},{Y+r}V{Y+h}Z'
    inner=lg('in',[(0,'#141A4C',1),(.5,'#4B3F98',1),(.8,'#D488A8',1),(1,'#FFDCA0',1)]) if not st else lg('in',[(0,'#2A0A18',1),(.55,'#8E1F2C',1),(1,'#FF8A5C',1)])
    o+=f'<defs>{inner}<clipPath id="ar"><path d="{arch}"/></clipPath></defs>'
    fr=f'<path d="M{X-6},{Y+h}V{Y+r}A{r+6},{r+6} 0 0 1 {X+w+6},{Y+r}V{Y+h}H{X+w}V{Y+r}A{r},{r} 0 0 0 {X},{Y+r}V{Y+h}Z" fill="{wood}" stroke="{line}" stroke-width=".9"/><path d="M{X-5},{Y+h}V{Y+r}A{r+5},{r+5} 0 0 1 {X+w/2},{Y-5}" fill="none" stroke="{shade}" stroke-width="1.600"/>'
    def leaf(pt):
        """a panelled door, u and v from 0 to 1; pt puts it in place"""
        P=lambda q:' '.join('%.1f,%.1f'%pt(*a) for a in q)
        top=[(.5+.5*math.cos(t),(r-r*math.sin(t))/h) for t in np.linspace(math.pi,0,15)]
        fan=[(.5+.34*math.cos(t),(r-.68*r*math.sin(t))/h) for t in np.linspace(math.pi,0,13)]
        s=f'<polygon points="{P([(0,1)]+top+[(1,1)])}" fill="{wood}" stroke="{line}" stroke-width=".9"/><polygon points="{P(fan)}" fill="{"#9FD6DE" if not n else "#6FA8D0"}" stroke="{line}" stroke-width=".8"/>'
        for a in(math.pi/3,2*math.pi/3): s+=f'<polyline points="{P([(.5,r/h),(.5+.34*math.cos(a),(r-.68*r*math.sin(a))/h)])}" stroke="{line}" stroke-width=".8"/>'
        for u0,v0,u1,v1 in((.14,.32,.44,.60),(.56,.32,.86,.60),(.14,.67,.44,.93),(.56,.67,.86,.93)):
            s+=f'<polygon points="{P([(u0,v0),(u1,v0),(u1,v1),(u0,v1)])}" fill="{shade}" opacity=".75"/><polyline points="{P([(u0,v1),(u1,v1),(u1,v0)])}" fill="none" stroke="{lit}" stroke-width=".9"/>'
        kx,ky=pt(.91,.635);return s+f'<circle cx="{kx:.1f}" cy="{ky:.1f}" r="2" fill="#E2A93B" stroke="#7A5312" stroke-width=".5"/>'
    if wx=='clear':return '',o+leaf(lambda u,v:(X+u*w,Y+v*h))+fr
    ins=f'<g clip-path="url(#ar)"><rect x="{X}" y="{Y}" width="{w}" height="{h}" fill="url(#in)"/>'
    q=random.Random(2)
    if not st:ins+=''.join(f'<circle cx="{q.uniform(X,X+w):.1f}" cy="{q.uniform(Y,Y+h*.7):.1f}" r="{q.choice([.5,.7,1])}" fill="#fff" opacity=".9"/>' for _ in range(34))+f'<ellipse cx="{X+w/2}" cy="{Y+h}" rx="40" ry="14" fill="#FFE9B8" opacity=".8" filter="url(#b4)"/>'
    ins+='</g>'
    c,s,d=((.50,.10,1) if wx=='rain' else (.62,.16,1))
    side=(lambda u,v:(X+u*w*c,Y+v*h+u*s*h*(v-.35))) if wx=='rain' else (lambda u,v:(X-u*w*c,Y+v*h+u*s*h*(v-.35)))
    lightc='#FFE6A8' if not st else '#FF7A50'
    spill=f'<polygon points="{X+4},{Y+h} {X+w},{Y+h} {X+w+58},{Y+h+30} {X+6},{Y+h+34}" fill="{lightc}" opacity="{.55 if n or st else .6}" filter="url(#b4)"/>'
    glow=f'<ellipse cx="{X+w/2}" cy="{Y+h*.55}" rx="62" ry="78" fill="{lightc}" opacity="{.30 if n else .38}" filter="url(#b18)"/>'
    smoke=''
    if st:
        for pw,op,col,b in((52,.34,'#8E2230',18),(26,.34,'#C8483A',9)):
            smoke+=f'<path d="M{X+w/2},{Y+58} C{X+70},{Y+4} {X-20},{Y-36} {X+22},{Y-78} S{X+112},{Y-112} {X+150},{Y-146}" stroke="{col}" stroke-width="{pw}" opacity="{op}" fill="none" stroke-linecap="round" filter="url(#b{b})"/>'
        q=random.Random(9)
        smoke+=''.join(f'<circle cx="{X+w/2+q.gauss(18,30):.1f}" cy="{Y+40-q.uniform(0,150):.1f}" r="{q.choice([.7,1,1.4])}" fill="#FFB487" opacity="{q.uniform(.5,1):.2f}"/>' for _ in range(34))
    return glow+smoke,o+ins+spill+fr+leaf(side)
def meadow(wx,n):
    st=wx=='storm'
    ramp={(0,0):'7FB4BE B4D8D6 E2F0E4 FFFBEA FFFFFF',(1,0):'1E2A58 2F437A 4A689A 82A2C2 C6DCDE',(0,1):'33454C 4A5D62 667A7C 8C9C98 B2BAB0',(1,1):'121A26 1E2836 303C4A 485662 66727A'}[n,int(st)]
    g=[('#A9D3A4','#74B585','#3F8F6E','#2C7560'),('#2C5C74','#1F4A5C','#143746','#0D2833'),('#62786A','#4A6358','#344C46','#263A38'),('#26363E','#1C2A32','#141F27','#0D161D')][n+2*st]
    glow=['#FFF2B0','#F2C078','#D98E62','#8E3B38'][n+2*st]
    defs=f'<defs><radialGradient id="gl"><stop offset="0" stop-color="{glow}" stop-opacity=".95"/><stop offset="1" stop-color="{glow}" stop-opacity="0"/></radialGradient>'+lg('mw',[(0,'#8FA8FF',0),(.35,'#8FC8F0',.34),(.5,'#F2D8FF',.5),(.65,'#9A8CF0',.34),(1,'#8FA8FF',0)])+'</defs>'
    o=''
    if n and not st:o+=f'<rect x="-300" y="-46" width="900" height="92" fill="url(#mw)" transform="translate(110,392) rotate(-38)" filter="url(#b9)" opacity=".8"/><rect x="300" y="-6" width="760" height="52" fill="url(#mw)" transform="rotate(-1.500 700 20)" filter="url(#b4)" opacity=".75"/>'
    o+=f'<ellipse cx="110" cy="530" rx="250" ry="92" fill="url(#gl)" opacity=".85"/>'
    if n:o+=stars(11,130 if not st else 40,'#F4F6FF',1)
    if wx=='storm':o+=cloud('stormTop',ramp,.9)+cloud('stormFar',ramp,.55,30,-6)
    elif wx=='rain':o+=cloud('rainTop',ramp,.9)+cloud('clearLow',ramp,.8,0,-46)
    else:o+=cloud('stillTop',ramp,.95,-40)+cloud('clearLow',ramp,.85,10,-34)
    haze=door(wx,n) if wx!='still' else ('','')
    air=defs+o+haze[0];o=defs+f'<path d="{ridge(21,508,8,.2)}" fill="{g[0]}"/><path d="{ridge(14,527,7,.2)}" fill="{g[1]}"/>'
    if wx!='still':o+=haze[1]
    def blades(seed,num,base,lo,hi,col,lean):
        q=random.Random(seed);p=''
        for i in range(int(num*TILE/W)):
            x=q.uniform(0,TILE);k=q.uniform(lo,hi);l=q.gauss(lean,.22)*k
            if 60<x<124 and base<568:k*=.55;l*=.55
            for x in(x-TILE,x,x+TILE): p+=f'M{x-1.1:.1f},{base+6}Q{x+l*.25:.1f},{base-k*.55:.1f} {x+l:.1f},{base-k:.1f}Q{x+l*.25+1.4:.1f},{base-k*.5:.1f} {x+1.2:.1f},{base+6}Z'
        return f'<path d="{p}M-9,{base+2}H{TILE*2}V{H+9}H-9Z" fill="{col}"/>'
    o+=blades(1,520,556,8,19,g[2],.25 if not st else .7)
    q=random.Random(6);fl=['#FFFFFF','#FFE07A','#F7B7C6','#FFFFFF'] if not n else ['#CFE3F2','#F0D08A','#B9A8E8','#CFE3F2']
    for i in range(70):
        x=q.uniform(4,190) if i<30 else q.uniform(190,TILE);y=q.uniform(548,590) if i<30 else q.uniform(590,598)
        o+=f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{q.uniform(1,2.1):.1f}" fill="{q.choice(fl)}" opacity="{.95 if not st else .5}"/>'
    o+=blades(2,620,585,8,22,g[3],.28 if not st else .8)
    if wx=='rain': # petals and seeds carried through the open door
        for i in range(26):
            x=q.uniform(96,192);y=560-(x-86)*1.7*q.uniform(.5,1.25)-q.uniform(0,24)
            if y<300:continue
            o+=f'<ellipse cx="{x:.1f}" cy="{y:.1f}" rx="2.300" ry="1.100" transform="rotate({q.uniform(-70,40):.0f} {x:.1f} {y:.1f})" fill="{q.choice(["#FFFFFF","#FFE9A8","#F9C6D0"])}" opacity=".95"/>'
        for i in range(14):
            x,y=q.uniform(430,840),q.uniform(6,46);air+=f'<ellipse cx="{x:.1f}" cy="{y:.1f}" rx="2.200" ry="1" transform="rotate({q.uniform(-60,20):.0f} {x:.1f} {y:.1f})" fill="{q.choice(["#FFFFFF","#FFE9A8","#F9C6D0"])}"/>'
    return air,o
SKY={'dusk':{('clear',0):'93ABE6 E3C4E4 FFDDBB',('rain',0):'A9B2E2 E8CADD FBDCC6',('storm',0):'46324F 63405A 834C55',('still',0):'B4C0E8 EAD6E8 FBE8D8',('clear',1):'17123A 3A2560 74406A',('rain',1):'1C1638 3E2A5C 6C4168',('storm',1):'150C20 301A33 562A3C',('still',1):'1B173A 372A5A 5E4270'},
 'door':{('clear',0):'76C3DA C4E8E2 FFF1C6',('rain',0):'8CC7D8 CBE8E0 FBEECB',('storm',0):'34484F 465A5C 5C625C',('still',0):'A6D6E2 D6EEE8 F8F4DC',('clear',1):'11143C 26357A 3B6C8C',('rain',1):'13173C 283872 3C6684',('storm',1):'0D1420 1E2836 43303A',('still',1):'141A3C 29396C 3A6078'}}
DRAW={'dusk':dusk,'door':meadow}
PARTS={'air':(0,H-320,TILE,320),'ground':(0,H-172,TILE,172),'top':(W-620,0,620,56)}
MASKS={'air':'linear-gradient(transparent, #000 26px), linear-gradient(90deg, #000 80%, transparent)','ground':'none','top':'linear-gradient(90deg, transparent, #000 90px), linear-gradient(#000 44px, transparent)'}
SHOOT="""const {chromium}=require(process.env.PLAYWRIGHT||'playwright');const jobs=JSON.parse(require('fs').readFileSync(0));
(async()=>{const b=await chromium.launch(),p=await b.newPage({deviceScaleFactor:2});for(const [f,w,h,html] of jobs){await p.setViewportSize({width:w,height:h});await p.setContent(html);await p.waitForTimeout(50);await p.screenshot({path:f,omitBackground:true})}await b.close()})()"""
if __name__=='__main__':
    out=UP+'Resources/Scenes/';os.makedirs(out,exist_ok=True);jobs=[];names=[]
    with tempfile.TemporaryDirectory() as tmp:
        for t in DRAW:
            for wx in('clear','rain','storm','still'):
                for n in(0,1):
                    air,ground=DRAW[t](wx,n)
                    for part,(x,y,w,h) in PARTS.items():
                        name=f'{t}-{wx}-{"dark" if n else "light"}-{part}'
                        if sys.argv[1:] and not name.startswith(tuple(sys.argv[1:])):continue
                        svg=f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="{x} {y} {w} {h}" style="display:block"><defs>{BLUR}</defs>{ground if part=="ground" else air}</svg>'
                        jobs.append([f'{tmp}/{name}.png',w,h,f'<body style="margin:0"><div style="width:{w}px;height:{h}px;-webkit-mask-image:{MASKS[part]};-webkit-mask-composite:source-in">{svg}</div>']);names.append(name)
        subprocess.run(['node','-e',SHOOT],input=json.dumps(jobs),text=True,check=True)
        for name in names:Image.open(f'{tmp}/{name}.png').save(out+name+'.webp',quality=86,method=4)
    print(len(names),'pictures,',sum(os.path.getsize(out+f) for f in os.listdir(out))//1024,'KB in all')
