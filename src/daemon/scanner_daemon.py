"""
24/7 Contract Scanner Daemon

Architecture:
  Discovery threads (producers) ──► address_queue ──► scan workers (consumers)
                                       │
                                  SQLite dedup (never scans same address twice)

Discovery sources (each runs as its own thread, forever):
  1. DexScreener keyword rotation  — 100+ keywords, cycles every ~5 min
  2. DexScreener latest profiles   — newest token deployments, polls every 30s
  3. DexScreener boosted tokens    — paid-promotion tokens, polls every 60s
  4. PairCreated event poller      — on-chain factory events, polls every 2 min per chain
  5. Etherscan recent verified     — newly source-verified contracts via API

Scan workers:
  - ThreadPoolExecutor, configurable workers (default: 4)
  - Each worker runs full tiered pipeline:
    Tier 0: bytecode hash cache lookup (instant skip if seen before)
    Tier 1: bytecode scan (unverified contracts)
    Tier 2: source pattern scan (verified contracts with interesting logic)
    Tier 3: on-chain exploit verification via Anvil

Usage:
    python -m src.daemon.scanner_daemon
    python -m src.daemon.scanner_daemon --workers 8 --chains bsc ethereum
    python -m src.daemon.scanner_daemon --no-verify   # pattern scan only (faster)
"""
import os, sys, json, time, queue, signal, argparse, threading, requests, hashlib
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timezone

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..")))
from src.fetcher.etherscan_fetcher import EtherscanFetcher
from src.fetcher.behavior_crawler import _score_source, _read_contract_source
from src.config import load_config, get_api_key
from src.scanners.pattern_scanner import scan_source
from src.scanners.bytecode_scanner import scan_bytecode as bytecode_scan
from src.knowledge_graph.exploit_graph import graph
from src.knowledge_graph.seed_exploits import seed as seed_kg
from src import db, rpc

# Import anvil verifier once at module level (not inside hot loops)
try:
    from src.anvil_daemon import verify_finding as anvil_verify
except Exception:
    anvil_verify = None

# ---------------------------------------------------------------------------
# Configuration constants
# ---------------------------------------------------------------------------

DEXSCREENER_SEARCH      = "https://api.dexscreener.com/latest/dex/search"
DEXSCREENER_BOOSTS      = "https://api.dexscreener.com/token-boosts/latest/v1"
DEXSCREENER_PROFILES    = "https://api.dexscreener.com/token-profiles/latest/v1"

SUPPORTED_CHAINS = ["bsc", "ethereum", "base", "arbitrum"]

CHAIN_WETH = {
    "bsc":      "0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c",
    "ethereum": "0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2",
    "base":     "0x4200000000000000000000000000000000000006",
    "arbitrum": "0x82aF49447D8a07e3bd95BD0d56f35241523fBab1",
}

# UniswapV2/PancakeSwap factory addresses per chain
CHAIN_FACTORIES = {
    "bsc":      "0xcA143Ce32Fe78f1f7019d7d551a6402fC5350c73",
    "ethereum": "0x5C69bEe701ef814a2B6a3EDD4B1652CB9cc5aA6f",
    "base":     "0x8909Dc15e40173Ff4699343b6eB8132c65e18eC6",
    "arbitrum": "0xc35DADB65012eC5796536bD9864eD8773aBc74C4",
}

# PairCreated event topic hash
PAIR_CREATED_TOPIC = "0x0d3648bd0f6ba80134a33ba9275ac585d9d315f0ad8355cddefde31afa28d0e9"

# Etherscan chain IDs for API calls
CHAIN_IDS = {"bsc": 56, "ethereum": 1, "base": 8453, "arbitrum": 42161}

