"""Read-only IPA preflight. Check primary icon stacks using BOM keys, not string hits."""
import plistlib
import re
import struct
import sys
from zipfile import ZipFile


def inspect_ipa(path):
    with ZipFile(path) as ipa:
        info, = [n for n in ipa.namelist() if re.fullmatch(r'Payload/[^/]+\.app/Info.plist', n)]
        meta = plistlib.loads(ipa.read(info))
        primary = meta['CFBundleIcons']['CFBundlePrimaryIcon']['CFBundleIconName']
        car = ipa.read(info.removesuffix('Info.plist') + 'Assets.car')
    if car[:8] != b'BOMStore':
        raise ValueError('not a BOM catalog')
    index, _, offset = struct.unpack_from('>III', car, 16)

    def block(i):
        pos, size = struct.unpack_from('>II', car, index + 4 + 8*i)
        if pos + size > len(car):
            raise ValueError('truncated block')
        return memoryview(car)[pos:pos+size]

    variables = {}
    count, = struct.unpack_from('>I', car, offset)
    offset += 4
    for _ in range(count):
        number, length = struct.unpack_from('>IB', car, offset)
        offset += 5
        variables[car[offset:offset+length]] = block(number)
        offset += length

    def items(tree):
        page, = struct.unpack_from('>I', variables[tree], 8)
        visited = set()
        while page:
            if page in visited:
                raise ValueError('cyclic tree')
            visited.add(page)
            buf = block(page)
            leaf, n, page = struct.unpack_from('>HHI', buf)
            if not leaf:
                page, = struct.unpack_from('>I', buf, 12)
                continue
            for j in range(n):
                value, key = struct.unpack_from('>II', buf, 12 + 8*j)
                yield bytes(block(key)), block(value)

    fmt = variables[b'KEYFORMAT']
    fields = [x for x, in struct.iter_unpack('<I', fmt[12:])]
    appearances = {int.from_bytes(v, 'little'): k.decode() for k, v in items(b'APPEARANCEKEYS')}
    roots = {}
    for key, entry in items(b'RENDITIONS'):
        if entry[:4] != b'ISTC' or entry[36:38] != b'\xfb\x03':
            continue
        if bytes(entry[40:168]).split(b'\0')[0] != (primary+'.iconstack').encode():
            continue
        appearance, = struct.unpack_from('<H', key, 2*fields.index(7))
        kind, length, layers = struct.unpack_from('<III', entry, 184)
        if kind == 1012 and length >= 8 and length <= len(entry)-192:
            roots[appearances.get(appearance, str(appearance))] = layers
    return meta['CFBundleIdentifier'], primary, roots


if __name__ == '__main__':
    for arg in sys.argv[1:]:
        try:
            print(*inspect_ipa(arg))
        except (KeyError, ValueError, struct.error) as exc:
            print(arg, 'unsupported catalog', exc)

