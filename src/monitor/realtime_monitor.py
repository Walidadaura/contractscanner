"""Real-time contract monitor — 1000+ contracts/day via parallel RPC + bytecode cache.

Usage:
    python -m src.monitor.realtime_monitor          # one-shot backlog scan
    python -m src.monitor.realtime_monitor --watch  # continuous monitoring
"""
import sys; sys.path.insert(0, __file__ + "/../../..")
import os, re, json, time, requests, argparse, subprocess
from concurrent.futures import ThreadPoolExecutor, as_completed

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..")))
from src.fetcher.etherscan_fetcher import EtherscanFetcher
from src.fetcher.behavior_crawler import _score_source
from src.config import load_config, get_api_key
from src.scanners.pattern_scanner import scan_source
from src.scanners.bytecode_scanner import scan_bytecode as bytecode_scan
from src.anvil_daemon import verify_finding
from src.knowledge_graph.exploit_graph import graph
from src.knowledge_graph.seed_exploits import seed as seed_kg
from src import db
from src import rpc

DEXSCREENER_SEARCH = "https://api.dexscreener.com/latest/dex/search"
DEXSCREENER_BOOSTS = "https://api.dexscreener.com/token-boosts/latest/v1"
WBNB = "0xbb4cdb9cbd36b01bd1cbaebf2de08d9173bc095c"

SUPPORTED_CHAINS = ["bsc", "ethereum", "base", "arbitrum"]
CHAIN_WETH = {
    "bsc": "0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c",
    "ethereum": "0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2",
    "base": "0x4200000000000000000000000000000000000006",
    "arbitrum": "0x82aF49447D8a07e3bd95BD0d56f35241523fBab1",
}
CHAIN_RPC_ENDPOINTS = {
    "bsc": ["https://bsc-dataseed1.binance.org", "https://bsc-dataseed2.binance.org"],
    "ethereum": ["https://eth.llamarpc.com", "https://rpc.ankr.com/eth"],
    "base": ["https://mainnet.base.org", "https://base-rpc.publicnode.com"],
    "arbitrum": ["https://arb1.arbitrum.io/rpc", "https://rpc.ankr.com/arbitrum"],
}
CHAIN_FACTORIES = {
    "bsc": "0xcA143Ce32Fe78f1f7019d7d551a6402fC5350c73",
    "ethereum": "0x5C69bEe701ef814a2B6a3EDD4B1652CB9cc5aA6f",
    "base": "0x8909Dc15e40173Ff4699343b6eB8132c65e18eC6",
    "arbitrum": "0xc35DADB65012eC5796536bD9864eD8773aBc74C4",
}

KEYWORDS = [
    "moon", "safe", "shib", "floki", "pepe", "bonk", "dog", "doge",
    "baby", "inu", "shiba", "kishu", "husky", "kitty",
    "launch", "new", "fair", "gem", "ultra", "mega",
    "claim", "airdrop", "burn", "reward", "dividend",
    "tax", "fee", "rug", "pump", "dumping", "sniper",
    "swap", "bridge", "game", "meta", "nft",
    "bet", "win", "prize", "lottery", "casino", "raffle",
    "presale", "liquidity", "lock", "vesting",
    "ai", "gpt", "chat", "bot", "agent",
    "btc", "bitcoin", "ethereum", "solana",
    "gold", "star", "sun", "moon", "mars", "venus",
    "mint", "free", "earn", "rich", "cash", "money",
    "rekt", "hack", "exploit", "snipe", "frontrun",
    "elon", "musk", "cook", "sushi", "pizza",
    "zeus", "thor", "loki", "odin", "athena", "hermes",
    "ape", "monkey", "gorilla", "wolf", "bear", "bull", "whale", "shark",
    "matrix", "neo", "trinity", "morpheus",
    "vitalik", "satoshi", "cz", "zhao",
    "100k", "million", "billion", "trillion", "quadrillion",
    "test", "v3", "v2", "v1",
    "zksync", "scroll", "linea", "polygon", "avax",
    "panda", "koala", "otter", "racoon", "squirrel",
    "ninja", "samurai", "wizard", "knight", "dragon",
    "diamond", "ruby", "emerald", "sapphire", "platinum",
    "blue", "red", "green", "black", "white", "pink",
    "one", "two", "three", "four", "five", "six", "seven",
    "x100", "x1000", "x10000",
]

