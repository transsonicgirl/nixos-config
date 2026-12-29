"""Sort imported film LUT presets into per-manufacturer Color / B&W categories.

Usage: affinity-luts LUT_DIR [STORE]

LUT_DIR is the tree of .cube files the presets were imported from, laid out as
Color/<manufacturer>/*.cube and Black-and-White/<manufacturer>/*.cube. Affinity
puts every imported LUT in the adjustment panel's "Default" category; this moves
the ones it recognises (by .cube file name) into "<manufacturer> - Color" and
"<manufacturer> - B&W". Presets already in another category are left alone, so
it is safe to rerun after importing more.

Affinity must be closed: it keeps the presets in memory and rewrites the store.

STORE (adjustments.propcol) is an append-only container, undocumented, so all of
this is inferred from files Affinity wrote:
  header   magic, offset of the newest index, end of file, live/dead byte counts
  #Fil     one embedded file: "structure" (the preset tree) or a LUT's .cube text
  #FT4     index of the files changed by one save, linked to the previous index
Saving appends a new "structure" and index, which is what happens here too. The
tree must survive a byte-exact parse/serialize round trip before it is touched.
"""
import os
import shutil
import struct
import sys
import time
import zlib
from pathlib import Path

STORE = (Path.home() / ".local/share/affinity/drive_c/users" / Path.home().name
         / "AppData/Roaming/Affinity/Common/2.0/user/adjustments.propcol")
BACKUP = Path.home() / ".local/state/affinity-luts/adjustments.propcol.bak"

KINDS = {"Color": "Color", "Black-and-White": "B&W"}
BRANDS = {"CreativePack-1": "Creative Pack"}  # folder names that read badly as a category

MAGIC = b"\x00\xffKA\x0b\x00"
STRUCTURE = 1  # file id of the preset tree
BUILTIN_DEFAULT = 0x50  # flags of the visible Default category (a pristine 0x30 copy sits beside it)


class FormatError(Exception):
    pass


# --- preset tree: tagged fields, keys are 4-char codes stored reversed ---------

ARRAY, OBJECT, STRUCT, STRING, FILE = 0x80, 0x31, 0x32, 0x2B, 0x33
SCALARS = {0x03: 4, 0x07: 4, 0x08: 8, 0x09: 4, 0x0A: 8, 0x17: 16, 0x24: 16,
           0x26: 32, 0x29: 1, 0x2A: 4, 0x2F: 4, 0x34: 4}


class Obj:
    def __init__(self, cls, fields):
        self.cls, self.fields = cls, fields  # fields: [[type, key, value], ...]

    def field(self, key):
        return next((f for f in self.fields if f[1] == key), None)

    def get(self, key, default=None):
        f = self.field(key)
        return f[2] if f else default


class Reader:
    def __init__(self, data, pos):
        self.data, self.pos, self.next_id, self.classes = data, pos, 0, {}

    def take(self, n):
        if self.pos + n > len(self.data):
            raise FormatError("preset tree is truncated")
        out = self.data[self.pos:self.pos + n]
        self.pos += n
        return out

    def u8(self):
        return self.take(1)[0]

    def u32(self):
        return int.from_bytes(self.take(4), "little")

    def key(self):
        return self.take(4)[::-1].decode("latin1")

    def fields(self):
        out = []
        while (t := self.u8()) != 0:
            key, kind = self.key(), t & ~ARRAY
            if not t & ARRAY:
                value = self.value(kind)
            else:
                n = self.u32()
                if kind == STRUCT:  # the class is given once, for all elements
                    head = self.take(6)
                    value = (head, [self.struct_body() for _ in range(n)])
                elif kind == STRING:  # only ever seen empty
                    if n or self.u32():
                        raise FormatError(f"unexpected string array {key}")
                    value = []
                else:
                    value = [self.value(kind) for _ in range(n)]
            out.append([t, key, value])
        return out

    def struct_body(self):
        if self.u8() != 1:
            raise FormatError(f"unexpected null struct at {self.pos:#x}")
        return self.fields()

    def value(self, kind):
        if kind in SCALARS:
            return self.take(SCALARS[kind])
        if kind == STRING:
            return self.take(self.u32())
        if kind == FILE:
            return self.take(4), self.take(self.u32())
        if kind == STRUCT:
            present = self.u8()
            if present > 1:
                raise FormatError(f"unexpected struct flag at {self.pos:#x}")
            return (self.take(6), self.fields()) if present else None
        if kind == OBJECT:
            present = self.u8()
            if not present:
                return None
            if present != 1 or self.u32() != self.next_id:  # ids count up in stream order
                raise FormatError(f"unexpected object reference at {self.pos:#x}")
            self.next_id += 1
            return Obj(self.object_class(), self.fields())
        raise FormatError(f"unknown field type {kind:#x} at {self.pos:#x}")

    def object_class(self):
        """A class is spelled out (with its bases and defaults) on first use only."""
        start = self.pos
        known = self.u8()
        if known == 1:
            return self.key()
        name = None
        while known == 0:
            base = self.key()
            name = name or base
            self.take(2)  # version
            self.fields()
            known = self.u8()
        if known != 2:
            raise FormatError(f"unexpected class definition at {self.pos:#x}")
        self.classes[name] = self.data[start:self.pos]
        return name


