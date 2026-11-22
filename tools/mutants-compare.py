import re, sys, collections


def load(path):
    out = {}
    cur = None
    for line in open(path):
        line = line.rstrip("\n")
        if line.startswith("MUTANT"):
            n = int(line.split()[1])
            cur = {"desc": line, "kind": "ran", "how": set(), "panic": ""}
            out[n] = cur
        elif cur and line.startswith("PROBE compile-error"):
            cur["kind"] = "nocompile"
        elif cur and line.startswith("PROBE crashed"):
            cur["how"].add("crash")
            cur["panic"] = line.split("panic: ")[-1]
        elif cur:
            x = re.match(r"PROBE (hosted )?swarm=(\w+) killed=(\d+)/", line)
            if x and int(x.group(3)) > 0:
                cur["how"].add(("h" if x.group(1) else "e") + x.group(2))
    return out


pairs = [tuple(map(int, l.split())) for l in open(sys.argv[1])]
ctl = load(sys.argv[2])
ast = load(sys.argv[3])
c = collections.Counter()
rows = []
for old, new in pairs:
    a, b = ctl[old], ast[new]
    if a["kind"] == "nocompile" or b["kind"] == "nocompile":
        c["nocompile"] += 1
        continue
    ca, cb = bool(a["how"]), bool(b["how"])
    c[("caught" if ca else "missed") + " -> " + ("caught" if cb else "missed")] += 1
    rows.append((old, new, a, b))
print(dict(c))
for name, d, i in (("without", ctl, 0), ("with", ast, 1)):
    k = collections.Counter()
    for r in rows:
        m = r[2 + i]
        if "crash" in m["how"]:
            k["crash: " + m["panic"]] += 1
        elif m["how"]:
            k["invariant"] += 1
        else:
            k["missed"] += 1
        for h in m["how"]:
            k["by " + h] += 1
    print(name, dict(sorted(k.items())))
print("--- changed or crash")
for old, new, a, b in rows:
    if bool(a["how"]) != bool(b["how"]) or "crash" in a["how"] or "crash" in b["how"]:
        print(b["desc"][:150])
        print("    without:", sorted(a["how"]), a["panic"], "| with:", sorted(b["how"]), b["panic"])
print("--- missed by both")
for old, new, a, b in rows:
    if not a["how"] and not b["how"]:
        print(b["desc"][:160])