CHECK_MAP = {
    "sync-during-transfer": "sync-during-transfer",
    "unprotected-mint": "unprotected-mint",
    "selfdestruct-unprotected": "selfdestruct-unprotected",
    "unchecked-external-call": "unchecked-external-call",
    "fee-on-transfer": "fee-on-transfer-exploit",
    "reentrancy": "reentrancy",
    "reentrancy-via-token-hook": "reentrancy",
    "oracle-manipulation": "oracle-manipulation",
    "access-control-bypass": "access-control-bypass",
    # Bytecode scanner prefixes — strip "selector-" for CHECK_MAP lookup
    "selector-unprotected-mint": "unprotected-mint",
    "selector-selfdestruct-unprotected": "selfdestruct-unprotected",
    "selector-access-control": "access-control-bypass",
    "selfdestruct-in-bytecode": "selfdestruct-unprotected",
    "delegatecall-in-bytecode": "unchecked-external-call",
    "tx-origin-usage": "access-control-bypass",
}


def _safe(s, maxlen=12):
    s = str(s).encode("ascii", "replace").decode()
    s = re.sub(r'[\x00-\x1f\x7f]', '', s)  # strip control chars
    return s.strip()[:maxlen]


# ---------------------------------------------------------------------------
# DexScreener fetching
# ---------------------------------------------------------------------------

def fetch_pairs(keyword, chain=None):
    """Fetch pairs from DexScreener. If chain is None, return all chains."""
    try:
        r = requests.get(DEXSCREENER_SEARCH, params={"q": keyword}, timeout=5)
        pairs = r.json().get("pairs", [])
        results = []
        for p in pairs:
            if chain and p.get("chainId") != chain:
                continue
            tok = p.get("baseToken", {})
            addr = tok.get("address", "").lower()
            if not addr:
                continue
            liq = float(p.get("liquidity", {}).get("usd", 0) or 0)
            results.append({
                "address": addr,
                "symbol": tok.get("symbol", "?"),
                "liquidity_usd": liq,
                "pair_address": p.get("pairAddress", "").lower(),
                "chain_id": p.get("chainId", "bsc"),
            })
        return results
    except:
        return []


def fetch_boosted(chain="bsc"):
    try:
        r = requests.get(DEXSCREENER_BOOSTS, timeout=10)
        data = r.json()
        results = []
        for item in data:
            if item.get("chainId") != chain:
                continue
            tok = item.get("token", {})
            addr = tok.get("address", "").lower()
            if not addr:
                continue
            results.append({
                "address": addr,
                "symbol": tok.get("symbol", "?"),
                "liquidity_usd": 0,
                "pair_address": item.get("pairAddress", "").lower(),
                "boosted": True,
            })
        return results
    except:
        return []


# ---------------------------------------------------------------------------
# Parallel pair resolution — resolves 50+ pairs/second
# ---------------------------------------------------------------------------

