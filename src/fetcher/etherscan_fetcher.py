import os
import json
import re
import requests
import time
from datetime import datetime

ETHERSCAN_V2_BASE = "https://api.etherscan.io/v2/api"

class EtherscanFetcher:
    def __init__(self, api_key, chain="mainnet"):
        self.api_key = api_key
        self.chain_id = self._resolve_chain_id(chain)
        self.contracts_dir = os.path.join(os.getcwd(), "contracts")

    def _resolve_chain_id(self, chain):
        return {
            "mainnet": 1, "ethereum": 1,
            "bsc": 56, "binance-smart-chain": 56,
            "base": 8453,
            "arbitrum": 42161, "arbitrum-one": 42161,
            "polygon": 137, "polygon-pos": 137,
            "sepolia": 11155111, "holesky": 17000,
        }.get(chain, 1)

    def _proxy_get(self, action, params=None):
        p = {"module": "proxy", "action": action, "apikey": self.api_key, "chainid": self.chain_id}
        if params:
            p.update(params)
        try:
            resp = requests.get(ETHERSCAN_V2_BASE, params=p, timeout=15)
            return resp.json()
        except:
            return {}

    def _contract_get(self, action, params=None):
        p = {"module": "contract", "action": action, "apikey": self.api_key, "chainid": self.chain_id}
        if params:
            p.update(params)
        try:
            resp = requests.get(ETHERSCAN_V2_BASE, params=p, timeout=15)
            data = resp.json()
            if data.get("status") == "1":
                return data.get("result", [])
            return []
        except:
            return []

    def get_source_code(self, address):
        return self._contract_get("getsourcecode", {"address": address})

    def download_contract_source(self, address, source_info):
        os.makedirs(self.contracts_dir, exist_ok=True)
        safe_addr = address.lower()
        contract_dir = os.path.join(self.contracts_dir, safe_addr)
        os.makedirs(contract_dir, exist_ok=True)

        source_code = source_info.get("SourceCode", "")
        contract_name = source_info.get("ContractName", "")

        if not source_code or source_code == "null":
            return None

        if source_code.startswith("{{"):
            source_code = source_code[1:-1]
        if source_code.startswith("{"):
            try:
                sources = json.loads(source_code)
                for path, content_obj in sources.get("sources", {}).items():
                    content = content_obj.get("content", "") if isinstance(content_obj, dict) else content_obj
                    # Sanitize path: strip drive letters and leading separators to prevent path traversal
                    sanitized = path.replace("\\", "/")
                    sanitized = re.sub(r'^[A-Za-z]:/', '', sanitized)
                    sanitized = re.sub(r'^/+', '', sanitized)
                    sanitized = re.sub(r'^\.\./+', '', sanitized)
                    file_path = os.path.join(contract_dir, sanitized)
                    dir_name = os.path.dirname(file_path)
                    if not dir_name.startswith(contract_dir):
                        continue  # skip path traversal attempts
                    os.makedirs(dir_name, exist_ok=True)
                    with open(file_path, "w", encoding="utf-8") as f:
                        f.write(content)
            except json.JSONDecodeError:
                main_file = os.path.join(contract_dir, f"{safe_addr}.sol")
                with open(main_file, "w", encoding="utf-8") as f:
                    f.write(source_code)
        else:
            main_file = os.path.join(contract_dir, f"{safe_addr}.sol")
            with open(main_file, "w", encoding="utf-8") as f:
                f.write(source_code)

        metadata = {
            "address": address,
            "contract_name": contract_name,
            "compiler_version": source_info.get("CompilerVersion", ""),
            "verified": True,
            "path": contract_dir,
        }
        with open(os.path.join(contract_dir, "metadata.json"), "w") as f:
            json.dump(metadata, f, indent=2)
        return metadata

    def scan_blocks_for_contracts(self, blocks_to_scan=100, start_from_block=None):
        """Scan blocks and find ALL contracts created (verified or not)."""
        if start_from_block is None:
            latest_data = self._proxy_get("eth_blockNumber")
            if "result" not in latest_data:
                return [], []
            latest = int(latest_data["result"], 16)
            start_block = max(latest - blocks_to_scan, 0)
        else:
            latest = start_from_block + blocks_to_scan
            start_block = start_from_block

        print(f"[fetcher] Scanning {blocks_to_scan} blocks ({start_block} -> {latest})...")

        contract_addresses = set()
        batch_size = 10
        for batch_start in range(latest, start_block, -batch_size):
            batch_end = max(batch_start - batch_size, start_block)
            for bn in range(batch_start, batch_end, -1):
                txs = self._proxy_get("eth_getBlockByNumber", {"tag": hex(bn), "boolean": "true"})
                txs = txs.get("result", {}).get("transactions", [])
                null_to = [tx["hash"] for tx in txs if tx.get("to") is None]
                for tx_hash in null_to:
                    receipt = self._proxy_get("eth_getTransactionReceipt", {"txhash": tx_hash})
                    receipt = receipt.get("result")
                    if receipt and receipt.get("contractAddress"):
                        contract_addresses.add(receipt["contractAddress"].lower())

            remaining = len(contract_addresses)
            progress = ((latest - batch_end) / (latest - start_block)) * 100
            print(f"[fetcher]  {progress:.0f}% - {remaining} contracts", end="\r")

        print(f"\n[fetcher] Found {len(contract_addresses)} contracts in {blocks_to_scan} blocks")
        return list(contract_addresses), latest

    def check_verified_status(self, addresses):
        """Batch check which contracts are verified. Returns (verified_addrs, unverified_addrs)."""
        verified = []
        unverified = []
        total = len(addresses)
        print(f"[fetcher] Checking verification status for {total} contracts...")
        for i, addr in enumerate(addresses):
            src_list = self.get_source_code(addr)
            src = src_list[0] if src_list else {}
            if src.get("SourceCode") and src.get("SourceCode") != "null":
                verified.append((addr, src))
            else:
                unverified.append(addr)
            if (i + 1) % 10 == 0:
                print(f"[fetcher]  Checked {i+1}/{total} - {len(verified)} verified, {len(unverified)} unverified", end="\r")
        print()
        print(f"[fetcher] Results: {len(verified)} verified, {len(unverified)} unverified")
        return verified, unverified

    def get_eth_balance(self, address):
        """Get ETH balance of any address via proxy API."""
        data = self._proxy_get("eth_getBalance", {"address": address, "tag": "latest"})
        if "result" in data:
            try:
                return int(data["result"], 16) / 1e18
            except:
                return 0
        return 0

    def run(self, max_contracts=20, addresses_file=None, blocks_to_scan=500):
        if addresses_file:
            with open(addresses_file) as f:
                addrs = [l.strip() for l in f if l.strip() and not l.startswith("#")]
            results = []
            for addr in addrs[:max_contracts]:
                balance = self.get_eth_balance(addr)
                print(f"[fetcher] {addr}  ETH: {balance:.4f}")
                src_list = self.get_source_code(addr)
                src = src_list[0] if src_list else {}
                if src.get("SourceCode") and src.get("SourceCode") != "null":
                    meta = self.download_contract_source(addr, src)
                    if meta:
                        meta["eth_balance"] = balance
                        results.append(meta)
                else:
                    print(f"[fetcher]  {addr} - unverified, holding {balance:.4f} ETH")
            return results

        addresses, latest_block = self.scan_blocks_for_contracts(blocks_to_scan)
        if not addresses:
            return []

        verified, unverified = self.check_verified_status(addresses[:max_contracts * 3])

        results = []
        for addr, src in verified[:max_contracts]:
            balance = self.get_eth_balance(addr)
            meta = self.download_contract_source(addr, src)
            if meta:
                meta["eth_balance"] = balance
                results.append(meta)

        if unverified:
            print(f"[fetcher] {len(unverified)} unverified contracts:")
            for addr in unverified[:5]:
                balance = self.get_eth_balance(addr)
                print(f"         {addr}  ETH: {balance:.4f}")

        print(f"[fetcher] Downloaded {len(results)} verified contracts")
        return results