KEYWORDS = [
    "moon", "safe", "shib", "floki", "pepe", "bonk", "dog", "doge",
    "baby", "inu", "shiba", "kishu", "husky", "kitty",
    "launch", "new", "fair", "gem", "ultra", "mega",
    "claim", "airdrop", "burn", "reward", "dividend",
    "tax", "fee", "rug", "pump", "dumping",
    "swap", "bridge", "game", "meta", "nft",
    "bet", "win", "prize", "lottery", "casino",
    "presale", "liquidity", "lock", "vesting",
    "ai", "gpt", "chat", "bot", "agent",
    "btc", "bitcoin", "ethereum", "solana",
    "gold", "star", "sun", "mars", "venus",
    "mint", "earn", "rich", "cash", "money",
    "elon", "musk", "cook", "sushi",
    "ape", "monkey", "gorilla", "wolf", "bear", "bull", "whale", "shark",
    "zeus", "thor", "loki", "athena", "dragon",
    "diamond", "ruby", "emerald", "platinum",
    "test", "v3", "v2", "v1",
    "panda", "koala", "otter", "ninja", "wizard",
    "100x", "1000x", "x100", "x1000", "100k",
    "zksync", "polygon", "avax", "scroll",
    "blue", "red", "green", "black", "white",
    "one", "two", "three", "four", "five",
    "turbo", "rocket", "boost", "hyper", "ultra",
    "santa", "christmas", "happy", "lucky",
    "trump", "biden", "maga", "election",
    "next", "first", "king", "queen", "lord",
    "fire", "water", "earth", "wind", "ice",
    "omega", "alpha", "sigma", "delta", "lambda",
]

# Check type mapping: pattern scanner name → anvil verifier name
CHECK_MAP = {
    "sync-during-transfer":     "sync-during-transfer",
    "unprotected-mint":         "unprotected-mint",
    "selfdestruct-unprotected": "selfdestruct-unprotected",
    "unchecked-external-call":  "unchecked-external-call",
    "fee-on-transfer":          "fee-on-transfer-exploit",
    "reentrancy":               "reentrancy",
    "reentrancy-via-token-hook":"reentrancy",
    "oracle-manipulation":      "oracle-manipulation",
    "access-control-bypass":    "access-control-bypass",
    "selector-unprotected-mint":"unprotected-mint",
    "selector-selfdestruct-unprotected": "selfdestruct-unprotected",
    "selector-access-control":  "access-control-bypass",
    "selfdestruct-in-bytecode": "selfdestruct-unprotected",
    "delegatecall-in-bytecode": "unchecked-external-call",
    "tx-origin-usage":          "access-control-bypass",
}

BEHAVIOR_MIN_SCORE = 15

# ---------------------------------------------------------------------------
# Shared state
# ---------------------------------------------------------------------------

_shutdown = threading.Event()

class Stats:
    def __init__(self):
        self._lock = threading.Lock()
        self.discovered    = 0
        self.skipped_dedup = 0
        self.scanned       = 0
        self.cache_hits    = 0
        self.low_score     = 0
        self.findings      = 0
        self.exploitable   = 0
        self.errors        = 0
        self.start_time    = time.time()

    def inc(self, field, n=1):
        with self._lock:
            setattr(self, field, getattr(self, field) + n)

    def snapshot(self):
        with self._lock:
            elapsed = time.time() - self.start_time
            rate = self.scanned / max(elapsed / 3600, 0.001)
            return {
                "uptime_h":    f"{elapsed/3600:.1f}",
                "discovered":  self.discovered,
                "dedup_skip":  self.skipped_dedup,
                "scanned":     self.scanned,
                "cache_hits":  self.cache_hits,
                "low_score":   self.low_score,
                "findings":    self.findings,
                "exploitable": self.exploitable,
                "errors":      self.errors,
                "rate_per_h":  f"{rate:.0f}",
            }


stats = Stats()


class AddressQueue:
    """Thread-safe work queue with in-memory dedup to avoid queueing same address twice."""

    def __init__(self, maxsize=5000):
        self._q     = queue.Queue(maxsize=maxsize)
        self._seen  = set()
        self._lock  = threading.Lock()

    def push(self, address: str, chain: str, symbol: str = "?", source: str = ""):
        addr = address.lower()
        key  = f"{addr}:{chain}"
        with self._lock:
            if key in self._seen:
                return False
            if db.is_scanned(addr, chain):
                stats.inc("skipped_dedup")
                return False
            self._seen.add(key)
        try:
            self._q.put_nowait({"address": addr, "chain": chain,
                                "symbol": symbol, "source": source})
            stats.inc("discovered")
            return True
        except queue.Full:
            with self._lock:
                self._seen.discard(key)
            return False

    def pop(self, timeout=2):
        try:
            return self._q.get(timeout=timeout)
        except queue.Empty:
            return None

    def size(self):
        return self._q.qsize()