def resolve_many_pairs(candidates: list, chain="bsc") -> list:
    """Batch-resolve DexScreener pairs for a given chain."""
    weth = CHAIN_WETH.get(chain, CHAIN_WETH["bsc"])
    pair_to_candidates = {}
    enriched = []

    for c in candidates:
        pa = c.get("pair_address", "")
        if pa:
            pair_to_candidates.setdefault(pa, []).append(c)
        else:
            enriched.append(c)

    if not pair_to_candidates:
        return enriched

    t0 = time.time()
    pair_addrs = list(pair_to_candidates.keys())
    resolved = rpc.resolve_pairs(pair_addrs, chain=chain, max_workers=40)
    elapsed = time.time() - t0
    hit_rate = len(resolved) / max(len(pair_addrs), 1) * 100
    print(f"    Resolved {len(resolved)}/{len(pair_addrs)} pairs ({hit_rate:.0f}% live) in {elapsed:.1f}s")

    seen_tokens = set()
    for pa, (t0_addr, t1_addr) in resolved.items():
        for tok_addr in [t0_addr, t1_addr]:
            if tok_addr == weth or tok_addr in seen_tokens:
                continue
            seen_tokens.add(tok_addr)
            sym = _safe(rpc.get_symbol(tok_addr, chain) or "?", 10)
            enriched.append({
                "address": tok_addr,
                "symbol": sym,
                "liquidity_usd": pair_to_candidates[pa][0].get("liquidity_usd", 0),
                "resolved_from": pa,
            })

    return enriched


# ---------------------------------------------------------------------------
# Tiered scanning
# ---------------------------------------------------------------------------

TIER0_SKIP = 0      # cached bytecode, no work
TIER1_SCANNED = 1   # bytecode scanned, clean
TIER2_DEEP = 2      # verified source scanned
TIER3_VERIFY = 3    # on-chain verification needed


def check_cache_before_scan(address: str, chain="bsc") -> dict:
    """Tier 0: Fast bytecode hash check. Returns cached result or None."""
    code_hex, bhash, has_c = rpc.get_code_hash(address, chain)
    bhash = db.bytecode_hash(code_hex)
    if not bhash:
        return {"tier": TIER0_SKIP, "reason": "no_code", "code_hex": code_hex, "bytecode_hash": ""}

    cached = db.get_cached_scan(bhash)
    if cached:
        exploitable, findings = cached
        return {"tier": TIER0_SKIP, "reason": "cached", "bytecode_hash": bhash,
                "cached_exploitable": exploitable, "cached_findings": findings,
                "code_hex": code_hex}

    return {"tier": TIER1_SCANNED, "bytecode_hash": bhash, "code_hex": code_hex}


