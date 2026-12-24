"""goldFishToolkit data import. Python 3.6+, standard library, no design writes."""
import csv
import math
import os
import re
import sys
from collections import Counter, defaultdict

FIELDS = "layer aliases z_bottom_um thickness_um rs_ohm_sq reference_layer er_eff c_area_fF_um2 c_edge_fF_um".split()


def number(value):
    x = float(value)
    if not math.isfinite(x):
        raise ValueError("non-finite number")
    return x


def clean(s):
    if not s or s == "-" or "|" in s or any(ch.isspace() or ord(ch) < 32 for ch in s):
        raise ValueError("empty or whitespace-containing name: " + repr(s))
    return s


def stack(path):
    rows, lookup = [], {}
    with open(path, encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream)
        if sorted(reader.fieldnames or []) != sorted(FIELDS):
            raise ValueError("Use LayerStack.csv header: " + ",".join(FIELDS))
        for index, row in enumerate(reader, 2):
            if None in row or None in row.values():
                raise ValueError(f"line {index}: wrong field count")
            name = clean(row["layer"].strip())
            aliases = [clean(a.strip()) for a in row["aliases"].split("|") if a.strip()]
            data = {}
            for key in FIELDS[2:]:
                value = row[key].strip()
                if key == "reference_layer":
                    data[key] = value
                elif value:
                    x = number(value)
                    if key != "z_bottom_um" and (x < 0 or (x == 0 and key != "c_edge_fF_um")):
                        raise ValueError(f"{name}: invalid {key}")
                    if key == "er_eff" and x < 1:
                        raise ValueError(f"{name}: er_eff below 1")
                    data[key] = x
            for key in [name] + aliases:
                if key in lookup:
                    raise ValueError("duplicate layer/alias " + key)
                lookup[key] = data
            rows.append((name, aliases, data))
    if not rows:
        raise ValueError("empty stack: fill in at least one data row")
    for name, aliases, row in rows:
        ref = row["reference_layer"]
        area = row.get("c_area_fF_um2")
        edge = row.get("c_edge_fF_um", 0.0)
        if ref:
            if ref not in lookup or lookup[ref] is row:
                raise ValueError(f"{name}: missing or self reference {ref}")
            other = lookup[ref]
            if all("z_bottom_um" in r and "thickness_um" in r for r in (row, other)):
                lo, hi = sorted((row, other), key=lambda r: r["z_bottom_um"])
                gap = hi["z_bottom_um"] - lo["z_bottom_um"] - lo["thickness_um"]
                if gap <= 0:
                    raise ValueError(f"{name}: overlapping reference {ref}")
                if area is None and "er_eff" in row:
                    area = 0.0088541878128 * row["er_eff"] / gap
        elif area is not None or edge or "er_eff" in row:
            raise ValueError(f"{name}: specify reference_layer for C")
        if edge and area is None:
            raise ValueError(f"{name}: edge term requires area coefficient or dielectric data")
        yield ("L", name, "|".join(aliases) or "-", row.get("rs_ohm_sq"),
               row.get("thickness_um"), ref or "-", area, edge)


SCALE = {"": 1, "t": 1e12, "g": 1e9, "meg": 1e6, "k": 1e3, "m": 1e-3,
         "u": 1e-6, "n": 1e-9, "p": 1e-12, "f": 1e-15, "a": 1e-18}
VALUE = re.compile(r"([+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?)(meg|[tgkmunpfa]?)(?:ohms?|f)?", re.I)


def spice(token):
    try:
        return number(token)
    except ValueError:
        m = VALUE.fullmatch(token)
        if not m:
            raise ValueError("unsupported RC value " + token)
        return number(m.group(1)) * SCALE[m.group(2).lower()]


class Net(object):
    __slots__ = (
        "declared",
        "cg",
        "cc",
        "rmax",
        "nr",
        "xy",
        "ends",
        "counts",
        "samples",
        "peers",
    )

    def __init__(self, declared):
        self.declared = declared
        self.cg = 0.0
        self.cc = 0.0
        self.rmax = 0.0
        self.nr = 0
        self.xy = ()
        self.ends = ()
        self.counts = Counter()
        self.samples = []
        self.peers = defaultdict(float)


def validate_dspf(path):
    # Check content, not the filename. Never interpret an RVE/SKILL script.
    head = sub = ended = False
    nets = 0
    with open(path, encoding="utf-8-sig") as stream:
        for raw in stream:
            line = raw.strip()
            if not line:
                continue
            if not head:
                if re.fullmatch(r"\*\|DSPF\s+\d+(?:\.\d+)*", line, re.I):
                    head = True
                elif not line.startswith("*") or line.startswith("*|"):
                    raise ValueError("DSPF only: missing *|DSPF version header")
                continue
            if line[:1] not in ".*":
                continue
            tag = line.split(None, 1)[0].upper()
            if tag == ".SUBCKT":
                if sub:
                    raise ValueError("one flat DSPF .SUBCKT required")
                sub = True
            elif tag == "*|NET":
                if not sub or ended:
                    raise ValueError("misplaced *|NET")
                nets += 1
            elif tag == ".ENDS":
                if not sub or ended:
                    raise ValueError("misplaced .ENDS")
                ended = True
            elif tag in {"*|DSPF", ".INCLUDE", ".INC", ".LIB"}:
                raise ValueError("one self-contained DSPF required")
    if not (head and sub and ended and nets):
        raise ValueError("DSPF only: require *|DSPF, .SUBCKT, *|NET, .ENDS")