work_queue = AddressQueue()

# ---------------------------------------------------------------------------
# Findings log
# ---------------------------------------------------------------------------

FINDINGS_LOG = os.path.join(os.path.dirname(__file__), "..", "..", "findings_log.jsonl")
EXPLOITS_LOG  = os.path.join(os.path.dirname(__file__), "..", "..", "EXPLOITS_FOUND.jsonl")
_log_lock = threading.Lock()


def _log_finding(address, chain, symbol, cname, check, severity, title, evidence, profit=0):
    record = {
        "ts":       datetime.now(timezone.utc).isoformat(),
        "address":  address,
        "chain":    chain,
        "symbol":   symbol,
        "contract": cname,
        "check":    check,
        "severity": severity,
        "title":    title,
        "evidence": str(evidence)[:200],
        "profit":   profit,
    }
    with _log_lock:
        with open(FINDINGS_LOG, "a") as f:
            f.write(json.dumps(record) + "\n")
        if profit > 0 or check in ("unprotected-mint", "sync-during-transfer"):
            with open(EXPLOITS_LOG, "a") as f:
                f.write(json.dumps(record) + "\n")


def _alert(msg: str):
    border = "!" * 70
    print(f"\n{border}\n{msg}\n{border}\n")


# ---------------------------------------------------------------------------
# Discovery thread helpers
# ---------------------------------------------------------------------------

def _safe(s, n=12):
    return str(s or "?").encode("ascii", "replace").decode().strip()[:n]


def _push_pairs(pairs, chain, source):
    """Push a list of {address, symbol} dicts into the work queue."""
    n = 0
    weth = CHAIN_WETH.get(chain, "").lower()
    for p in pairs:
        addr = (p.get("address") or "").lower()
        if not addr or addr == weth:
            continue
        if work_queue.push(addr, chain, p.get("symbol", "?"), source):
            n += 1
    return n


def _dexscreener_search(keyword):
    try:
        r = requests.get(DEXSCREENER_SEARCH, params={"q": keyword}, timeout=6)
        pairs = r.json().get("pairs") or []
        result = []
        for p in pairs:
            tok  = p.get("baseToken") or {}
            addr = tok.get("address", "").lower()
            if not addr:
                continue
            chain_id = p.get("chainId", "bsc")
            liq = float((p.get("liquidity") or {}).get("usd", 0) or 0)
            result.append({
                "address":    addr,
                "symbol":     tok.get("symbol", "?"),
                "chain_id":   chain_id,
                "pair_address": p.get("pairAddress", "").lower(),
                "liquidity_usd": liq,
            })
        return result
    except Exception:
        return []


def _chain_id_to_name(cid):
    return {
        "bsc":      "bsc",
        "ethereum": "ethereum",
        "eth":      "ethereum",
        "base":     "base",
        "arbitrum": "arbitrum",
    }.get(str(cid).lower(), None)


# ---------------------------------------------------------------------------
# Discovery thread 1: DexScreener keyword rotation
# ---------------------------------------------------------------------------

def discovery_keywords(interval_per_kw=2.5):
    """Rotates through all keywords forever. One keyword every interval_per_kw seconds."""
    print("[discovery:keywords] started")
    kw_idx = 0
    while not _shutdown.is_set():
        kw = KEYWORDS[kw_idx % len(KEYWORDS)]
        kw_idx += 1
        try:
            pairs = _dexscreener_search(kw)
            for p in pairs:
                chain = _chain_id_to_name(p.get("chain_id", "bsc"))
                if chain not in SUPPORTED_CHAINS:
                    continue
                work_queue.push(p["address"], chain, p["symbol"], f"dex:kw:{kw}")
        except Exception as e:
            stats.inc("errors")
        _shutdown.wait(interval_per_kw)