def _scan_single(address, symbol, fetcher, chain="bsc"):
    """Tier 1-3: Full pipeline with caching."""
    cache_check = check_cache_before_scan(address, chain)
    bhash = cache_check.get("bytecode_hash", "")
    code_hex = cache_check.get("code_hex", "")
    is_verified = False
    behavior_score = 0

    if cache_check.get("reason") == "cached":
        if cache_check.get("cached_exploitable"):
            print(f"  [!] {_safe(symbol,12)} (cached EXPLOITABLE)")
        return None  # cached — already processed

    if not bhash:
        return None

    # -----------------------------------------------------------------------
    # Tier 2: Verified source check
    # -----------------------------------------------------------------------
    src_list = fetcher.get_source_code(address)
    src_data = src_list[0] if src_list else {}
    is_verified = bool(src_data.get("SourceCode") and src_data["SourceCode"] != "null")

    if is_verified:
        meta = fetcher.download_contract_source(address, src_data)
        if not meta:
            db.mark_scanned(address, chain, bhash, verified=True)
            db.set_cached_scan(bhash, False, [])
            return None

        cpath = meta.get("path", "")
        full_source = ""
        if cpath and os.path.isdir(cpath):
            _LIB_DIRS = {"@openzeppelin", "solmate", "forge-std", "node_modules", "@uniswap", "solady"}
            for _root, _dirs, _files in os.walk(cpath):
                _dirs[:] = [d for d in _dirs if d.lower() not in _LIB_DIRS]
                for _f in _files:
                    if _f.endswith(".sol"):
                        try:
                            with open(os.path.join(_root, _f), encoding="utf-8", errors="replace") as sf:
                                full_source += sf.read() + "\n"
                        except Exception:
                            pass
        if not full_source:
            db.mark_scanned(address, chain, bhash, verified=True)
            db.set_cached_scan(bhash, False, [])
            return None

        behavior_score, _ = _score_source(full_source)
        if behavior_score < 15:
            db.mark_scanned(address, chain, bhash, verified=True, behavior_score=behavior_score)
            db.set_cached_scan(bhash, False, [])
            return None

        cname = meta.get("contract_name", "?")
        print(f"  [+] {_safe(symbol,12)} {cname:20s} score={behavior_score:3d} (verified)")

        pr = scan_source(full_source, cname)
        if not pr:
            db.mark_scanned(address, chain, bhash, verified=True, behavior_score=behavior_score)
            db.set_cached_scan(bhash, False, [])
            return None

        print(f"      Patterns: {len(pr)}")

        # Tier 3: On-chain verification
        for pf in pr:
            check = pf.get("check", pf.get("type", ""))
            vc = CHECK_MAP.get(check)
            if vc is None:
                continue
            print(f"      [verifier] Testing {vc}...", end=" ")
            sys.stdout.flush()
            vr = verify_finding(address, chain, vc)
            if vr.get("exploitable"):
                profit = vr.get("profit_estimate", 0)
                print(f"EXPLOITABLE! profit=${profit}")
                db.mark_scanned(address, chain, bhash, verified=True,
                                behavior_score=behavior_score, is_exploitable=True,
                                exploit_details=json.dumps({"check": vc, "profit": profit}))
                db.set_cached_scan(bhash, True, [{"check": vc, "profit": profit}])
                return (address, symbol, cname, vc, profit)
            else:
                print(f"not exploitable")

        db.mark_scanned(address, chain, bhash, verified=True, behavior_score=behavior_score)
        db.set_cached_scan(bhash, False, [])
        return None

    # -----------------------------------------------------------------------
    # Tier 1: Unverified — bytecode scan
    # -----------------------------------------------------------------------
    print(f"  [?] {_safe(symbol,12)} (unverified) -> bytecode scan...", end=" ")
    sys.stdout.flush()
    bc = bytecode_scan(address, "bsc", bytecode=code_hex)
    if not bc or not bc.get("findings"):
        print("clean")
        db.mark_scanned(address, chain, bhash, verified=False)
        db.set_cached_scan(bhash, False, [])
        return None

    high = [f for f in bc["findings"] if f.get("severity") == "High"]
    med = [f for f in bc["findings"] if f.get("severity") == "Medium"]
    print(f"{len(high)} high, {len(med)} medium risks")
    for f in bc["findings"][:5]:
        print(f"      [{f['severity']:6s}] {f['check'][:30]:30s} {f['title'][:60]}")

    if high:
        for finding in high:
            check = finding.get("check", "")
            vc = CHECK_MAP.get(check)
            if vc:
                print(f"      [verifier] Testing {vc}...", end=" ")
                sys.stdout.flush()
                vr = verify_finding(address, chain, vc)
                if vr.get("exploitable"):
                    profit = vr.get("profit_estimate", 0)
                    print(f"EXPLOITABLE! profit=${profit}")
                    db.mark_scanned(address, chain, bhash, verified=False,
                                    is_exploitable=True,
                                    exploit_details=json.dumps({"check": vc, "profit": profit}))
                    db.set_cached_scan(bhash, True, [{"check": vc, "profit": profit}])
                    return (address, symbol, "Unverified", vc, profit)
                else:
                    print(f"not exploitable")

    db.mark_scanned(address, chain, bhash, verified=False)
    db.set_cached_scan(bhash, False, bc["findings"])
    return None


# ---------------------------------------------------------------------------
# Entry point — called from backlog_scan / watch_loop
# ---------------------------------------------------------------------------

