"""Behavior-based contract ranking.

Scores contracts by custom-logic signals to filter out simple ERC20 clones
and prioritize contracts with unique logic (sync(), pair interaction, etc.).
"""

import os
import re
import json
import time
import requests

ETHERSCAN_V2_BASE = "https://api.etherscan.io/v2/api"
DEFAULT_API_KEY = "EK5MQ2EEX9C26472E5HP3X6GVZ3WZNKGU1"
CHAIN_IDS = {"bsc": 56, "ethereum": 1, "base": 8453, "arbitrum": 42161}

CUSTOM_LOGIC_SIGNALS = [
    (r'\bfunction\s+_update\b.*\boverride\b', 10, "overrides _update"),
    (r'\bfunction\s+_transfer\b.*\boverride\b', 10, "overrides _transfer"),
    (r'\bfunction\s+_beforeTokenTransfer\b', 5, "overrides _beforeTokenTransfer"),
    (r'IUniswapV2Pair', 8, "interacts with UniswapV2Pair"),
    (r'IUniswapV2Router', 8, "interacts with UniswapV2Router"),
    (r'\.sync\s*\(', 15, "calls sync() on pair"),
    (r'pancakeCall|uniswapV2Call', 10, "has flash loan callback"),
    (r'\btaxAmount\b|\bfeeAmount\b|\btakeFee\b', 5, "has fee/tax logic"),
    (r'\bburn\b.*\bamount\b', 3, "has burn logic"),
    (r'\breflection\b|\brebase\b|\breward\b', 5, "has reflection/rebase/reward"),
    (r'\bonlyOwner\b', 2, "has access control"),
    (r'delegatecall', 10, "uses delegatecall"),
    (r'selfdestruct', 10, "uses selfdestruct"),
    (r'\binitialize\b', 3, "has initialize function"),
]

CLONE_PENALTIES = [
    (r'// SPDX-License-Identifier: GPL-3.0\s*\n\s*pragma\s+solidity\s*[>=]+\s*0\.[4589]', 5, "unlicense clone"),
]

_LIBRARY_DIRS = {"@openzeppelin", "solmate", "forge-std", "node_modules", "@uniswap", "solady"}


def _read_contract_source(cpath):
    """Recursively read all non-library .sol files under cpath."""
    source = ""
    for root, dirs, files in os.walk(cpath):
        dirs[:] = [d for d in dirs if d.lower() not in _LIBRARY_DIRS]
        for f in files:
            if f.endswith(".sol"):
                try:
                    with open(os.path.join(root, f), encoding="utf-8", errors="replace") as sf:
                        source += sf.read() + "\n"
                except Exception:
                    pass
    return source


def _score_source(source_text):
    """Score a contract source for custom logic. Higher = more interesting."""
    score = 0
    details = []
    for pattern, points, label in CUSTOM_LOGIC_SIGNALS:
        if re.search(pattern, source_text, re.IGNORECASE):
            score += points
            details.append(label)
    for pattern, points, label in CLONE_PENALTIES:
        if re.search(pattern, source_text):
            score -= points
    lines = source_text.split('\n')
    if len(lines) < 100:
        score -= 10
    if len(lines) > 500:
        score += 5
    return score, details


def _get_source_code(address, api_key, chain_id=56):
    """Fetch source code for a contract address."""
    try:
        resp = requests.get(ETHERSCAN_V2_BASE, params={
            "module": "contract",
            "action": "getsourcecode",
            "address": address,
            "apikey": api_key,
            "chainid": chain_id,
        }, timeout=15)
        data = resp.json()
        if data.get("status") == "1":
            return data.get("result", [{}])[0]
    except Exception:
        pass
    return {}


def _extract_full_source(src_info):
    """Extract full source text from BscScan API response (handles multi-file JSON)."""
    src = src_info.get("SourceCode", "")
    if not src or src in ("", "null"):
        return ""

    if src.startswith("{{"):
        src = src[1:-1]

    if src.startswith("{"):
        try:
            sources = json.loads(src)
            full = ""
            for path, content_obj in sources.get("sources", {}).items():
                c = content_obj.get("content", "") if isinstance(content_obj, dict) else str(content_obj)
                full += c + "\n"
            return full
        except Exception:
            return src

    return src


def score_candidates(candidates, api_key=DEFAULT_API_KEY, chain="bsc"):
    """Score a list of candidate dicts (must have 'address' key) by custom logic.

    Returns scored candidates sorted by score descending.
    """
    chain_id = CHAIN_IDS.get(chain, 56)
    scored = []

    for c in candidates:
        addr = c.get("address", "")
        if not addr:
            continue

        src_info = _get_source_code(addr, api_key, chain_id)
        source = _extract_full_source(src_info)
        if not source:
            continue

        score, details = _score_source(source)
        c["score"] = score
        c["details"] = details
        c["contract_name"] = src_info.get("ContractName", "")
        c["compiler"] = src_info.get("CompilerVersion", "")
        scored.append(c)

    scored.sort(key=lambda x: x.get("score", 0), reverse=True)
    return scored