class Writer:
    def __init__(self, classes):
        self.out, self.classes, self.defined, self.next_id = bytearray(), classes, set(), 0

    def u32(self, n):
        self.out += struct.pack("<I", n)

    def fields(self, fields):
        for t, key, value in fields:
            kind = t & ~ARRAY
            self.out.append(t)
            self.out += key.encode("latin1")[::-1]
            if not t & ARRAY:
                self.value(kind, value)
            elif kind == STRUCT:
                self.u32(len(value[1]))
                self.out += value[0]
                for body in value[1]:
                    self.out.append(1)
                    self.fields(body)
            elif kind == STRING:
                self.out += bytes(8)
            else:
                self.u32(len(value))
                for v in value:
                    self.value(kind, v)
        self.out.append(0)

    def value(self, kind, value):
        if kind in SCALARS:
            self.out += value
        elif kind == STRING:
            self.u32(len(value))
            self.out += value
        elif kind == FILE:
            self.out += value[0]
            self.u32(len(value[1]))
            self.out += value[1]
        elif value is None:
            self.out.append(0)
        elif kind == STRUCT:
            self.out.append(1)
            self.out += value[0]
            self.fields(value[1])
        else:
            self.out.append(1)
            self.u32(self.next_id)
            self.next_id += 1
            if value.cls in self.defined:
                self.out.append(1)
                self.out += value.cls.encode("latin1")[::-1]
            else:
                self.defined.add(value.cls)
                self.out += self.classes[value.cls]
            self.fields(value.fields)


def parse(data):
    """-> (header bytes, top-level fields, class definitions)"""
    start = data.find(b"\x03DIUM", 0, 64)
    if data[:4] != b"\x00\xffKS" or start < 0:
        raise FormatError("not a preset tree")
    r = Reader(data, start)
    fields = r.fields()
    if r.pos != len(data):
        raise FormatError("trailing data after preset tree")
    return data[:start], fields, r.classes


def serialize(head, fields, classes):
    w = Writer(classes)
    w.fields(fields)
    return head + bytes(w.out)


# --- container -----------------------------------------------------------------

class Container:
    def __init__(self, data):
        self.data = data
        if data[:6] != MAGIC or data[12:16] != b"#Inf" or data[64:68] != b"Prot":
            raise FormatError("unrecognised header")
        self.index, self.end, self.live, self.dead, _ = struct.unpack_from("<5Q", data, 16)
        if self.end != len(data) or data[self.index:self.index + 4] != b"#FT4":
            raise FormatError("header does not match the file")
        self.offset, self.size = self.find_structure()

    def find_structure(self):
        index = self.index
        while index:
            prev, _, end, _, _, count = struct.unpack_from("<5QI", self.data, index + 4)
            pos = index + 59
            for _ in range(count):
                if pos + 42 > end:
                    raise FormatError("unrecognised index entry")
                fid, known, off, size, stored, crc, packed = struct.unpack_from("<IBQQQIB", self.data, pos)
                pos += 42
                if not known:  # first appearance: name follows
                    pos += 2 + int.from_bytes(self.data[pos:pos + 2], "little")
                if fid == STRUCTURE:
                    blob = self.data[off + 4:off + 4 + stored]
                    if self.data[off:off + 4] != b"#Fil" or packed or size != stored or zlib.crc32(blob) != crc:
                        raise FormatError("preset tree is compressed or fails its checksum")
                    return off, size
            index = prev
        raise FormatError("no preset tree found")

    @property
    def structure(self):
        return self.data[self.offset + 4:self.offset + 4 + self.size]

    def with_structure(self, tree):
        now, crc = int(time.time()), zlib.crc32(tree)
        live, dead = self.live + len(tree), self.dead + self.size
        blob = b"#Fil" + tree + b"\xff" * 4
        index = self.end + len(blob)
        entry = struct.pack("<IBQQQIBII", STRUCTURE, 1, self.end, len(tree), len(tree), crc, 0, 26, crc)
        end = index + 59 + len(entry)
        table = (b"#FT4" + struct.pack("<5QIII", self.index, now, end, live, dead, 1, 0, len(entry))
                 + bytes(3) + entry)
        header = bytearray(self.data[:72])
        struct.pack_into("<5Q", header, 16, index, end, live, dead, now)
        # a save that only touches the tree bumps these by 1 and 3
        for at, step in ((56, 1), (68, 3)):
            struct.pack_into("<I", header, at, struct.unpack_from("<I", header, at)[0] + step)
        return bytes(header) + self.data[72:] + blob + table


# --- sorting -------------------------------------------------------------------

def u32(b):
    return int.from_bytes(b, "little")


def le32(n):
    return struct.pack("<I", n)