def scan_contract(address, symbol, fetcher, chain="bsc", pair_address=None):
    """Full scan pipeline with caching. Returns (exploitable, check, profit) or None."""
    try:
        if pair_address and not rpc.has_code(address, chain):
            resolved = rpc.resolve_pairs([pair_address], chain=chain)
            if not resolved:
                print(f"      stale pair")
                return None
            t0, t1 = resolved[pair_address]
            print(f"      -> {t0[:12]}.../{t1[:12]}...", end="")
            sys.stdout.flush()

            tokens = []
            for tok in [t0, t1]:
                if tok == WBNB:
                    continue
                if not rpc.has_code(tok, chain):
                    continue
                sym = _safe(rpc.get_symbol(tok, chain) or "?", 10)
                tokens.append((tok, sym))
                print(f" {sym}", end="")
            sys.stdout.flush()

            for tok_addr, tok_sym in tokens:
                result = _scan_single(tok_addr, tok_sym, fetcher, chain)
                if result:
                    return result
            print()
            return None

        result = _scan_single(address, symbol, fetcher, chain)
        if result is None:
            print(f"      (no exploit)")
        return result
    except Exception as e:
        return None


# ---------------------------------------------------------------------------
# Backlog scan — processes hundreds of pairs per run
# ---------------------------------------------------------------------------

