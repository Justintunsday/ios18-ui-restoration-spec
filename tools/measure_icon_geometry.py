"""Read complete Dock and IconServices geometry metadata from an extracted iPhone arm64e dyld cache. No binary export."""
import pathlib, struct, sys, re, math
from struct import unpack_from as U
import capstone

def u(b, i=0): return U('<I', b, i)[0]
def q(b, i=0): return U('<Q', b, i)[0]
def s32(b, i=0): return U('<i', b, i)[0]
def z(b, i): return b[i:].split(b'\0', 1)[0].decode(errors='replace')

base = pathlib.Path(sys.argv[1])
main = base.read_bytes()
maps = []
for path in [base, *base.parent.glob(base.name + '.*')]:
    if not path.is_file():
        continue
    with path.open('rb') as f:
        h = f.read(16384)
    if not h.startswith(b'dyld_v1'):
        continue
    for j in range(u(h, 20)):
        a, n, o = U('<QQQ', h, u(h, 16) + 32 * j)
        if n:
            maps.append((a, a + n, o, path))

def read(addr, size):
    for a, b, o, path in maps:
        if a <= addr < b:
            with path.open('rb') as f:
                f.seek(o + addr - a)
                return f.read(min(size, b - addr))
    raise ValueError(hex(addr))

images = {
    z(main, u(main, p + 24)).split('/')[-1]: q(main, p)
    for p in range(u(main, 448), u(main, 448) + 32 * u(main, 452), 32)
    if '.framework/' in z(main, u(main, p + 24))
}
origin = q(main, 224)
opts = read(origin + q(main, 464), 72)
sel = origin + q(opts, 48)
print('images', len(images), 'origin', hex(origin), 'selector base', hex(sel))
cs = capstone.Cs(capstone.CS_ARCH_ARM64, 0)

def bits_to_double(val):
    try:
        d = struct.unpack('<d', struct.pack('<Q', val & 0xffffffffffffffff))[0]
        if math.isfinite(d) and (d == 0.0 or 1e-6 < abs(d) < 1e6):
            return round(d, 9)
    except Exception:
        pass
    return None