# ---------------------------------------------------------------------------
# Discovery thread 2: DexScreener latest token profiles (newest tokens)
# ---------------------------------------------------------------------------

def discovery_latest_profiles(interval=30):
    """Polls DexScreener /token-profiles/latest/v1 for brand-new token deployments."""
    print("[discovery:profiles] started")
    while not _shutdown.is_set():
        try:
            r = requests.get(DEXSCREENER_PROFILES, timeout=10)
            items = r.json() if isinstance(r.json(), list) else []
            for item in items:
                chain = _chain_id_to_name(item.get("chainId", ""))
                if not chain:
                    continue
                links = item.get("links") or []
                addr  = None
                tok_addr = item.get("tokenAddress", "").lower()
                if tok_addr:
                    work_queue.push(tok_addr, chain, item.get("header", "?")[:10], "dex:profiles")
        except Exception:
            stats.inc("errors")
        _shutdown.wait(interval)


# ---------------------------------------------------------------------------
# Discovery thread 3: DexScreener boosted tokens
# ---------------------------------------------------------------------------

def discovery_boosted(interval=60):
    """Polls DexScreener /token-boosts/latest/v1 for boosted tokens."""
    print("[discovery:boosts] started")
    while not _shutdown.is_set():
        try:
            r = requests.get(DEXSCREENER_BOOSTS, timeout=10)
            items = r.json() if isinstance(r.json(), list) else []
            for item in items:
                chain = _chain_id_to_name(item.get("chainId", ""))
                if not chain:
                    continue
                addr = (item.get("tokenAddress") or "").lower()
                if addr:
                    work_queue.push(addr, chain, "boosted", "dex:boosts")
        except Exception:
            stats.inc("errors")
        _shutdown.wait(interval)


# ---------------------------------------------------------------------------
# Discovery thread 4: PairCreated event poller (on-chain factory events)
# ---------------------------------------------------------------------------

def _hex_to_addr(hex_str):
    if not hex_str:
        return ""
    return "0x" + hex_str[-40:].lower()


def _eth_get_logs(factory, topic, chain, from_block, to_block):
    try:
        result = rpc.call("eth_getLogs", [{
            "address": factory,
            "topics":  [topic],
            "fromBlock": hex(from_block),
            "toBlock":   hex(to_block),
        }], chain)
        return result or []
    except Exception:
        return []


def discovery_pair_events(chain, interval=120):
    """
    Polls UniswapV2 factory PairCreated events on-chain.
    Extracts token0 and token1 from each new pair and queues them.
    """
    print(f"[discovery:events:{chain}] started")
    factory = CHAIN_FACTORIES.get(chain)
    if not factory:
        return

    # Start from a recent block (approximate last 1000 blocks = ~5 min on BSC)
    latest_hex = rpc.call("eth_blockNumber", [], chain)
    if not latest_hex:
        return
    last_block = int(latest_hex, 16) - 500
    BATCH = 200   # blocks per poll (small to stay within RPC limits)

    while not _shutdown.is_set():
        try:
            latest_hex = rpc.call("eth_blockNumber", [], chain)
            if not latest_hex:
                _shutdown.wait(interval)
                continue
            current = int(latest_hex, 16)
            if current <= last_block:
                _shutdown.wait(interval)
                continue

            to_block = min(last_block + BATCH, current)
            logs = _eth_get_logs(factory, PAIR_CREATED_TOPIC, chain, last_block + 1, to_block)

            pushed = 0
            for log in logs:
                topics = log.get("topics", [])
                if len(topics) >= 3:
                    token0 = _hex_to_addr(topics[1])
                    token1 = _hex_to_addr(topics[2])
                    weth   = CHAIN_WETH.get(chain, "").lower()
                    for tok in [token0, token1]:
                        if tok and tok != weth:
                            if work_queue.push(tok, chain, "new-pair", f"events:{chain}"):
                                pushed += 1

            last_block = to_block
            if pushed > 0:
                print(f"[events:{chain}] blocks {last_block-BATCH+1}-{to_block}: {len(logs)} pairs, {pushed} queued")

        except Exception as e:
            stats.inc("errors")

        _shutdown.wait(interval)


