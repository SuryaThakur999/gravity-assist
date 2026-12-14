"""rate and stats for gravity-assist's weekly model review.

  records.py rate  <log_dir> <run_id> good|weak|bad "reason"
  records.py stats <log_dir>
"""
import json
import os
import statistics
import sys
from collections import Counter, defaultdict
from datetime import datetime

VERDICTS = ("good", "weak", "bad")
OUTCOMES = ("ok", "quota", "refused", "failed", "blocked-command")


def load(path):
    if not os.path.exists(path):
        return []
    rows = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line:
                try:
                    rows.append(json.loads(line))
                except json.JSONDecodeError:
                    pass
    return rows


def rate(log_dir, run_id, verdict, reason):
    if verdict not in VERDICTS:
        print(f"gravity-assist: verdict must be one of {', '.join(VERDICTS)}", file=sys.stderr)
        return 3
    if not any(r.get("run_id") == run_id for r in load(os.path.join(log_dir, "runs.jsonl"))):
        print(f"gravity-assist: no run with id {run_id}", file=sys.stderr)
        return 3
    entry = {"run_id": run_id, "rated": datetime.now().isoformat(timespec="seconds"),
             "verdict": verdict, "reason": reason}
    with open(os.path.join(log_dir, "ratings.jsonl"), "a", encoding="utf-8") as f:
        f.write(json.dumps(entry, ensure_ascii=False) + "\n")
    print(f"rated {run_id}: {verdict}")
    return 0


def table(title, groups, ratings):
    print(f"\n{title}")
    header = ["group", "runs", "median s", "max s"] + list(OUTCOMES) + list(VERDICTS)
    rows = []
    for key in sorted(groups):
        runs = groups[key]
        durs = [r.get("duration_s") or 0 for r in runs]
        outc = Counter(r.get("outcome") for r in runs)
        verd = Counter(ratings[r["run_id"]] for r in runs if r.get("run_id") in ratings)
        rows.append([" / ".join(key), str(len(runs)), f"{statistics.median(durs):.0f}", str(max(durs))]
                    + [str(outc.get(o, 0)) for o in OUTCOMES] + [str(verd.get(v, 0)) for v in VERDICTS])
    widths = [max(len(x) for x in col) for col in zip(header, *rows)]
    for row in [header] + rows:
        print("  ".join(cell.ljust(w) for cell, w in zip(row, widths)))


def stats(log_dir):
    runs = load(os.path.join(log_dir, "runs.jsonl"))
    if not runs:
        print("no runs yet")
        return 0
    ratings = {}
    for r in load(os.path.join(log_dir, "ratings.jsonl")):
        ratings[r["run_id"]] = r["verdict"]  # the latest rating of a run wins
    by_model, by_project = defaultdict(list), defaultdict(list)
    for r in runs:
        by_model[(r.get("cmd", "?"), r.get("model", "?"))].append(r)
        by_project[(r.get("project", "?"), r.get("cmd", "?"), r.get("model", "?"))].append(r)
    first, last = runs[0].get("started", "?"), runs[-1].get("started", "?")
    print(f"{len(runs)} runs from {first} to {last}, {len(ratings)} rated")
    table("by command and model", by_model, ratings)
    table("by project", by_project, ratings)
    return 0


def main(argv):
    if len(argv) >= 2 and argv[0] == "stats":
        return stats(argv[1])
    if len(argv) == 5 and argv[0] == "rate":
        return rate(argv[1], argv[2], argv[3], argv[4])
    print('usage: gravity-assist rate <run-id> good|weak|bad "reason" | gravity-assist stats', file=sys.stderr)
    return 3


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