class ImageAnalyzer:
    def __init__(self, image_name):
        self.name = image_name
        self.addr = images[image_name]
        h = read(self.addr, 16384)
        self.mem = {}
        self.sects = {}
        self.text_start, self.text_size = 0, 0
        p = 32
        for _ in range(u(h, 16)):
            if u(h, p) == 25 and z(h, p + 8) != '__LINKEDIT':
                a, n = U('<QQ', h, p + 24)
                self.mem[a] = read(a, n)
                for k in range(u(h, p + 64)):
                    t = p + 72 + 80 * k
                    sname = z(h, t)[:16]
                    sa, sn = U('<QQ', h, t + 32)
                    self.sects[sname] = (sa, sn)
                    if sname == '__text':
                        self.text_start, self.text_size = sa, sn
            p += u(h, p + 4)
        self.st, self.sz = self.sects['__objc_stubs']

    def get(self, a, n=8):
        for b, t in self.mem.items():
            if b <= a < b + len(t):
                return t[a - b:a - b + n]
        return read(a, n)

    def ptr(self, a):
        x = q(self.get(a))
        return origin + (x & 0x3ffffffff) if x else 0

    def rel(self, a):
        return a + s32(self.get(a), 0)

    def string(self, a):
        return z(self.get(a, 300), 0)

    def stub(self, a):
        x, y = U('<II', self.get(a))
        off = ((x >> 5 & 0x7ffff) << 2) | (x >> 29 & 3)
        if off >= 1 << 20:
            off -= 1 << 21
        return self.string(self.ptr((a & ~4095) + off * 4096 + 8 * (y >> 10 & 4095)))

    def in_text(self, a):
        return self.text_start <= a < self.text_start + self.text_size

    def load_methods(self, class_names):
        cl, n = self.sects['__objc_classlist']
        methods = {}
        for i in range(0, n, 8):
            c = self.ptr(cl + i)
            ro = self.ptr(c + 32) & ~7
            name = self.string(self.ptr(ro + 24))
            if name not in class_names:
                continue
            for kind, r in [('-', ro), ('+', self.ptr(self.ptr(c) + 32) & ~7)]:
                t = self.ptr(r + 32)
                if not t or not u(self.get(t)) & 0x80000000:
                    continue
                for j in range(u(self.get(t + 4))):
                    m = t + 8 + j * 12
                    key = self.string(sel + u(self.get(m)))
                    methods[kind + name + '.' + key] = self.rel(m + 8)
        return methods

    def find_func_end(self, start, max_bytes=4096):
        data = self.get(start, max_bytes)
        insns = list(cs.disasm(data, start))
        max_tgt = start
        end_idx = len(insns)
        for idx, ins in enumerate(insns):
            if idx > 0 and ins.mnemonic == 'pacibsp' and ins.address > max_tgt:
                end_idx = idx
                break
            if ins.mnemonic.startswith('b') and ins.op_str.startswith('#'):
                try:
                    t = int(ins.op_str[1:], 16)
                    if start <= t < start + max_bytes and t > max_tgt:
                        max_tgt = t
                except Exception:
                    pass
            elif ins.mnemonic in ('cbz', 'cbnz', 'tbz', 'tbnz'):
                m = re.search(r'#(0x[0-9a-fA-F]+)$', ins.op_str)
                if m:
                    t = int(m.group(1), 16)
                    if start <= t < start + max_bytes and t > max_tgt:
                        max_tgt = t
            if ins.mnemonic in ('ret', 'retab') and ins.address >= max_tgt:
                end_idx = idx + 1
                break
        return insns[:end_idx]

    def dump_func(self, label, start, max_bytes=4096, max_lines=450):
        print(f'\n=== FUNC {label} @ {hex(start)} ===')
        insns = self.find_func_end(start, max_bytes)
        pages = {}
        xvals = {}
        helpers = []
        jtables = []
        lines = 0
        for idx, ins in enumerate(insns):
            op = ins.mnemonic
            args = ins.op_str
            note = ''
            if op == 'adrp':
                r, v = args.split(', #')
                pages[r] = int(v, 16)
            elif op == 'add':
                m = re.match(r'(x\d+), (x\d+), #(0x[0-9a-fA-F]+|\d+)', args)
                if m and m[2] in pages:
                    pages[m[1]] = pages[m[2]] + int(m[3], 0)
            elif op == 'mov':
                m = re.match(r'([xw]\d+), #(0x[0-9a-fA-F]+|\d+)', args)
                if m:
                    xvals[m[1]] = int(m[2], 0)
                    if m[1].startswith('x') and xvals[m[1]] >= 0x3f00000000000000:
                        d = bits_to_double(xvals[m[1]])
                        if d is not None:
                            note = f' ; double={d}'
            elif op == 'movk':
                m = re.match(r'([xw]\d+), #(0x[0-9a-fA-F]+|\d+)(?:, lsl #(\d+))?', args)
                if m and m[1] in xvals:
                    sh = int(m[3] or '0')
                    val = int(m[2], 0)
                    xvals[m[1]] = (xvals[m[1]] & ~(0xffff << sh)) | (val << sh)
                    if m[1].startswith('x'):
                        d = bits_to_double(xvals[m[1]])
                        if d is not None:
                            note = f' ; double={d}'
            elif op == 'fmov':
                m = re.match(r'd\d+, (x\d+)', args)
                if m and m[1] in xvals:
                    d = bits_to_double(xvals[m[1]])
                    if d is not None:
                        note = f' ; double={d}'
            elif op == 'ldr':
                m = re.match(r'([dsq]\d+), \[(x\d+)(?:, #(0x[0-9a-fA-F]+|\d+))?\]', args)
                if m and m[2] in pages:
                    target = pages[m[2]] + int(m[3] or '0', 0)
                    try:
                        if m[1].startswith('d'):
                            val = U('<d', self.get(target, 8))[0]
                            note = f' ; [{hex(target)}] d={round(val, 9)}'
                        elif m[1].startswith('s'):
                            val = U('<f', self.get(target, 4))[0]
                            note = f' ; [{hex(target)}] f={round(val, 7)}'
                        elif m[1].startswith('q'):
                            v0, v1 = U('<dd', self.get(target, 16))
                            note = f' ; [{hex(target)}] q=({round(v0, 6)}, {round(v1, 6)})'
                    except Exception:
                        pass
            elif op == 'ldrsw':
                m = re.match(r'x\d+, \[(x\d+), x\d+, lsl #2\]', args)
                if m and m[1] in pages and idx + 1 < len(insns) and insns[idx + 1].mnemonic == 'adr':
                    jtables.append((pages[m[1]], insns[idx + 1].address))
                    note = f' ; jtable@{hex(pages[m[1]])} base={hex(insns[idx+1].address)}'
            elif op in ('bl', 'b') and args.startswith('#'):
                dst = int(args[1:], 16)
                if self.st <= dst < self.st + self.sz:
                    try:
                        note = f' ; @{self.stub(dst)}'
                    except Exception:
                        pass
                elif self.in_text(dst) and op == 'bl':
                    helpers.append(dst)
                    note = f' ; local_helper {hex(dst)}'
            if lines < max_lines:
                print(f'  {hex(ins.address)}: {op:8s} {args}{note}')
                lines += 1
        if len(insns) > max_lines:
            print(f'  ... ({len(insns) - max_lines} more insns truncated)')
        # Dump any jump tables found (up to 35 entries)
        for tbl_addr, adr_base in jtables:
            print(f'  [JTABLE @ {hex(tbl_addr)} base={hex(adr_base)}]')
            for k in range(36):
                try:
                    off = s32(self.get(tbl_addr + k * 4, 4))
                    tgt = adr_base + off
                    if not (start - 0x400 <= tgt < start + max_bytes + 0x1000):
                        if k >= 28:
                            break
                    print(f'    idx={k:2d} -> {hex(tgt)}')
                except Exception:
                    break
        return helpers

