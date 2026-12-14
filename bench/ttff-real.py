"""Usage: ttff-real.py truth-eff.txt run.txt wall.txt record.json
Prints JSON {wall, first, failures, priority_ms, priority_tests}: the wall of a vtc run, the seconds to the first failure of a spec in truth-eff.txt
(read from the 'failure  +Ns' lines the shard prints as failures happen), and the priority pass of the shard record."""
import json
import re
import sys


def read(path):
    try:
        return open(path).read()
    except OSError:
        return ""


truth = {re.sub(r".*__tests__/", "", x.strip()) for x in read(sys.argv[1]).splitlines() if x.strip()}
first = None
count = 0
for line in read(sys.argv[2]).splitlines():
    m = re.match(r"failure  \+([0-9.]+)(ms|s|m)?(?:([0-9.]+)s)? +\d+\) (.*)", line)
    if not m:
        continue
    t = float(m.group(1)) * (60 if m.group(2) == "m" else 0.001 if m.group(2) == "ms" else 1)
    if m.group(3):
        t += float(m.group(3))
    spec = re.sub(r".*__tests__/", "", re.sub(r"(:\d+)+ › .*", "", line.split("› ", 1)[-1]))
    if spec in truth:
        count += 1
        first = t if first is None else min(first, t)
try:
    wall = float(read(sys.argv[3]).strip())
except ValueError:
    wall = None
try:
    rec = json.loads(read(sys.argv[4]))
except ValueError:
    rec = {}
print(json.dumps({"wall": wall, "first": first, "failures": count, "priority_ms": rec.get("priority_ms"), "priority_tests": rec.get("priority_tests")}))
