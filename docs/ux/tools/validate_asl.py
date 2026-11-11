"""Structural ASL checks: types, required fields, transition targets, reachability, terminals.

Usage:  python3 docs/ux/tools/validate_asl.py docs/ux/gitdesk-ui.asl.json
Exits non-zero and lists the problems if any check fails.
"""
import json
import sys

m = json.load(open(sys.argv[1]))
S = m["States"]
errs = []
TYPES = {"Task", "Choice", "Pass", "Wait", "Succeed", "Fail", "Parallel", "Map"}
if m["StartAt"] not in S:
    errs.append("StartAt missing")


def targets_of_rule(r):
    if "Next" in r:
        yield r["Next"]


def edges(name, st):
    t = st["Type"]
    if t == "Choice":
        if not st.get("Choices"):
            errs.append(f"{name}: empty Choices")
        for r in st.get("Choices", []):
            if "Next" not in r:
                errs.append(f"{name}: rule without Next")
            yield from targets_of_rule(r)
        if "Default" in st:
            yield st["Default"]
        if "End" in st or "Next" in st:
            errs.append(f"{name}: Choice must not have End/Next")
    elif t in ("Succeed", "Fail"):
        if "Next" in st or "End" in st:
            errs.append(f"{name}: terminal with Next/End")
    else:
        if ("Next" in st) == bool(st.get("End")):
            errs.append(f"{name}: needs exactly one of Next/End")
        if "Next" in st:
            yield st["Next"]
        for c in st.get("Catch", []):
            if not c.get("ErrorEquals"):
                errs.append(f"{name}: Catch without ErrorEquals")
            yield c["Next"]
        if t == "Task" and "Resource" not in st:
            errs.append(f"{name}: Task without Resource")


graph = {}
for n, st in S.items():
    if st.get("Type") not in TYPES:
        errs.append(f"{n}: bad Type {st.get('Type')}")
        continue
    if len(n) > 80:
        errs.append(f"{n}: name > 80 chars")
    graph[n] = list(edges(n, st))
    for t in graph[n]:
        if t not in S:
            errs.append(f"{n}: unknown target {t}")

seen, stack = set(), [m["StartAt"]]
while stack:
    n = stack.pop()
    if n in seen or n not in graph:
        continue
    seen.add(n)
    stack.extend(graph[n])
for n in S:
    if n not in seen:
        errs.append(f"unreachable: {n}")

kinds = {}
for n, st in S.items():
    k = st["Type"] + (" (view)" if st.get("Resource", "").startswith("gitdesk:ui/") else
                      " (op)" if st.get("Resource", "").startswith("gitdesk:op/") else "")
    kinds[k] = kinds.get(k, 0) + 1
print("states:", len(S), kinds)
actions = {r["StringEquals"] for st in S.values() if st["Type"] == "Choice"
           for r in st["Choices"] if r.get("Variable") == "$.ui.action"}
print("distinct actions routed:", len(actions))
if errs:
    print("\n".join(errs))
    sys.exit(1)
print("OK")