def backlog_scan(max_contracts=200):
    print("=" * 70)
    print(f"BACKLOG SCAN — {max_contracts} contracts across {len(SUPPORTED_CHAINS)} chains")
    print("=" * 70)

    seed_kg()

    try:
        stats = db.cache_stats()
        print(f"  Cache: {stats['contracts']} contracts, {stats['cached_bytecodes']} bytecodes cached")
    except:
        pass

    config = load_config()
    etherscan_key = get_api_key("etherscan", config)
    t0 = time.time()
    found = []
    per_chain = max(1, max_contracts // len(SUPPORTED_CHAINS))

    # Phase 1: Fetch all pairs from DexScreener (one keyword search for all chains)
    print("\nFetching DexScreener pairs (all chains)...")
    t1 = time.time()
    raw_pairs = []
    for idx, kw in enumerate(KEYWORDS):
        raw_pairs.extend(fetch_pairs(kw))  # no chain filter — API returns all chains
        if (idx + 1) % 25 == 0:
            print(f"    {idx+1}/{len(KEYWORDS)} kw", end="\r")
        time.sleep(0.08)
    print(f"  Keywords done in {time.time()-t1:.0f}s. Raw pairs: {len(raw_pairs)}")

    # Separate by chain (DexScreener chainId -> our chain name)
    chain_pairs = {c: [] for c in SUPPORTED_CHAINS}
    for p in raw_pairs:
        c = p.get("chain_id", "bsc")
        if c in chain_pairs:
            chain_pairs[c].append(p)
        else:
            chain_pairs["bsc"].append(p)

    for chain in SUPPORTED_CHAINS:
        print(f"\n{'='*50}")
        print(f"CHAIN: {chain.upper()} (up to {per_chain} contracts)")
        print(f"{'='*50}")

        fetcher = EtherscanFetcher(api_key=etherscan_key, chain=chain)
        all_pairs = chain_pairs.get(chain, [])[:]

        # Boosted (chain-specific)
        all_pairs.extend(fetch_boosted(chain))

        print(f"  Pairs: {len(all_pairs)}")

        # Dedup + filter
        unique = {}
        for p in all_pairs:
            key = p.get("pair_address") or p["address"]
            if key not in unique:
                unique[key] = p
        candidates = [p for p in unique.values()
                      if p.get("boosted") or (p.get("liquidity_usd", 0) <= 5_000_000)]
        print(f"  In liq range: {len(candidates)}")

        if not candidates:
            continue

        # Cap
        if len(candidates) > per_chain * 3:
            candidates = candidates[:per_chain * 3]

        # Resolve pairs
        enriched = resolve_many_pairs(candidates, chain)

        # Filter fresh and scan
        fresh_ct = 0
        for c in enriched:
            if fresh_ct >= per_chain:
                break
            if db.is_scanned(c["address"], chain):
                continue

            addr = c["address"]
            sym = c["symbol"][:10]
            liq = c.get("liquidity_usd", 0)

            print(f"  [{fresh_ct+1}] {_safe(sym,10)} liq=${liq:>8,.0f}  {addr[:12]}...")
            sys.stdout.flush()

            result = _scan_single(addr, sym, fetcher, chain)
            fresh_ct += 1
            if result:
                found.append(result)
                print(f"\n*** EXPLOITABLE: {_safe(result[1],10)} ({result[2]}) - {result[3]} profit=${result[4]:,} ***\n")
                with open("EXPLOIT_FOUND.txt", "w") as f:
                    f.write(json.dumps({"address": result[0], "symbol": result[1],
                                        "chain": chain, "check": result[3], "profit": result[4]}, indent=2))

    # Summary
    print("\n" + "=" * 70)
    elapsed = time.time() - t0
    stats = db.cache_stats()
    print(f"FINISHED — {elapsed:.0f}s total")
    print(f"Cache: {stats['contracts']} contracts, {stats['cached_bytecodes']} bytecodes, {stats['exploitable']} exploitable")
    if found:
        print(f"EXPLOITABLE FOUND: {len(found)}")
        for r in found:
            print(f"  >> {_safe(r[1],12)} {r[2]:20s} {r[3]:35s} profit=${r[4]:>8,} {r[0]}")
    return found


# ---------------------------------------------------------------------------
# Watch mode
# ---------------------------------------------------------------------------

def watch_loop(interval=120):
    print(f"\n{'=' * 70}")
    print(f"WATCH MODE — Polling every {interval}s")
    print(f"{'=' * 70}")

    config = load_config()
    etherscan_key = get_api_key("etherscan", config)
    fetcher = EtherscanFetcher(api_key=etherscan_key, chain="bsc")

    while True:
        print(f"\n[{time.strftime('%H:%M:%S')}] Polling...")
        t0 = time.time()

        all_pairs = fetch_boosted()
        for kw in KEYWORDS[:20]:
            all_pairs.extend(fetch_pairs(kw))
            time.sleep(0.08)

        unique = {}
        for p in all_pairs:
            key = p.get("pair_address") or p["address"]
            if key not in unique:
                unique[key] = p
        pairs = list(unique.values())

        enriched = resolve_many_pairs(pairs)

        new = 0
        for c in enriched:
            if not db.is_scanned(c["address"], "bsc"):
                result = _scan_single(c["address"], c["symbol"][:10], fetcher)
                new += 1
                if result:
                    print(f"\n*** EXPLOITABLE: {_safe(result[1],10)} - {result[3]} profit=${result[4]:,} ***\n")
                    with open("EXPLOIT_FOUND.txt", "w") as f:
                        f.write(json.dumps({"address": result[0], "symbol": result[1],
                                            "check": result[3], "profit": result[4]}, indent=2))

        elapsed = time.time() - t0
        print(f"  Checked {new} new contracts in {elapsed:.0f}s")
        print(f"  Sleeping {interval}s...")
        time.sleep(interval)


def main():
    parser = argparse.ArgumentParser(description="Real-time contract monitor")
    parser.add_argument("--watch", action="store_true", help="Continuous monitoring")
    parser.add_argument("--interval", type=int, default=120, help="Poll interval (seconds)")
    parser.add_argument("--backlog", type=int, default=100, help="Max backlog contracts")
    parser.add_argument("--stats", action="store_true", help="Show cache stats and exit")
    args = parser.parse_args()

    if args.stats:
        stats = db.cache_stats()
        print(json.dumps(stats, indent=2))
        return

    found = backlog_scan(max_contracts=args.backlog)
    if args.watch:
        watch_loop(interval=args.interval)


if __name__ == "__main__":
    main()