# ---------------------------------------------------------------------------
# Discovery thread 5: Etherscan recently verified contracts
# ---------------------------------------------------------------------------

def discovery_etherscan_verified(chain, api_key, interval=180):
    """
    Polls Etherscan API for recently source-verified contracts.
    Uses the account txlist on the factory address to find fresh pairs.
    """
    if not api_key:
        return
    print(f"[discovery:etherscan:{chain}] started")
    factory  = CHAIN_FACTORIES.get(chain)
    chain_id = CHAIN_IDS.get(chain, 56)
    ETHERSCAN_BASE = "https://api.etherscan.io/v2/api"

    last_block = 0

    while not _shutdown.is_set():
        try:
            params = {
                "module":    "account",
                "action":    "txlist",
                "address":   factory,
                "sort":      "desc",
                "page":      1,
                "offset":    100,
                "apikey":    api_key,
                "chainid":   chain_id,
            }
            if last_block:
                params["startblock"] = last_block

            r = requests.get(ETHERSCAN_BASE, params=params, timeout=15)
            data = r.json()
            txns = data.get("result") or []
            if not isinstance(txns, list):
                _shutdown.wait(interval)
                continue

            pushed = 0
            for tx in txns:
                # Factory creates new pair — contract address is in tx.contractAddress
                contract_addr = tx.get("contractAddress", "").lower()
                if contract_addr and contract_addr != "0x" and contract_addr != "":
                    # This is the pair address — we need the tokens from it
                    # Just queue the pair address; the scanner will resolve it via pair tokens
                    if work_queue.push(contract_addr, chain, "verified", f"etherscan:{chain}"):
                        pushed += 1
                # Also check "to" field for any interaction with factory
                blk = int(tx.get("blockNumber", 0) or 0)
                if blk > last_block:
                    last_block = blk

            if pushed:
                print(f"[etherscan:{chain}] {pushed} new contracts queued")

        except Exception:
            stats.inc("errors")

        _shutdown.wait(interval)


# ---------------------------------------------------------------------------
# Scanner worker — the consumer
# ---------------------------------------------------------------------------

