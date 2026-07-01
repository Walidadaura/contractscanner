import requests
import time
import json

CHAINS = {
    "bsc": {
        "rpc": "https://bsc-dataseed.binance.org/",
        "name": "BNB Smart Chain",
        "explorer_api": "https://api.bscscan.com/api",
    },
    "base": {
        "rpc": "https://mainnet.base.org",
        "name": "Base",
        "explorer_api": "https://api.basescan.org/api",
    },
    "arbitrum": {
        "rpc": "https://arb1.arbitrum.io/rpc",
        "name": "Arbitrum One",
        "explorer_api": "https://api.arbiscan.io/api",
    },
    "ethereum": {
        "rpc": "https://eth.llamarpc.com",
        "name": "Ethereum",
        "explorer_api": None,  # uses V2 API with key
    },
}


class MultiChainFetcher:
    def __init__(self):
        self.session = requests.Session()

    def _rpc_call(self, chain, method, params=None):
        rpc = CHAINS[chain]["rpc"]
        payload = {"jsonrpc": "2.0", "method": method, "params": params or [], "id": 1}
        try:
            resp = self.session.post(rpc, json=payload, timeout=15)
            data = resp.json()
            return data.get("result")
        except:
            return None

    def get_latest_block(self, chain):
        result = self._rpc_call(chain, "eth_blockNumber")
        if result:
            return int(result, 16)
        return 0

    def scan_blocks(self, chain, blocks_to_scan=100, start_block=None):
        """Scan blocks for new contract creations on any chain."""
        if start_block is None:
            latest = self.get_latest_block(chain)
        else:
            latest = start_block + blocks_to_scan

        if latest == 0:
            return []

        start = max(latest - blocks_to_scan, 0)
        print(f"[{chain}] Scanning {blocks_to_scan} blocks ({start} -> {latest})...")

        addresses = set()
        batch = 10
        for batch_end in range(latest, start, -batch):
            batch_start = max(batch_end - batch, start)
            for bn in range(batch_end, batch_start, -1):
                txs = self._rpc_call(chain, "eth_getBlockByNumber", [hex(bn), True])
                if not txs:
                    continue
                for tx in (txs.get("transactions") if isinstance(txs, dict) else []):
                    if isinstance(tx, dict) and tx.get("to") is None:
                        receipt = self._rpc_call(chain, "eth_getTransactionReceipt", [tx["hash"]])
                        if isinstance(receipt, dict) and receipt.get("contractAddress"):
                            addresses.add(receipt["contractAddress"].lower())

            pct = ((latest - batch_start) / (latest - start)) * 100
            print(f"[{chain}]  {pct:.0f}% - {len(addresses)} contracts", end="\r")

        print(f"\n[{chain}] Found {len(addresses)} contracts")
        return list(addresses), latest

    def check_source_code(self, chain, address):
        """Try to get verified source code. Returns None if no key or unverified."""
        if chain == "ethereum":
            return None  # handled by EtherscanFetcher with key
        api = CHAINS[chain].get("explorer_api")
        if not api:
            return None
        # Try without key first (usually fails, but worth a shot)
        params = {"module": "contract", "action": "getsourcecode", "address": address}
        try:
            resp = self.session.get(api, params=params, timeout=10)
            data = resp.json()
            if data.get("status") == "1":
                results = data.get("result", [])
                if results and results[0].get("SourceCode") and results[0]["SourceCode"] != "null":
                    return results[0]
        except:
            pass
        return None

    def run(self, max_contracts=5, blocks_to_scan=200, min_liquidity=100):
        """Scan multiple chains for new contracts with DEX liquidity."""
        from .dexscreener_fetcher import DexScreenerFetcher
        ds = DexScreenerFetcher()

        results = []

        for chain in ["bsc", "base", "arbitrum"]:
            if len(results) >= max_contracts:
                break

            addresses, latest = self.scan_blocks(chain, blocks_to_scan=blocks_to_scan)
            if not addresses:
                continue

            # Check DEX liquidity
            print(f"[{chain}] Checking DEX liquidity...")
            liquid = ds.batch_check_liquidity(addresses[:50], min_liquidity=min_liquidity)

            for liq in liquid[:max_contracts]:
                addr = liq["address"]
                entry = {
                    "address": addr,
                    "chain": chain,
                    "symbol": liq.get("symbol", "?"),
                    "liquidity_usd": liq["liquidity_usd"],
                    "dex": liq.get("dex", "?"),
                    "verified": False,
                    "source_available": False,
                    "path": None,
                    "value_info": f"${liq['liquidity_usd']:,.0f} liq on {chain}",
                }

                # Try to get source code
                src = self.check_source_code(chain, addr)
                if src:
                    entry["verified"] = True
                    # For source download, we'd need to save files - skip for now
                    print(f"  VERIFIED on {chain}: {liq['symbol']} ${liq['liquidity_usd']:,.0f} liq")
                else:
                    print(f"  {chain}: {liq['symbol']} ${liq['liquidity_usd']:,.0f} liq (unverified)")

                results.append(entry)
                if len(results) >= max_contracts:
                    break

        return results