def records(path):
    with open(path, encoding="utf-8-sig") as stream:
        for raw in stream:
            line = raw.strip()
            if line.lower().startswith(("* instance section", ".ends")):
                break
            if line:
                yield line


def dspf(path):
    validate_dspf(path)
    # Resolve all nodes before processing coupling to later net sections.
    nets, owner, coords, grounds = {}, {}, {}, {"0"}
    current = design = None
    positions = defaultdict(dict)
    delimiter = ":"
    stats = Counter()
    for line in records(path):
        if line[:2] != "*|" and not line.startswith("."):
            continue
        parts = line.split()
        tag = parts[0].upper()
        if tag == "*|DELIMITER":
            delimiter = parts[1]
        elif tag == "*|GROUND_NET":
            grounds.add(parts[1])
        elif tag == ".SUBCKT":
            if design:
                raise ValueError("use a single flat DSPF subckt")
            design = clean(parts[1])
        elif tag == "*|NET":
            current = clean(parts[1])
            if current in nets:
                raise ValueError("duplicate net " + current)
            nets[current] = Net(spice(parts[2]) * 1e15)
            owner[current] = current
        elif tag in ("*|S", "*|P", "*|I") and current:
            fields = line[3:].strip().strip("()").split()
            node = fields[0]
            if node in owner and owner[node] != current:
                raise ValueError("ambiguous node " + node)
            owner[node] = current
            pos = {"*|S": 1, "*|P": 3, "*|I": 5}[tag]
            if len(fields) >= pos+2:
                try:
                    coords[node] = tuple(number(v) for v in fields[pos:pos+2])
                except ValueError:
                    continue
                # Keep every distinct extraction location for reverse lookup.
                # A missing explicit layer is unknown, never a guessed layer.
                layer = "-"
                for token in fields[pos+2:]:
                    match = re.fullmatch(r"\$?LAYER=([A-Za-z0-9_.+-]+)", token, re.I)
                    if match:
                        layer = match.group(1)
                        break
                positions[(current, layer)][coords[node]] = None
                # A bounded preview for layouts without stored connectivity.
                if len(nets[current].samples) < 64 and tag == "*|S":
                    nets[current].samples.append(coords[node])
                if not nets[current].xy:
                    nets[current].xy = coords[node]
    if not nets or not design:
        raise ValueError("Expected flat DSPF with .SUBCKT and *|NET")
    def resolve(node):
        if node in owner:
            return owner[node]
        base, sep, index = node.rpartition(delimiter)
        if sep and index.isdigit() and base in nets:
            return base
        return None
    started = False
    for line in records(path):
        if line[:5].upper() == "*|NET":
            started = True
        if not started:
            continue
        kind = line[0].upper()
        if kind not in ("R", "C"):
            continue
        fields = line.split()
        if len(fields) < 4:
            raise ValueError("short RC record " + fields[0])
        _, a, b, token = fields[:4]
        value = spice(token)
        na, nb = resolve(a), resolve(b)
        if kind == "R":
            if not na or na != nb or value < 0:
                stats["unassigned"] += 1
                continue
            net = nets[na]
            net.nr += 1
            stats["R"] += 1
            if net.nr == 1 or value > net.rmax:
                net.rmax = value
                net.ends = (coords.get(a, ()) + coords.get(b, ()))
        else:
            ff = value * 1e15
            if a in grounds or b in grounds:
                n = nb if a in grounds else na
                if not n:
                    stats["unassigned"] += 1
                    continue
                nets[n].cg += ff
            elif not na or not nb:
                stats["unassigned"] += 1
                continue
            elif na != nb:
                for left, right in ((na, nb), (nb, na)):
                    nets[left].cc += ff
                    nets[left].peers[right] += ff
                    nets[left].counts[right] += 1
            else:
                stats["internalC"] += 1
            stats["C"] += 1
    yield ("D", design, stats["R"], stats["C"], stats["unassigned"], stats["internalC"])
    for name, net in sorted(nets.items(), key=lambda pair: -pair[1].declared):
        ranked = sorted(net.peers.items(), key=lambda item: (-item[1], item[0]))
        peer = ranked[0][0] if ranked else "-"
        xy = net.ends or net.xy
        yield ("N", name, net.declared, net.cg, net.cc, net.rmax if net.nr else None,
               net.nr, peer, net.peers.get(peer, 0.), *xy, *(None,)*(4-len(xy)))


        for other, ff in ranked:
            yield ("P", name, other, ff, net.counts[other])
        for i in range(0, len(net.samples), 8):
            yield ("X", name, *(v for pt in net.samples[i:i+8] for v in pt))


    for (name, layer), points in positions.items():
        group = []
        for pt in points:
            group.extend(pt)
            if len(group) == 32:
                yield ("K", name, layer, *group)
                group = []
        if group:
            yield ("K", name, layer, *group)


def encode(record):
    return "\t".join("-" if x is None else format(x, ".12g") if isinstance(x, float)
                     else str(x) for x in record) + "\n"


def main():
    mode, source, *dest = sys.argv[1:]
    try:
        rows = list({"stack": stack, "dspf": dspf}[mode](source))
        text = "".join(map(encode, rows)) + "DONE\n"
    except Exception as exc:
        text = "ERROR\t" + " ".join(str(exc).split()) + "\n"
    if dest:
        with os.fdopen(
            os.open(dest[0], os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600),
            "w",
            encoding="utf-8",
            errors="replace",
        ) as out:
            out.write(text)
    else:
        sys.stdout.write(text)
    return int(text.startswith("ERROR"))


if __name__ == "__main__":
    sys.exit(main())
