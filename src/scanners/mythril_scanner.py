"""Mythril scanner — uses Docker to analyze contracts via bytecode (no compilation needed).

Fetches deployed bytecode from chain → passes to Mythril with -c flag.
Bypasses all solc-version compatibility issues.
"""

import os
import json
import re
import subprocess
import requests

ETHERSCAN_V2_BASE = "https://api.etherscan.io/v2/api"
DEFAULT_API_KEY = "EK5MQ2EEX9C26472E5HP3X6GVZ3WZNKGU1"
CHAIN_IDS = {"bsc": 56, "ethereum": 1, "base": 8453, "arbitrum": 42161}

MYTHRIL_AVAILABLE = None


def _check_mythril():
    global MYTHRIL_AVAILABLE
    if MYTHRIL_AVAILABLE is not None:
        return MYTHRIL_AVAILABLE
    try:
        proc = subprocess.run(
            ["docker", "version"], capture_output=True, text=True, timeout=10
        )
        if proc.returncode != 0:
            MYTHRIL_AVAILABLE = False
            return False
        subprocess.run(
            ["docker", "run", "--rm", "mythril/myth:latest", "version"],
            capture_output=True, text=True, timeout=45
        )
        MYTHRIL_AVAILABLE = True
    except Exception:
        MYTHRIL_AVAILABLE = False
    return MYTHRIL_AVAILABLE


def _get_bytecode(address, api_key, chain_id=56):
    """Fetch deployed runtime bytecode from chain via proxy API."""
    try:
        resp = requests.get(ETHERSCAN_V2_BASE, params={
            "module": "proxy",
            "action": "eth_getCode",
            "address": address,
            "tag": "latest",
            "apikey": api_key,
            "chainid": chain_id,
        }, timeout=15)
        data = resp.json()
        bc = data.get("result", "")
        return bc if bc and bc != "0x" else None
    except Exception:
        return None


class MythrilScanner:
    def __init__(self, timeout=60, api_key=DEFAULT_API_KEY, chain="bsc"):
        self.timeout = timeout
        self.api_key = api_key
        self.chain = chain
        self.chain_id = CHAIN_IDS.get(chain, 56)
        self.available = _check_mythril()

    def scan_bytecode(self, address, bytecode=None):
        if not self.available:
            return {
                "success": False,
                "error": "Mythril (Docker) not available. Ensure Docker is running.",
                "findings": [],
            }

        if not bytecode:
            bytecode = _get_bytecode(address, self.api_key, self.chain_id)
        if not bytecode or bytecode in ("0x", "0x0"):
            return {
                "success": False,
                "error": f"Could not fetch bytecode for {address} on {self.chain}",
                "findings": [],
            }

        bc = bytecode if bytecode.startswith("0x") else f"0x{bytecode}"

        print(f"[mythril] Analyzing bytecode for {address[:20]}... ({len(bc)//2} bytes)")

        result = {
            "address": address,
            "success": False,
            "raw_output": "",
            "findings": [],
        }

        try:
            cmd = [
                "docker", "run", "--rm",
                "mythril/myth:latest",
                "analyze",
                "-c", bc,
                "-o", "jsonv2",
                "--execution-timeout", str(self.timeout),
            ]
            proc = subprocess.run(
                cmd, capture_output=True, text=True, timeout=self.timeout + 30
            )
            output = proc.stdout + proc.stderr
            result["raw_output"] = output
            result["success"] = True

            if proc.stdout.strip():
                try:
                    data = json.loads(proc.stdout)
                    issues = data if isinstance(data, list) else data.get("issues", [])
                    for issue in issues:
                        swc_id = issue.get("swc-id", "") or issue.get("swcID", "")
                        title = issue.get("title", "") or issue.get("description", "")
                        result["findings"].append({
                            "tool": "mythril",
                            "check": swc_id,
                            "description": title,
                            "severity": issue.get("severity", ""),
                            "raw": json.dumps(issue),
                        })
                except json.JSONDecodeError:
                    for line in output.split("\n"):
                        if any(kw in line.lower() for kw in ["warning:", "swc-", "reentrancy", "unchecked", "overflow"]):
                            result["findings"].append({
                                "tool": "mythril",
                                "raw": line.strip(),
                            })
            else:
                for line in output.split("\n"):
                    if any(kw in line.lower() for kw in ["warning:", "swc-", "reentrancy", "unchecked", "overflow"]):
                        result["findings"].append({
                            "tool": "mythril",
                            "raw": line.strip(),
                        })

        except subprocess.TimeoutExpired:
            print(f"[mythril] Timeout analyzing {address}")
        except Exception as e:
            print(f"[mythril] Error: {e}")

        return result

    def scan_directory(self, contracts_dir):
        results = {}
        addr_dirs = [d for d in os.listdir(contracts_dir)
                     if os.path.isdir(os.path.join(contracts_dir, d)) and len(d) == 42]

        for addr in addr_dirs:
            result = self.scan_bytecode(addr)
            results[addr] = result

        return results

    def scan(self, contract_file):
        """Legacy method: scan by source file -> fetches bytecode by directory name."""
        addr = os.path.basename(os.path.dirname(contract_file))
        return self.scan_bytecode(addr)
