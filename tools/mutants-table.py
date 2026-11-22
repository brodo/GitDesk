import re, sys, collections
muts = []; cur = None
for line in open(sys.argv[1]):
    line = line.rstrip("\n")
    if line.startswith("MUTANT"):
        cur = {"desc": line, "lines": []}; muts.append(cur)
    elif cur is not None and line.startswith("PROBE"):
        cur["lines"].append(line)
cls = collections.Counter(); rows = []
for m in muts:
    L = m["lines"]; text = "\n".join(L)
    if any(l.startswith("PROBE compile-error") for l in L): cls["no-compile"] += 1; continue
    if any(l.startswith("PROBE crashed") for l in L) : cls["crash"] += 1; m["k"]="crash"; rows.append(m); continue
    if any(l.startswith("PROBE timeout") for l in L): cls["timeout"] += 1; m["k"]="timeout"; rows.append(m); continue
    r = {}
    for l in L:
        x = re.match(r"PROBE swarm=(\w+) killed=(\d)/3 ms=(\d+) problem=(.*)", l)
        if x: r["e"+x.group(1)] = (int(x.group(2)), int(x.group(3)), x.group(4))
        x = re.match(r"PROBE hosted swarm=(\w+) killed=(\d+)/128 first=(\S+) ms=(\d+) problem=(.*)", l)
        if x: r["h"+x.group(1)] = (int(x.group(2)), int(x.group(4)), x.group(5))
        x = re.match(r"PROBE swarm=(\w+) seed=(\d) found=(\w+) rounds=(\d+)", l)
        if x: r.setdefault("r"+x.group(1), []).append(int(x.group(4)))
    if len([k for k in r if k in ("eoff","eon","hoff","hon")]) < 4: cls["incomplete"] += 1; m["k"]="incomplete"; rows.append(m); continue
    m["r"] = r; m["k"] = "ran"; cls["ran"] += 1; rows.append(m)
print(dict(cls), "of", len(muts))
ran = [m for m in rows if m["k"]=="ran"]
def any_(m,k): return m["r"][k][0] > 0
for k,name in (("eoff","exploration off"),("eon","exploration on"),("hoff","hosted off"),("hon","hosted on")):
    print(name, "caught", sum(any_(m,k) for m in ran), "of", len(ran), "| seeds/sessions:", sum(m["r"][k][0] for m in ran), "| ms total", sum(m["r"][k][1] for m in ran))
print("caught by none:", sum(not any(any_(m,k) for k in ("eoff","eon","hoff","hon")) for m in ran))
print("caught by all four:", sum(all(any_(m,k) for k in ("eoff","eon","hoff","hon")) for m in ran))
print("expl on only (not off):", [m["desc"].split()[1] for m in ran if any_(m,"eon") and not any_(m,"eoff")])
print("expl off only (not on):", [m["desc"].split()[1] for m in ran if any_(m,"eoff") and not any_(m,"eon")])
print("hosted on only:", [m["desc"].split()[1] for m in ran if any_(m,"hon") and not any_(m,"hoff")])
print("hosted off only:", [m["desc"].split()[1] for m in ran if any_(m,"hoff") and not any_(m,"hon")])
print("hosted (any) but no exploration:", [m["desc"].split()[1] for m in ran if (any_(m,"hon") or any_(m,"hoff")) and not (any_(m,"eon") or any_(m,"eoff"))])
print("exploration (any) but no hosted:", [m["desc"].split()[1] for m in ran if not (any_(m,"hon") or any_(m,"hoff")) and (any_(m,"eon") or any_(m,"eoff"))])
both = [m for m in ran if any_(m,"eon") and any_(m,"eoff")]
import statistics
def med(m,k): return statistics.median(m["r"]["r"+k])
print("both exploration setups caught:", len(both), "| median rounds off:", statistics.median([med(m,"off") for m in both]), "on:", statistics.median([med(m,"on") for m in both]))
print("seeds caught off/on among those:", sum(m["r"]["eoff"][0] for m in both), sum(m["r"]["eon"][0] for m in both))
print("--- partial/unique detail")
for m in ran:
    r=m["r"]
    if r["eoff"][0]!=r["eon"][0] or (r["hoff"][0]>0)!=(r["hon"][0]>0):
        print(m["desc"][:150]); print("   expl off", r["eoff"][0], r["roff"], "| on", r["eon"][0], r["ron"], "| hosted off", r["hoff"][0], "on", r["hon"][0])
print("--- uncaught")
for m in ran:
    if not any(any_(m,k) for k in ("eoff","eon","hoff","hon")): print(m["desc"][:170])