def _scan_worker(item, fetcher_map, enable_verify=True):
    """
    Full tiered scan pipeline for one address.
    Returns a finding dict if exploitable, else None.
    """
    address = item["address"]
    chain   = item["chain"]
    symbol  = item["symbol"]
    source  = item["source"]

    fetcher = fetcher_map.get(chain)

    try:
        # --- Tier 0: bytecode hash cache ---
        code_hex = rpc.get_code(address, chain) or ""
        if code_hex in ("0x", "0x0", "", None):
            db.mark_scanned(address, chain)
            stats.inc("scanned")
            return None

        bhash = db.bytecode_hash(code_hex)
        cached = db.get_cached_scan(bhash)
        if cached is not None:
            exploitable, findings = cached
            stats.inc("cache_hits")
            db.mark_scanned(address, chain, bhash)
            stats.inc("scanned")
            if exploitable:
                stats.inc("exploitable")
                _alert(f"CACHED EXPLOIT {address} on {chain}: {findings}")
            return None

        # --- Tier 2: Verified source scan ---
        finding = None
        if fetcher:
            src_list = fetcher.get_source_code(address)
            src_data = src_list[0] if src_list else {}
            is_verified = bool(src_data.get("SourceCode") and
                               src_data["SourceCode"] not in ("", "null"))

            if is_verified:
                meta = fetcher.download_contract_source(address, src_data)
                cpath = (meta or {}).get("path", "")
                full_source = _read_contract_source(cpath) if cpath and os.path.isdir(cpath) else ""

                if full_source:
                    bscore, bdetails = _score_source(full_source)
                    if bscore < BEHAVIOR_MIN_SCORE:
                        db.mark_scanned(address, chain, bhash, verified=True,
                                        behavior_score=bscore)
                        db.set_cached_scan(bhash, False, [])
                        stats.inc("low_score")
                        stats.inc("scanned")
                        return None

                    cname = (meta or {}).get("contract_name", "?")
                    print(f"  [scan] {_safe(symbol)} {cname:18s} score={bscore:3d} "
                          f"chain={chain} src={source}")

                    pattern_findings = scan_source(full_source, cname)
                    if pattern_findings:
                        stats.inc("findings", len(pattern_findings))
                        for pf in pattern_findings:
                            _log_finding(address, chain, symbol, cname,
                                         pf["check"], pf["severity"],
                                         pf["title"], pf.get("evidence", ""))
                            print(f"    [{pf['severity']:8s}] {pf['check']:35s} {pf['title'][:55]}")

                        if enable_verify and anvil_verify:
                            for pf in pattern_findings:
                                vc = CHECK_MAP.get(pf["check"])
                                if not vc:
                                    continue
                                try:
                                    vr = anvil_verify(address, chain, vc)
                                    if vr.get("exploitable"):
                                        profit = vr.get("profit_estimate", 0)
                                        stats.inc("exploitable")
                                        db.mark_scanned(address, chain, bhash, verified=True,
                                                        behavior_score=bscore, is_exploitable=True,
                                                        exploit_details=json.dumps({"check": vc, "profit": profit}))
                                        db.set_cached_scan(bhash, True, [{"check": vc, "profit": profit}])
                                        _log_finding(address, chain, symbol, cname,
                                                     vc, "CRITICAL", "ON-CHAIN EXPLOITABLE", "", profit)
                                        _alert(f"🚨 EXPLOIT CONFIRMED 🚨\n"
                                               f"  Address : {address}\n"
                                               f"  Chain   : {chain}\n"
                                               f"  Symbol  : {symbol}\n"
                                               f"  Contract: {cname}\n"
                                               f"  Check   : {vc}\n"
                                               f"  Profit  : ${profit:,}")
                                        finding = {"address": address, "chain": chain,
                                                   "symbol": symbol, "contract": cname,
                                                   "check": vc, "profit": profit}
                                        stats.inc("scanned")
                                        return finding
                                except Exception:
                                    pass

                    db.mark_scanned(address, chain, bhash, verified=True,
                                    behavior_score=bscore)
                    db.set_cached_scan(bhash, False, [])
                    stats.inc("scanned")
                    return None

        # --- Tier 1: Unverified — bytecode scan ---
        bc = bytecode_scan(address, chain, bytecode=code_hex)
        if bc and bc.get("findings"):
            high = [f for f in bc["findings"] if f["severity"] in ("High", "Critical")]
            if high:
                stats.inc("findings", len(high))
                cname = f"unverified:{address[:8]}"
                for f in high:
                    _log_finding(address, chain, symbol, cname,
                                 f["check"], f["severity"], f["title"], f.get("evidence",""))
                    print(f"  [byte] {_safe(symbol)} [{f['severity']:8s}] {f['check']:30s} {address[:16]}...")

                if enable_verify and anvil_verify:
                    for f in high:
                        vc = CHECK_MAP.get(f["check"])
                        if not vc:
                            continue
                        try:
                            vr = anvil_verify(address, chain, vc)
                            if vr.get("exploitable"):
                                profit = vr.get("profit_estimate", 0)
                                stats.inc("exploitable")
                                db.mark_scanned(address, chain, bhash, verified=False,
                                                is_exploitable=True,
                                                exploit_details=json.dumps({"check": vc, "profit": profit}))
                                db.set_cached_scan(bhash, True, [{"check": vc, "profit": profit}])
                                _log_finding(address, chain, symbol, "Unverified",
                                             vc, "CRITICAL", "ON-CHAIN EXPLOITABLE", "", profit)
                                _alert(f"🚨 EXPLOIT CONFIRMED (unverified) 🚨\n"
                                       f"  Address: {address}\n"
                                       f"  Chain  : {chain}\n"
                                       f"  Check  : {vc}\n"
                                       f"  Profit : ${profit:,}")
                                finding = {"address": address, "chain": chain,
                                           "symbol": symbol, "contract": "unverified",
                                           "check": vc, "profit": profit}
                                stats.inc("scanned")
                                return finding
                        except Exception:
                            pass

        db.mark_scanned(address, chain, bhash, verified=False)
        db.set_cached_scan(bhash, False, [])
        stats.inc("scanned")
        return None

    except Exception as e:
        stats.inc("errors")
        return None


