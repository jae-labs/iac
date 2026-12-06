#!/usr/bin/env python3
"""Find the last declared direct prerequisite to finish before a CI gate.

Consumes GitHub's exact-attempt jobs JSON; never requests secrets, reads logs,
or infers a full dependency graph from timing alone.
"""
import argparse
from datetime import datetime
import json
from pathlib import Path


def timestamp(value):
    return datetime.fromisoformat(value.replace("Z", "+00:00")) if value else None


def elapsed(start, end):
    return (end - start).total_seconds() if start and end and end >= start else None


def analyze(payload, gate_name, dependencies):
    jobs = payload["jobs"]
    if payload["total_count"] != len(jobs):
        raise ValueError("Incomplete attempt: supply all pages of jobs.")

    def unique(name):
        matches = [job for job in jobs if job["name"] == name]
        if len(matches) != 1:
            raise ValueError(f"Expected one job named {name!r}; found {len(matches)}.")
        return matches[0]

    if gate_name is None:
        gate_name = "CI Gate" if any(job["name"] == "CI Gate" for job in jobs) else "Repository checks"
    gate = unique(gate_name)
    gate_start = timestamp(gate.get("started_at"))
    if gate["status"] != "completed" or gate["conclusion"] in ("skipped", "cancelled") or not gate_start:
        raise ValueError("The gate did not execute to a completed verdict.")
    observed = []
    skipped = []
    for name in sorted(set(dependencies)):
        job = unique(name)
        if job["status"] != "completed":
            raise ValueError(f"Dependency {name!r} has not completed.")
        if job["conclusion"] == "skipped":
            skipped.append(name)
            continue
        start = timestamp(job.get("started_at"))
        end = timestamp(job.get("completed_at"))
        runtime = elapsed(start, end)
        if runtime is None or end > gate_start:
            raise ValueError(f"Invalid timestamps for dependency {name!r}.")
        steps = []
        for step in job.get("steps", []):
            if step.get("conclusion") in ("skipped", "cancelled"):
                continue
            seconds = elapsed(timestamp(step.get("started_at")), timestamp(step.get("completed_at")))
            if seconds is not None:
                steps.append({"name": step["name"], "seconds": seconds})
        observed.append({
            "name": name,
            "conclusion": job["conclusion"],
            "runtime_seconds": runtime,
            "seconds_before_gate_started": elapsed(end, gate_start),
            "longest_steps": sorted(steps, key=lambda step: -step["seconds"])[:3],
        })
    if not observed:
        raise ValueError("No executed direct dependencies.")
    observed.sort(key=lambda job: job["seconds_before_gate_started"])
    gap = observed[0]["seconds_before_gate_started"]
    return {
        "gate": gate_name,
        "gate_conclusion": gate["conclusion"],
        "last_to_finish": [job["name"] for job in observed if job["seconds_before_gate_started"] == gap],
        "gap_before_gate_seconds": gap,
        "direct_dependencies": observed,
        "skipped_dependencies": skipped,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("jobs_json", type=Path)
    parser.add_argument("--gate", help="Exact job name; defaults to CI Gate when present, otherwise Repository checks.")
    parser.add_argument("--dependency", action="append", required=True, help="Direct prerequisite job display name; repeat for each.")
    args = parser.parse_args()
    try:
        payload = json.loads(args.jobs_json.read_text(encoding="utf-8"))
        result = analyze(payload, args.gate, args.dependency)
    except (OSError, ValueError, KeyError) as error:
        parser.exit(2, f"{error}\n")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
