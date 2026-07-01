"""Parallel RPC layer — multi-chain, 50+ concurrent calls."""
import json, time, requests, hashlib
from concurrent.futures import ThreadPoolExecutor, as_completed

CHAIN_ENDPOINTS = {
    "bsc": [
        "https://bsc-dataseed1.binance.org", "https://bsc-dataseed2.binance.org",
        "https://bsc-dataseed3.binance.org", "https://bsc-dataseed4.binance.org",
        "https://bsc-dataseed1.defibit.io", "https://bsc-dataseed2.defibit.io",
    ],
    "ethereum": ["https://eth.llamarpc.com", "https://rpc.ankr.com/eth"],
    "base": ["https://mainnet.base.org", "https://base-rpc.publicnode.com"],
    "arbitrum": ["https://arb1.arbitrum.io/rpc", "https://rpc.ankr.com/arbitrum"],
}

CHAIN_WETH = {
    "bsc": "0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c",
    "ethereum": "0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2",
    "base": "0x4200000000000000000000000000000000000006",
    "arbitrum": "0x82aF49447D8a07e3bd95BD0d56f35241523fBab1",
}

REQ_TIMEOUT = 15


_rpc_idx = 0


def _next_endpoint(chain="bsc"):
    global _rpc_idx
    endpoints = CHAIN_ENDPOINTS.get(chain, CHAIN_ENDPOINTS["bsc"])
    ep = endpoints[_rpc_idx % len(endpoints)]
    _rpc_idx += 1
    return ep


def _post(endpoint, payload):
    try:
        r = requests.post(endpoint, json=payload, timeout=REQ_TIMEOUT)
        return r.json().get("result")
    except:
        return None


def call(method, params, chain="bsc"):
    return _post(_next_endpoint(chain), {"jsonrpc": "2.0", "method": method, "params": params, "id": 1})


def get_code(address, chain="bsc"):
    return call("eth_getCode", [address, "latest"], chain)


def eth_call(to, data, chain="bsc"):
    return call("eth_call", [{"to": to, "data": data}, "latest"], chain)


def has_code(address, chain="bsc") -> bool:
    code = get_code(address, chain)
    return bool(code and code not in ("0x", "0x0"))


def parse_address(hex_result):
    if not hex_result or hex_result == "0x":
        return None
    return "0x" + hex_result[-40:].lower()


def _resolve_single_pair_chain(args):
    pair_addr, chain = args
    code = get_code(pair_addr, chain)
    if not code or code in ("0x", "0x0"):
        return (pair_addr, None)
    d0 = eth_call(pair_addr, "0x0dfe1681", chain)
    d1 = eth_call(pair_addr, "0xd21220a7", chain)
    t0 = parse_address(d0)
    t1 = parse_address(d1)
    if not t0 or not t1:
        return (pair_addr, None)
    return (pair_addr, (t0, t1))


def resolve_pairs(pair_addresses: list, chain="bsc", max_workers=30) -> dict:
    """Resolve multiple pairs in parallel. Returns {pair_addr: (t0, t1)} for live pairs."""
    results = {}
    with ThreadPoolExecutor(max_workers=max_workers) as pool:
        fut_map = {pool.submit(_resolve_single_pair_chain, (pa, chain)): pa for pa in pair_addresses}
        for fut in as_completed(fut_map):
            pa = fut_map[fut]
            try:
                res = fut.result()
                if res and res[1]:
                    results[pa] = res[1]
            except:
                pass
    return results


def get_symbol(address, chain="bsc") -> str:
    data = eth_call(address, "0x95d89b41", chain)
    if not data or len(data) < 74:
        return ""
    try:
        length = int(data[64:128], 16)
        raw = bytes.fromhex(data[128:128 + length * 2])
        return raw.decode("utf-8", errors="replace")[:10]
    except:
        return ""


def batch_token_check(token_addresses: list, chain="bsc", max_workers=30) -> dict:
    """Check multiple tokens in parallel. Returns {addr: {"code": hex, "symbol": str, "has_code": bool}}."""
    def _check(addr):
        code = get_code(addr, chain)
        has_c = bool(code and code not in ("0x", "0x0"))
        sym = get_symbol(addr, chain) if has_c else ""
        return addr, {"code": code or "0x", "symbol": sym, "has_code": has_c}

    results = {}
    with ThreadPoolExecutor(max_workers=max_workers) as pool:
        fut_map = {pool.submit(_check, a): a for a in token_addresses}
        for fut in as_completed(fut_map):
            try:
                addr, data = fut.result()
                results[addr] = data
            except:
                pass
    return results


def get_code_hash(address, chain="bsc"):
    """Return (code_hex, bytecode_hash, has_code)."""
    code = get_code(address, chain)
    has_c = bool(code and code not in ("0x", "0x0"))
    bhash = ""
    if has_c:
        bhash = hashlib.sha256(code.encode()).hexdigest()
    return code or "0x", bhash, has_c


def get_block_number(chain="bsc"):
    return call("eth_blockNumber", [], chain)


def get_logs(address, topics, from_block, to_block, chain="bsc"):
    """Fetch logs for a contract address + optional topics, returning raw log entries or []."""
    params = {
        "address": address,
        "fromBlock": hex(from_block),
        "toBlock": hex(to_block),
    }
    if topics:
        params["topics"] = topics
    result = call("eth_getLogs", [params], chain)
    return result or []