def cube_name(value):
    """File name of the .cube embedded in a preset, or None."""
    if isinstance(value, Obj):
        if value.cls == "LR3D":
            return value.get("Name", b"").decode("utf-8", "replace").removesuffix(".cube")
        value = value.fields
    if isinstance(value, (list, tuple)):
        for v in value:
            if isinstance(v, (Obj, list, tuple)) and (name := cube_name(v)):
                return name
    return None


def categories(lut_dir):
    """-> {cube name: category}"""
    out = {}
    for folder, kind in KINDS.items():
        for cube in sorted((lut_dir / folder).glob("*/*.cube")):
            brand = cube.parent.name
            out[cube.stem] = f"{BRANDS.get(brand, brand)} - {kind}"
    return out


def sort_presets(top, wanted):
    """Move presets in place. -> {category: number moved}"""
    fields = {f[1]: f for f in top}
    root, next_uid = fields["Root"][2], u32(fields["NUID"][2])
    lut = next((n for n in root.get("Chld") if n.get("ONam") == b"LUT3D"), None)
    if lut is None:
        raise FormatError("no LUT adjustment in the preset tree")
    nodes = lut.get("Chld")
    default = next((n for n in nodes if u32(n.get("Fflg", b"")) == BUILTIN_DEFAULT), None)
    if default is None:
        raise FormatError("no Default category for LUTs")

    named = {n.get("Name", b"").decode("utf-8", "replace"): n for n in nodes}
    keep, moves = [], {}
    for leaf in default.get("Levs"):
        category = wanted.get(cube_name(leaf))
        if category:
            moves.setdefault(category, []).append(leaf)
        else:
            keep.append(leaf)
    default.field("Levs")[2] = keep

    for category in sorted(moves):
        node = named.get(category)
        if node is None:
            node = Obj("PTNd", [[0x03, "_UID", le32(next_uid)], [STRING, "Name", category.encode()],
                                [ARRAY | OBJECT, "Levs", []], [ARRAY | OBJECT, "Chld", []],
                                [0x03, "CIdx", le32(1)]])
            next_uid += 1
            nodes.append(node)
        leaves = node.get("Levs")
        leaves += moves[category]
        leaves.sort(key=lambda leaf: cube_name(leaf) or "")
    fields["NUID"][2] = le32(next_uid)

    if moves:  # CIdx counts a node and everything below it
        for node in nodes:
            if node.field("CIdx"):
                node.field("CIdx")[2] = le32(1 + len(node.get("Levs")) + len(node.get("Chld")))
        lut.field("CIdx")[2] = le32(1 + sum(u32(n.get("CIdx", le32(1))) for n in nodes))
    return {c: len(v) for c, v in moves.items()}


def running():
    """PIDs of anything still using Affinity's prefix, leftover wineserver included."""
    pids = []
    for proc in Path("/proc").glob("[0-9]*"):
        try:
            env = (proc / "environ").read_bytes()
            cmd = (proc / "cmdline").read_bytes()
        except OSError:
            continue
        prefix = next((v for v in env.split(b"\0") if v.startswith(b"WINEPREFIX=")), b"")
        if b"affinity" in prefix and (b"wineserver" in cmd or b".exe" in cmd.lower()):
            pids.append(proc.name)
    return pids


def main():
    if not 2 <= len(sys.argv) <= 3:
        sys.exit(__doc__.split("\n\n")[1])
    wanted = categories(Path(sys.argv[1]))
    if not wanted:
        sys.exit(f"no .cube files found under {sys.argv[1]}")
    store = Path(sys.argv[2]) if len(sys.argv) > 2 else STORE
    if len(sys.argv) == 2 and (pids := running()):
        sys.exit("Affinity (or its wineserver) is still running; quit it first. PIDs: " + " ".join(pids))
    if not store.exists():
        sys.exit(f"{store} not found; import the LUTs in Affinity Photo first.")

    try:
        box = Container(store.read_bytes())
        head, top, classes = parse(box.structure)
        if serialize(head, top, classes) != box.structure:
            raise FormatError("preset tree does not survive a round trip")
        moved = sort_presets(top, wanted)
        if not moved:
            print("Nothing to sort: no film LUTs in the Default category.")
            return
        tree = serialize(head, top, classes)
        new = box.with_structure(tree)
        # read our own output back before letting it anywhere near the real file
        check = Container(new)
        if check.structure != tree or serialize(*parse(tree)) != tree:
            raise FormatError("rewritten store does not read back")
    except (FormatError, struct.error) as e:
        sys.exit(f"{store}: {e}; nothing was changed.")

    backup = BACKUP if len(sys.argv) == 2 else store.with_name(store.name + ".bak")
    backup.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(store, backup)
    tmp = store.with_name(store.name + ".tmp")
    tmp.write_bytes(new)
    shutil.copymode(store, tmp)
    os.replace(tmp, store)

    for category, n in sorted(moved.items()):
        print(f"{n:4}  {category}")
    print(f"Previous presets saved to {backup}")


if __name__ == "__main__":
    main()