# ---------------------------------------------------------------------------
# Stats reporter
# ---------------------------------------------------------------------------

def stats_reporter(interval=60):
    """Prints a live stats summary every interval seconds."""
    while not _shutdown.is_set():
        _shutdown.wait(interval)
        if _shutdown.is_set():
            break
        snap = stats.snapshot()
        db_snap = {}
        try:
            db_snap = db.cache_stats()
        except Exception:
            pass
        print(f"\n{'─'*70}")
        print(f"  📊 SCANNER STATS  [{datetime.now(timezone.utc).strftime('%H:%M:%S')} UTC]")
        print(f"  Uptime     : {snap['uptime_h']}h")
        print(f"  Discovered : {snap['discovered']}  |  Queue size: {work_queue.size()}")
        print(f"  Scanned    : {snap['scanned']}  |  {snap['rate_per_h']}/hr")
        print(f"  Cache hits : {snap['cache_hits']}  |  Low score skips: {snap['low_score']}")
        print(f"  Findings   : {snap['findings']}  |  Exploitable: {snap['exploitable']}")
        print(f"  DB total   : {db_snap.get('contracts','?')} contracts, "
              f"{db_snap.get('cached_bytecodes','?')} bytecodes, "
              f"{db_snap.get('exploitable','?')} exploitable")
        print(f"  Errors     : {snap['errors']}")
        print(f"{'─'*70}\n")


# ---------------------------------------------------------------------------
# Main daemon entry point
# ---------------------------------------------------------------------------

def run_daemon(chains=None, num_workers=4, enable_verify=True, keyword_interval=2.5):
    global work_queue
    chains = chains or SUPPORTED_CHAINS

    # Load config and API keys
    config       = load_config()
    etherscan_key = get_api_key("etherscan", config)

    # Seed knowledge graph
    seed_kg()
    print(f"[daemon] Knowledge graph seeded")

    # Pre-start anvil daemon if verification is enabled
    if enable_verify and anvil_verify:
        try:
            anvil_verify("0x0000000000000000000000000000000000000001", chains[0], "fee-on-transfer")
            print(f"[daemon] Anvil daemon ready")
        except Exception as e:
            print(f"[daemon] Anvil daemon failed to start: {e}")

    # Build per-chain Etherscan fetchers
    fetcher_map = {
        chain: EtherscanFetcher(api_key=etherscan_key, chain=chain)
        for chain in chains
        if etherscan_key
    }

    print(f"\n{'='*70}")
    print(f"  🔍 CryptoScanner 24/7 Daemon")
    print(f"  Chains    : {', '.join(chains)}")
    print(f"  Workers   : {num_workers}")
    print(f"  Verify    : {'enabled' if enable_verify else 'pattern-only'}")
    print(f"  API key   : {'✓' if etherscan_key else '✗ (no Etherscan key — source scans disabled)'}")
    print(f"  Findings  → {FINDINGS_LOG}")
    print(f"  Exploits  → {EXPLOITS_LOG}")
    print(f"{'='*70}\n")

    db_snap = db.cache_stats()
    print(f"[daemon] DB: {db_snap['contracts']} contracts already scanned, "
          f"{db_snap['cached_bytecodes']} bytecode hashes cached\n")

    # -----------------------------------------------------------------------
    # Start discovery threads
    # -----------------------------------------------------------------------
    discovery_threads = []

    # 1. Keyword rotation (all chains via DexScreener)
    t = threading.Thread(target=discovery_keywords,
                         args=(keyword_interval,), daemon=True, name="kw-discovery")
    t.start()
    discovery_threads.append(t)

    # 2. Latest token profiles
    t = threading.Thread(target=discovery_latest_profiles,
                         args=(30,), daemon=True, name="profiles-discovery")
    t.start()
    discovery_threads.append(t)

    # 3. Boosted tokens
    t = threading.Thread(target=discovery_boosted,
                         args=(60,), daemon=True, name="boosts-discovery")
    t.start()
    discovery_threads.append(t)

    # 4. PairCreated event poller (one thread per chain)
    for chain in chains:
        t = threading.Thread(target=discovery_pair_events,
                             args=(chain, 120), daemon=True, name=f"events-{chain}")
        t.start()
        discovery_threads.append(t)

    # 5. Etherscan verified contracts (one thread per chain)
    if etherscan_key:
        for chain in chains:
            t = threading.Thread(target=discovery_etherscan_verified,
                                 args=(chain, etherscan_key, 180),
                                 daemon=True, name=f"etherscan-{chain}")
            t.start()
            discovery_threads.append(t)

    # Stats reporter
    t = threading.Thread(target=stats_reporter, args=(60,), daemon=True, name="stats")
    t.start()

    print(f"[daemon] {len(discovery_threads)} discovery threads started")
    print(f"[daemon] {num_workers} scan workers starting...\n")

    # -----------------------------------------------------------------------
    # Scan worker pool — runs until shutdown
    # -----------------------------------------------------------------------
    exploits_found = []

    with ThreadPoolExecutor(max_workers=num_workers, thread_name_prefix="scan") as executor:
        futures = {}

        while not _shutdown.is_set():
            # Fill executor up to max_workers × 2 pending futures
            while len(futures) < num_workers * 2 and not _shutdown.is_set():
                item = work_queue.pop(timeout=1)
                if item is None:
                    break
                fut = executor.submit(_scan_worker, item, fetcher_map, enable_verify)
                futures[fut] = item

            # Harvest completed futures
            done = [f for f in list(futures) if f.done()]
            for fut in done:
                item = futures.pop(fut)
                try:
                    result = fut.result()
                    if result:
                        exploits_found.append(result)
                except Exception:
                    stats.inc("errors")

            if not futures and work_queue.size() == 0:
                # Nothing in flight and queue empty — wait a moment
                time.sleep(1)

    return exploits_found