# ============================================================================
# 1. IconServices (22F76)
# ============================================================================
is_img = ImageAnalyzer('IconServices')
is_methods = is_img.load_methods([
    'ISContinuousRoundedRect', 'ISShapeCompositorResource', 'ISDefaults',
    'ISiOSAppRecipe', 'ISImageDescriptor', 'ISCompositor'
])
print('\n================ ICONSERVICES (22F76) ================')
print('All matched IconServices methods:', sorted(is_methods.keys()))
is_targets = [
    '-ISContinuousRoundedRect._cornerRadiusForSize:',
    '-ISContinuousRoundedRect.imageForSize:scale:',
    '+ISShapeCompositorResource.continuousCornerRadiusForSize:',
    '-ISiOSAppRecipe.layerTreeForSize:scale:',
    '-ISiOSAppRecipe.shouldApplyMask',
    '-ISiOSAppRecipe.shouldDrawBorder',
    '-ISImageDescriptor.continuousCornerRadius',
    '-ISImageDescriptor.shouldApplyMask',
]
seen_is = set()
for k in is_targets:
    if k in is_methods:
        helpers = is_img.dump_func(k, is_methods[k], max_bytes=2048, max_lines=250)
        for h in helpers:
            if h not in seen_is:
                seen_is.add(h)
                is_img.dump_func(f'helper_of_{k}_{hex(h)}', h, max_bytes=2048, max_lines=220)
for k, a in sorted(is_methods.items()):
    if k.startswith('-ISiOSAppRecipe.') or (k.startswith('-ISDefaults.') and re.search('corner|radius|glass|solarium|legacy|mask', k, re.I)):
        if k not in is_targets:
            is_img.dump_func(k, a, max_bytes=1024, max_lines=120)

# ============================================================================
# 2. SpringBoardHome (22F76)
# ============================================================================
sbh = ImageAnalyzer('SpringBoardHome')
sbh_methods = sbh.load_methods([
    'SBDockView', 'SBHDefaultIconListLayoutProvider',
    'SBHRootFolderVisualConfiguration', 'SBHAdjustableRootIconListLayoutProvider'
])
print('\n================ SPRINGBOARDHOME (22F76) ================')
print('Dock/Layout methods:', sorted([k for k in sbh_methods if re.search('dock|corner|rootFolder|iconSize|layout|visual|grid|screen', k, re.I)]))

for k in [
    '-SBDockView._updateCornerRadii',
    '-SBDockView.getDockViewMetrics:',
    '-SBDockView.dockHeight',
    '-SBDockView.layoutSubviews',
]:
    if k in sbh_methods:
        sbh.dump_func(k, sbh_methods[k], max_bytes=2048, max_lines=250)

