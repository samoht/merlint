import json
import sys

with open(sys.argv[1], encoding="utf-8") as source:
    report = json.load(source)

failure = report["build_failure"]
print("build_failure:", "none" if failure is None else failure["kind"])
print("unchecked:", ", ".join(report["unchecked_files"]) or "none")
print("failed_checks:", ", ".join(item["rule"] for item in report["failed_checks"]) or "none")
