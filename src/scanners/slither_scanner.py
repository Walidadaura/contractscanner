import os
import json
import subprocess
import sys

class SlitherScanner:
    def __init__(self, args=None):
        self.args = args or ["--detect", "all"]

    def scan(self, contract_path):
        print(f"[slither] Scanning {contract_path}...")
        result = {
            "contract_path": contract_path,
            "success": False,
            "raw_output": "",
            "findings": [],
        }
        try:
            cmd = [sys.executable, "-m", "slither", contract_path] + self.args + ["--json", "-"]
            proc = subprocess.run(
                cmd, capture_output=True, text=True, timeout=300, cwd=os.getcwd()
            )
            result["raw_output"] = proc.stdout + proc.stderr
            try:
                parsed = json.loads(proc.stdout)
                detectors = parsed.get("results", {}).get("detectors", [])
                for d in detectors:
                    finding = {
                        "tool": "slither",
                        "check": d.get("check", "unknown"),
                        "impact": d.get("impact", "unknown"),
                        "confidence": d.get("confidence", "unknown"),
                        "description": d.get("description", ""),
                        "elements": d.get("elements", []),
                    }
                    result["findings"].append(finding)
                result["success"] = True
            except json.JSONDecodeError:
                pass
        except subprocess.TimeoutExpired:
            print(f"[slither] Timeout scanning {contract_path}")
        except Exception as e:
            print(f"[slither] Error scanning {contract_path}: {e}")

        return result

    def scan_directory(self, contracts_dir):
        results = {}
        sol_files = []
        for root, dirs, files in os.walk(contracts_dir):
            for f in files:
                if f.endswith(".sol") and f != "metadata.json":
                    sol_files.append(os.path.join(root, f))

        if not sol_files:
            metadata_path = os.path.join(contracts_dir, "metadata.json")
            if os.path.exists(metadata_path):
                with open(metadata_path) as mf:
                    meta = json.load(mf)
                contract_path = meta.get("path")
                if contract_path and os.path.isdir(contract_path):
                    for root, dirs, files in os.walk(contract_path):
                        for f in files:
                            if f.endswith(".sol"):
                                sol_files.append(os.path.join(root, f))

        for sol in sol_files:
            addr_dir = os.path.dirname(sol)
            contract_id = os.path.basename(addr_dir)
            result = self.scan(sol)
            results[contract_id] = result

        return results