# Inspect configureRootFolderConfiguration:forScreenType:layoutOptions: specifically around setDock* calls!
cfg_key = '-SBHDefaultIconListLayoutProvider.configureRootFolderConfiguration:forScreenType:layoutOptions:'
cfg_addr = sbh_methods[cfg_key]
cfg_insns = sbh.find_func_end(cfg_addr, max_bytes=16384)
print(f'\n=== SCAN {cfg_key} @ {hex(cfg_addr)} (total insns={len(cfg_insns)}) ===')
dock_helpers = []
for idx, ins in enumerate(cfg_insns):
    if ins.mnemonic in ('bl', 'b') and ins.op_str.startswith('#'):
        dst = int(ins.op_str[1:], 16)
        if sbh.st <= dst < sbh.st + sbh.sz:
            try:
                sname = sbh.stub(dst)
            except Exception:
                continue
            if re.search('dock|corner', sname, re.I):
                print(f'  MATCH @{hex(ins.address)} -> {sname}')
                # Print window [-36, +6] around match with constant annotations
                lo = max(0, idx - 36)
                hi = min(len(cfg_insns), idx + 6)
                lpages = {}
                lxvals = {}
                for j in range(lo, hi):
                    ji = cfg_insns[j]
                    extra = ''
                    if ji.mnemonic == 'adrp':
                        rr, vv = ji.op_str.split(', #')
                        lpages[rr] = int(vv, 16)
                    elif ji.mnemonic == 'mov':
                        mm = re.match(r'([xw]\d+), #(0x[0-9a-fA-F]+|\d+)', ji.op_str)
                        if mm:
                            lxvals[mm[1]] = int(mm[2], 0)
                            if mm[1].startswith('x') and lxvals[mm[1]] >= 0x3f00000000000000:
                                dd = bits_to_double(lxvals[mm[1]])
                                if dd is not None: extra = f' ; double={dd}'
                    elif ji.mnemonic == 'fmov':
                        mm = re.match(r'd\d+, (x\d+)', ji.op_str)
                        if mm and mm[1] in lxvals:
                            dd = bits_to_double(lxvals[mm[1]])
                            if dd is not None: extra = f' ; double={dd}'
                    elif ji.mnemonic == 'ldr':
                        mm = re.match(r'([dsq]\d+), \[(x\d+)(?:, #(0x[0-9a-fA-F]+|\d+))?\]', ji.op_str)
                        if mm and mm[2] in lpages:
                            t2 = lpages[mm[2]] + int(mm[3] or '0', 0)
                            try:
                                if mm[1].startswith('d'):
                                    extra = f' ; [{hex(t2)}] d={round(U("<d", sbh.get(t2, 8))[0], 9)}'
                                elif mm[1].startswith('q'):
                                    v0, v1 = U('<dd', sbh.get(t2, 16))
                                    extra = f' ; [{hex(t2)}] q=({round(v0, 6)}, {round(v1, 6)})'
                            except Exception:
                                pass
                    elif ji.mnemonic in ('bl', 'b') and ji.op_str.startswith('#'):
                        d2 = int(ji.op_str[1:], 16)
                        if sbh.st <= d2 < sbh.st + sbh.sz:
                            try: extra = f' ; @{sbh.stub(d2)}'
                            except Exception: pass
                        elif sbh.in_text(d2) and ji.mnemonic == 'bl':
                            extra = f' ; local_helper {hex(d2)}'
                            if d2 not in dock_helpers:
                                dock_helpers.append(d2)
                    print(f'    {hex(ji.address)}: {ji.mnemonic:8s} {ji.op_str}{extra}')

print('\nDock helpers referenced near setDock*:', [hex(x) for x in dock_helpers])

# Recursively dump all dock helpers up to depth 2!
seen_sbh = set()
queue = [(h, 0, 'dock_helper') for h in dock_helpers]
while queue:
    addr_h, depth, tag = queue.pop(0)
    if addr_h in seen_sbh or depth > 2:
        continue
    seen_sbh.add(addr_h)
    sub = sbh.dump_func(f'{tag}_d{depth}_{hex(addr_h)}', addr_h, max_bytes=4096, max_lines=320)
    for sh in sub:
        if sh not in seen_sbh:
            queue.append((sh, depth + 1, f'sub_of_{hex(addr_h)}'))

# Also scan configureIconGridSizeClassSizes / makeLayout / iconSize helpers in SBHDefaultIconListLayoutProvider
for k, a in sorted(sbh_methods.items()):
    if 'SBHDefaultIconListLayoutProvider' in k and re.search('iconSize|grid|layout|screenType|rootFolder', k, re.I) and k != cfg_key:
        print(f'  Other SBHDefaultIconListLayoutProvider method: {k} @ {hex(a)}')

# Dump the icon size / corner radius helpers found in run 50822402460 or via scanning configureRootFolderConfiguration
# Find all local helpers called by configureRootFolderConfiguration
all_cfg_helpers = []
for ins in cfg_insns:
    if ins.mnemonic == 'bl' and ins.op_str.startswith('#'):
        d2 = int(ins.op_str[1:], 16)
        if sbh.in_text(d2) and d2 not in all_cfg_helpers:
            all_cfg_helpers.append(d2)
print('\nAll unique local helpers in configureRootFolderConfiguration:', [hex(x) for x in all_cfg_helpers])

# Also inspect SBHAdjustableRootIconListLayoutProvider methods mentioning dock or corner
for k, a in sorted(sbh_methods.items()):
    if 'SBHAdjustableRootIconListLayoutProvider' in k and re.search('dock|corner|rootFolder', k, re.I):
        sbh.dump_func(k, a, max_bytes=2048, max_lines=160)

