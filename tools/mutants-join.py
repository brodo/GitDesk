import re, sys, collections
sim = {}; cur = None
for line in open(sys.argv[1]):
    line = line.rstrip("\n")
    if line.startswith("MUTANT"):
        n = int(line.split()[1]); cur = {"desc": line, "caught": False, "kind": "ran"}; sim[n] = cur
    elif cur and line.startswith("PROBE compile-error"): cur["kind"] = "nocompile"
    elif cur and line.startswith("PROBE crashed"): cur["kind"] = "crash"; cur["caught"] = True
    elif cur:
        x = re.match(r"PROBE (hosted )?swarm=\w+ killed=(\d+)/", line)
        if x and int(x.group(2)) > 0: cur["caught"] = True
fast = {}
for line in open(sys.argv[2]):
    x = re.match(r"FAST (\d+) (\w+)(.*)", line)
    if x: fast[int(x.group(1))] = (x.group(2), x.group(3).strip())
g = collections.defaultdict(list)
for n, m in sorted(sim.items()):
    if m["kind"] == "nocompile": g["nocompile"].append(n); continue
    f = fast[n][0] != "passed"
    g[("both" if f and m["caught"] else "fast only" if f else "sim only" if m["caught"] else "neither")].append(n)
for k in ("nocompile", "both", "fast only", "sim only", "neither"): print(k, len(g[k]))
print("fast statuses:", collections.Counter(v[0] for v in fast.values()))
by = collections.Counter()
for n in g["fast only"]:
    t = fast[n][1]; x = re.search(r"'(\w+)\.test", t); by[x.group(1) if x else t[:40]] += 1
print("fast only, by first failing file:", by.most_common(12))
print("--- sim only"); [print(sim[n]["desc"][:170]) for n in g["sim only"]]
print("--- neither"); [print(sim[n]["desc"][:170]) for n in g["neither"]]