def _signal_handler(sig, frame):
    print("\n[daemon] Shutdown signal received. Finishing in-flight scans...")
    _shutdown.set()


def main():
    parser = argparse.ArgumentParser(description="CryptoScanner 24/7 Daemon")
    parser.add_argument("--workers",  type=int, default=4,
                        help="Number of parallel scan workers (default: 4)")
    parser.add_argument("--chains",   nargs="+", default=SUPPORTED_CHAINS,
                        choices=SUPPORTED_CHAINS, help="Chains to scan")
    parser.add_argument("--no-verify", action="store_true",
                        help="Skip on-chain verification (faster, pattern scan only)")
    parser.add_argument("--kw-interval", type=float, default=2.5,
                        help="Seconds between DexScreener keyword searches (default: 2.5)")
    parser.add_argument("--stats-only", action="store_true",
                        help="Print DB stats and exit")
    args = parser.parse_args()

    if args.stats_only:
        snap = db.cache_stats()
        print(json.dumps(snap, indent=2))
        # Count findings log
        try:
            with open(FINDINGS_LOG) as f:
                lines = sum(1 for _ in f)
            print(f"findings_log.jsonl: {lines} findings")
        except Exception:
            pass
        return

    signal.signal(signal.SIGINT,  _signal_handler)
    signal.signal(signal.SIGTERM, _signal_handler)

    run_daemon(
        chains=args.chains,
        num_workers=args.workers,
        enable_verify=not args.no_verify,
        keyword_interval=args.kw_interval,
    )

    # Final summary
    print("\n[daemon] Shutdown complete.")
    snap = stats.snapshot()
    print(f"  Total scanned   : {snap['scanned']}")
    print(f"  Total findings  : {snap['findings']}")
    print(f"  Exploitable     : {snap['exploitable']}")
    print(f"  Run time        : {snap['uptime_h']}h")


if __name__ == "__main__":
    main()