# Dump exact 22F76 lookup tables and tail-called icon-size / list-inset helpers for screenType 0..28
print('\n================ EXACT 22F76 TABLES & HELPERS ================')
# 1. Check which framework defines ISImageDescriptor
for fw_name in ('IconServices', 'IconFoundation'):
    if fw_name in images:
        ia = ImageAnalyzer(fw_name)
        m = ia.load_methods(['ISImageDescriptor', 'IFImageDescriptor', 'ISShapeCompositorResource', 'ISContinuousRoundedRect'])
        if m:
            print(f'[{fw_name}] matched descriptor/shape methods:', sorted(m.keys()))
            for k in sorted(m.keys()):
                if re.search('corner|radius|mask|solarium|continuous', k, re.I):
                    ia.dump_func(f'{fw_name}:{k}', m[k], max_bytes=1024, max_lines=120)

# 2. Follow tail-calls (`b #addr` in __text) from dock_helpers too!
tail_targets = []
for addr_h in list(seen_sbh):
    insns = sbh.find_func_end(addr_h, max_bytes=4096)
    for ins in insns:
        if ins.mnemonic == 'b' and ins.op_str.startswith('#'):
            dst = int(ins.op_str[1:], 16)
            if sbh.in_text(dst) and not (addr_h <= dst < addr_h + 4096) and dst not in seen_sbh and dst not in tail_targets:
                tail_targets.append(dst)
print('Tail-call helpers from dock_helpers:', [hex(x) for x in tail_targets])
for t in tail_targets:
    sbh.dump_func(f'tail_helper_{hex(t)}', t, max_bytes=2048, max_lines=220)

# 3. Dump the screenType corner radius table (loaded by 0x1d81a5f84 -> adrp+add) and list insets helper (0x1d82c7950)
# Find the helper called right before dock calculations in configureRootFolderConfiguration
for ins in cfg_insns:
    if ins.mnemonic == 'bl' and ins.op_str.startswith('#'):
        dst = int(ins.op_str[1:], 16)
        if dst in (0x1d82c7950, 0x1d834ed00, 0x1d834eba8, 0x1d81a5f84):
            pass

# Explicitly dump key 22F76 SpringBoardHome addresses discovered in run 51004774855
for label, addr in [
    ('sbh_icon_size_decode_0x1d834ed00', 0x1d834ed00),
    ('sbh_list_insets_0x1d82c7950', 0x1d82c7950),
    ('sbh_configure_dock_block', 0x1d83aca90),
]:
    if sbh.in_text(addr):
        sbh.dump_func(label, addr, max_bytes=1600, max_lines=280)

# Dump 22F76 double tables referenced by 0x1d81a5f84 (screen corner radii) and 0x1d82c7950 (portrait list insets)
def dump_double_table(label, base_addr, count):
    print(f'\n[TABLE {label} @ {hex(base_addr)}]')
    try:
        raw = sbh.get(base_addr, count * 8)
        for i in range(count):
            val = U('<d', raw, i * 8)[0]
            print(f'  [{i:2d}] (+0x{i*8:03x}) = {round(val, 6)}')
    except Exception as e:
        print('  ERR:', e)

dump_double_table('screenCornerRadius (screenType-3)', 0x1d8434438, 28)
# In 0x1d82c7950, dump the structs/doubles around 0x1d8435080 + 0x480 (screenType 21) and nearby offsets
dump_double_table('listInsets_screenType21_base_0x1d8435500', 0x1d8435080 + 0x480, 24)
# Also dump the full 0x1d8435080 region in 8-double strides (64 bytes or 72 bytes) to confirm exact struct layout
print('\n[SCAN 0x1d82c7950 jtable + table offsets]')
if sbh.in_text(0x1d82c7950):
    insns = sbh.find_func_end(0x1d82c7950, max_bytes=3072)
    pages = {}
    for ins in insns:
        if ins.mnemonic == 'adrp':
            r, v = ins.op_str.split(', #')
            pages[r] = int(v, 16)
        elif ins.mnemonic == 'add':
            m = re.match(r'(x\d+), (x\d+), #(0x[0-9a-fA-F]+|\d+)', ins.op_str)
            if m and m[2] in pages:
                pages[m[1]] = pages[m[2]] + int(m[3], 0)
                if pages[m[1]] >= 0x1d8435000 and pages[m[1]] < 0x1d8436000:
                    t = pages[m[1]]
                    vals = [round(U('<d', sbh.get(t + k * 8, 8))[0], 4) for k in range(8)]
                    print(f'  @{hex(ins.address)} -> {hex(t)}: {vals}')

