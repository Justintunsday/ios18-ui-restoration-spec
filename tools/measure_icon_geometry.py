"""Read geometry metadata from an extracted iPhone arm64e cache. No binary export."""
import pathlib, struct, sys, re, math
from struct import unpack_from as U
import capstone

def u(b,i=0):return U('<I',b,i)[0]
def q(b,i=0):return U('<Q',b,i)[0]
def z(b,i):return b[i:].split(b'\0',1)[0].decode(errors='replace')
base=pathlib.Path(sys.argv[1])
main=base.read_bytes()
maps=[]
for path in [base,*base.parent.glob(base.name+'.*')]:
    if not path.is_file():continue
    with path.open('rb') as f:h=f.read(16384)
    if not h.startswith(b'dyld_v1'):continue
    for j in range(u(h,20)):
        a,n,o=U('<QQQ',h,u(h,16)+32*j)
        if n:maps.append((a,a+n,o,path))
def read(addr,size):
    for a,b,o,path in maps:
        if a<=addr<b:
            with path.open('rb') as f:
                f.seek(o+addr-a)
                return f.read(min(size,b-addr))
    raise ValueError(hex(addr))
images={z(main,u(main,p+24)).split('/')[-1]:q(main,p) for p in range(u(main,448),u(main,448)+32*u(main,452),32) if ".framework/" in z(main,u(main,p+24))}
origin=q(main,224)
opts=read(origin+q(main,464),72)
sel=origin+q(opts,48)
print('images',len(images),'selector base',hex(sel))
cs=capstone.Cs(capstone.CS_ARCH_ARM64,0)

def measure(image):
    addr=images[image]
    h=read(addr,16384)
    mem={};sects={};p=32
    for _ in range(u(h,16)):
        if u(h,p)==25 and z(h,p+8)!='__LINKEDIT':
            a,n=U('<QQ',h,p+24)
            mem[a]=read(a,n)
            for k in range(u(h,p+64)):
                t=p+72+80*k
                sects[z(h,t)[:16]]=U('<QQ',h,t+32)
        p+=u(h,p+4)
    def get(a,n=8):
        for b,t in mem.items():
            if b<=a<b+len(t):return t[a-b:a-b+n]
        return read(a,n)
    def ptr(a):
        x=q(get(a))
        return origin+(x&0x3ffffffff) if x else 0
    def rel(a):return a+U('<i',get(a),0)[0]
    def string(a):return z(get(a,300),0)
    def stub(a):
        x,y=U('<II',get(a))
        off=((x>>5&0x7ffff)<<2)|(x>>29&3)
        if off>=1<<20:off-=1<<21
        return string(ptr((a&~4095)+off*4096+8*(y>>10&4095)))
    st,sz=sects['__objc_stubs']
    cl,n=sects['__objc_classlist']
    methods={}
    for i in range(0,n,8):
        c=ptr(cl+i)
        ro=ptr(c+32)&~7
        name=string(ptr(ro+24))
        if name not in ['ISContinuousRoundedRect','ISShapeCompositorResource','ISDefaults','SBDockView','SBHDefaultIconListLayoutProvider','SBHRootFolderVisualConfiguration']:continue
        for kind,r in [('-',ro),('+',ptr(ptr(c)+32)&~7)]:
            t=ptr(r+32)
            if not t or not u(get(t))&0x80000000:continue
            for j in range(u(get(t+4))):
                m=t+8+j*12
                key=string(sel+u(get(m)))
                methods[kind+name+'.'+key]=rel(m+8)
    print(image,hex(addr),len(methods),'methods')
    print([k for k in methods if re.search('corner|dock|glass|solarium',k,re.I)][:75])
    seen=set()
    def analyze(a,limit,depth):
        if a in seen or len(seen)>35:return
        seen.add(a)
        pages={};calls=[];events=[]
        for i in cs.disasm(get(a,limit),a):
            op=i.mnemonic;args=i.op_str
            if op.startswith('ret'):break
            if op=='adrp':
                x,v=args.split(', #')
                pages[x]=int(v,16)
            if op=='ldr' and args.startswith('d'):
                m=re.match(r'(d\d+), \[(x\d+)(?:, #(0x\w+|\d+))?\]',args)
                if m and m[2] in pages:
                    target=pages[m[2]]+int(m[3] or '0',0)
                    if addr<=target<addr+len(mem[addr]):
                        val=U('<d',get(target))[0]
                        if 0.001<abs(val)<500:
                            events.append((i.address,op,m[1],round(val,9)))
            if op in ('fmov','fmul','fsub','fadd','fcsel') and args.startswith('d'):
                events.append((i.address,op,args))
            if op in ('bl','b') and args.startswith('#'):
                dst=int(args[1:],16)
                if st<=dst<st+sz:
                    try:key=stub(dst)
                    except Exception:continue
                    if re.search('corner|radius|platter|dock|screenType|solarium',key,re.I):
                        events.append((i.address,key))
                elif addr<=dst<st and op=='bl':
                    calls.append(dst)
                    events.append((i.address,'helper',hex(dst)))
        if depth==0 or any('0.26' in str(x) or '0.225' in str(x) or 'orner' in str(x) for x in events):
            print('metrics',hex(a),[(hex(e[0]),*e[1:]) for e in events][:120])
        if depth<2:
            for dst in calls:analyze(dst,1024,depth+1)
    for k,a in methods.items():
        if k.split('.')[-1] in ['_cornerRadiusForSize:','continuousCornerRadiusForSize:','_updateCornerRadii','configureRootFolderConfiguration:forScreenType:layoutOptions:','getDockViewMetrics:','initWithDockListView:forSnapshot:']:
            print(k,hex(a))
            analyze(a,8192,0)
    return len(methods)
for name in ['IconServices','SpringBoardHome']:
    assert measure(name)>0

