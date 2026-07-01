import requests, time, json, os, sys

DEXSCREENER_API = "https://api.dexscreener.com"
DEXSCREENER_SEARCH = f"{DEXSCREENER_API}/latest/dex/search"
DEXSCREENER_BOOSTS = f"{DEXSCREENER_API}/token-boosts/latest/v1"
DEXSCREENER_TOKENS_BASE = f"{DEXSCREENER_API}/latest/dex/tokens"

SEARCH_KEYWORDS = [
    "defi", "staking", "farming", "yield",
    "swap", "bridge", "lending", "pool",
    "rebase", "reflection", "vault", "earn",
    "dao", "gamefi", "launchpad", "prediction",
    "bsc", "bnb", "bep20",
    "pancakeswap", "biswap", "apeswap",
]

def search_pairs_by_chain(chain="bsc", min_liq=500, max_liq=5_000_000, max_pairs=50):
    results = []
    seen = set()

    # Try multiple search keywords for diversity
    keywords = SEARCH_KEYWORDS[:]
    import random
    random.shuffle(keywords)

    for keyword in keywords[:4]:
        if len(results) >= max_pairs:
            break
        try:
            r = requests.get(DEXSCREENER_SEARCH, params={"q": keyword}, timeout=15)
            pairs = r.json().get("pairs", [])
            for p in pairs:
                if p.get("chainId") != chain:
                    continue
                token = p.get("baseToken", {})
                addr = token.get("address", "").lower()
                if not addr or addr in seen:
                    continue
                seen.add(addr)
                liq = float(p.get("liquidity", {}).get("usd", 0) or 0)
                pair_addr = p.get("pairAddress", "").lower()
                if pair_addr in seen:
                    continue
                seen.add(pair_addr)
                results.append({
                    "address": addr,
                    "symbol": token.get("symbol", ""),
                    "liquidity_usd": liq,
                    "chain": chain,
                    "dex": p.get("dexId", ""),
                    "pair_address": pair_addr,
                    "url": p.get("url", ""),
                })
                if len(results) >= max_pairs:
                    break
        except Exception as e:
            pass

    return results

def get_top_boosted(chain="bsc", max_results=30):
    """Fetch top boosted tokens from DexScreener."""
    results = []
    try:
        r = requests.get(f"{DEXSCREENER_BOOSTS}/top/v1", timeout=15)
        data = r.json()
        for item in data:
            chain_id = item.get("chainId", "")
            if chain_id != chain:
                continue
            token = item.get("token", {})
            addr = token.get("address", "").lower()
            if not addr:
                continue
            pair_addr = item.get("pairAddress", "").lower()
            results.append({
                "address": addr,
                "symbol": token.get("symbol", ""),
                "liquidity_usd": 0,
                "chain": chain,
                "dex": item.get("dexId", ""),
                "pair_address": pair_addr,
                "url": item.get("url", ""),
                "boosted": True,
            })
            if len(results) >= max_results:
                break
    except Exception:
        pass
    return results


def get_pair_liquidity(address, chain="bsc"):
    try:
        r = requests.get(f"{DEXSCREENER_TOKENS_BASE}/{address}", timeout=15)
        pairs = r.json().get("pairs", [])
        pairs = [p for p in pairs if p.get("chainId") == chain]
        total_liq = sum(float(p.get("liquidity", {}).get("usd", 0) or 0) for p in pairs)
        return total_liq
    except Exception:
        return 0

def discover_new_contracts(chain="bsc", min_liq=500, max_liq=5_000_000, max_results=20):
    from .etherscan_fetcher import EtherscanFetcher
    ETH_API_KEY = os.environ.get("ETHERSCAN_API_KEY", "EK5MQ2EEX9C26472E5HP3X6GVZ3WZNKGU1")
    eth_fetcher = EtherscanFetcher(ETH_API_KEY, chain)

    print(f"[dexscreener] Searching {chain} for tokens (liq=${min_liq}-${max_liq})...")
    pairs = search_pairs_by_chain(chain, min_liq, max_liq, max_pairs=max_results * 3)

    # Also fetch top boosted tokens
    boosted = get_top_boosted(chain, max_results=10)
    seen_pairs = {p["pair_address"] for p in pairs if p.get("pair_address")}
    for b in boosted:
        if b["pair_address"] not in seen_pairs:
            pairs.append(b)
            seen_pairs.add(b["pair_address"])

    print(f"[dexscreener] Found {len(pairs)} unique pairs ({len(boosted)} boosted)")

    candidates = []
    for p in pairs:
        if len(candidates) >= max_results:
            break
        addr = p["address"]
        liq = p["liquidity_usd"]

        src_list = eth_fetcher.get_source_code(addr)
        src = src_list[0] if src_list else {}
        verified = bool(src.get("SourceCode") and src["SourceCode"] not in ("", "null"))

        if verified:
            if liq == 0:
                liq = get_pair_liquidity(addr, chain)
            if min_liq <= liq <= max_liq:
                candidates.append({
                    "address": addr,
                    "symbol": p.get("symbol", ""),
                    "name": src.get("ContractName", ""),
                    "liquidity_usd": liq,
                    "chain": chain,
                    "dex": p.get("dex", ""),
                })
                sym = (p.get("symbol", "?") or "?").encode("ascii", "replace").decode()
                print(f"  VERIFIED {sym:12s} liq=${liq:>8,.0f} -> {addr}")

        time.sleep(0.3)

    return candidates

if __name__ == "__main__":
    results = discover_new_contracts("bsc", min_liq=500, max_liq=500000, max_results=20)
    print(f"\nTotal candidates: {len(results)}")
    for r in results:
        print(f"  {r['symbol']:12s} ${r['liquidity_usd']:>8,.0f} {r['address']}")
