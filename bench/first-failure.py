"""Usage: first-failure.py truth.json all-specs.txt rank.txt only-changed.txt
Replays the measured spec times of a full run under two orders (the listing order and the vtc ranking, ranked specs first) on the
workers the suite ran with, and prints when the first failing spec would finish, plus the wall of the only-changed selection."""
import heapq
import json
import re
import sys


def norm(path):
    return re.sub(r".*__tests__/", "", path)


def specs(node, out):
    if isinstance(node, dict):
        if "specs" in node and isinstance(node["specs"], list):
            for sp in node["specs"]:
                dur = sum(r.get("duration", 0) for t in sp.get("tests", []) for r in t.get("results", [])[-1:])
                f = norm(sp.get("file", ""))
                rec = out.setdefault(f, {"dur": 0.0, "fail": False})
                rec["dur"] += dur / 1000.0
                if sp.get("ok") is False:
                    rec["fail"] = True
        for v in node.values():
            specs(v, out)
    elif isinstance(node, list):
        for v in node:
            specs(v, out)


def lines(path):
    try:
        return [x.strip() for x in open(path) if x.strip()]
    except OSError:
        return []


def replay(order, info, workers):
    free = [0.0] * workers
    heapq.heapify(free)
    first = None
    for f in order:
        start = heapq.heappop(free)
        end = start + info[f]["dur"]
        heapq.heappush(free, end)
        if info[f]["fail"] and (first is None or end < first):
            first = end
    return first, max(free)


truth = json.load(open(sys.argv[1]))
info = {}
specs(truth, info)
workers = max(1, int((truth.get("config") or {}).get("workers") or 1))
listing = [f for f in lines(sys.argv[2]) if f in info]
ranked = [f for f in lines(sys.argv[3]) if f in info]
seen = set(ranked)
order = ranked + [f for f in listing if f not in seen]
failing = [f for f in info if info[f]["fail"]]
if not failing:
    print(json.dumps({}))
    sys.exit(0)
d, _ = replay(listing, info, workers)
r, _ = replay(order, info, workers)
oc = [f for f in lines(sys.argv[4]) if f in info]
_, ocwall = replay(oc, info, workers)
first_rank = min(order.index(f) + 1 for f in failing)
print(json.dumps({"default": round(d, 1), "ranked": round(r, 1), "first_rank": first_rank, "specs": len(order), "workers": workers, "only_changed_wall": round(ocwall, 1)}))
