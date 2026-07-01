"""Cross-contract interaction analysis.

Uses on-chain data to map contract interaction graphs and detect
multi-contract vulnerabilities (oracle manipulation, flash loan attacks,
cross-contract reentrancy).
"""

import os
import re
import json
import time
from collections import defaultdict
from typing import Optional

QUERY_TIMEOUT = 60


def _run_cast(method: str, params: list, rpc: str) -> Optional[str]:
    """Run `cast call` and return the decoded result."""
    import subprocess
    sig = f"{method}({','.join(params)})"
    try:
        r = subprocess.run(
            ["cast", "call", "--rpc-url", rpc, "--evm-version", "shanghai"] + ["0x" + "0" * 40] + [sig],
            capture_output=True, text=True, timeout=QUERY_TIMEOUT,
        )
        return r.stdout.strip()
    except Exception:
        return None


CHAIN_RPCS = {
    "bsc": "https://bsc-dataseed1.binance.org",
    "ethereum": "https://eth.llamarpc.com",
    "base": "https://mainnet.base.org",
    "arbitrum": "https://arb1.arbitrum.io/rpc",
}

DEX_FACTORIES = {
    "bsc": {
        "PancakeSwapV2": "0xcA143Ce32Fe78f1f7019d7d551a6402fC5350c73",
        "PancakeSwapV3": "0x0BFbCF9fa4f9C56B0F40a671Ad40E0805A091865",
        "Biswap": "0x858E3312ed3A876947EA49d572A7C42DE08af7EE",
    },
    "ethereum": {
        "UniswapV2": "0x5C69bEe701ef814a2B6a3EDD4B1652CB9cc5aA6f",
        "UniswapV3": "0x1F98431c8aD98523631AE4a59f267346ea31F984",
        "SushiSwap": "0xC0AEe478e3658e2610c5F7A4A2E1777cE9e4f2Ac",
    },
    "base": {
        "UniswapV3": "0x33128a8fC17869897dcE68Ed026d694621f6FDfD",
        "SushiSwap": "0xc35DADB65012eC5796536bD9864eD8773aBc74C4",
    },
    "arbitrum": {
        "UniswapV3": "0x1F98431c8aD98523631AE4a59f267346ea31F984",
        "SushiSwap": "0x1b02dA8Cb0d097eB8D57A175b88c7D8b47997506",
    },
}

ERC20_INTERFACES = {
    "name": "0x06fdde03",
    "symbol": "0x95d89b41",
    "decimals": "0x313ce567",
    "totalSupply": "0x18160ddd",
}

REENTRANCY_SENSITIVE_FUNCTIONS = [
    "transfer", "transferFrom", "safeTransfer", "safeTransferFrom",
    "call", "delegatecall", "send", "tokensReceived",
]

ORACLE_SENSITIVE_FUNCTIONS = [
    "getReserves", "updateOracle", "spotPrice", "twapPrice",
    "getAmountOut", "getAmountIn", "quote",
]


class CrossContractScanner:
    def __init__(self, chain: str = "bsc"):
        self.chain = chain
        self.rpc = CHAIN_RPCS.get(chain, CHAIN_RPCS["bsc"])
        self.factories = DEX_FACTORIES.get(chain, {})

    def find_pairs_for_token(self, token_address: str) -> list:
        """Find all DEX pairs that a token is listed on."""
        pairs = []
        for dex_name, factory_addr in self.factories.items():
            for quote_token in self._get_common_quotes():
                pair_addr = self._get_pair(factory_addr, token_address, quote_token)
                if pair_addr and pair_addr != "0x0000000000000000000000000000000000000000":
                    pairs.append({
                        "dex": dex_name,
                        "factory": factory_addr,
                        "pair": pair_addr,
                        "quote_token": quote_token,
                    })
        return pairs

    def _get_common_quotes(self) -> list:
        if self.chain == "bsc":
            return [
                "0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c",
                "0x55d398326f99059fF775485246999027B3197955",
                "0xe9e7CEA3DedcA5984780Bafc599bD69ADd087D56",
            ]
        return [
            "0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2",
            "0xdAC17F958D2ee523a2206206994597C13D831ec7",
            "0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48",
        ]

    def _get_pair(self, factory: str, token_a: str, token_b: str) -> Optional[str]:
        import subprocess
        try:
            r = subprocess.run(
                [
                    "cast", "call", "--rpc-url", self.rpc,
                    "--evm-version", "shanghai",
                    factory,
                    f"getPair(address,address)(address)",
                    token_a, token_b,
                ],
                capture_output=True, text=True, timeout=QUERY_TIMEOUT,
            )
            return r.stdout.strip() if r.returncode == 0 else None
        except Exception:
            return None

    def analyze_contract_interactions(self, source_code: str) -> dict:
        """Extract all external contract addresses and function calls from source."""
        result = {
            "external_addresses": set(),
            "called_functions": defaultdict(list),
            "delegatecalls": [],
            "flash_loan_calls": [],
            "dex_interactions": [],
            "transfer_calls": [],
        }

        # Extract hardcoded addresses
        addr_pattern = re.compile(r'0x[a-fA-F0-9]{40}')
        for m in addr_pattern.finditer(source_code):
            result["external_addresses"].add(m.group())

        # Find .call{...}() and .delegatecall{...}()
        call_pattern = re.compile(r'\.(call|delegatecall)\s*(\{([^}]*)\})?\s*\(')
        for m in call_pattern.finditer(source_code):
            call_type = m.group(1)
            target = self._extract_call_target(source_code, m.start())
            result["called_functions"][call_type].append(target or "dynamic")

        # Find flash loan calls
        for m in re.finditer(r'(flashLoan|flashloan)\s*\(', source_code):
            result["flash_loan_calls"].append(m.group())

        # Find DEX interactions
        for func in ["swapExactTokensForTokens", "swapExactETHForTokens",
                       "swapTokensForExactETH", "getAmountOut", "sync("]:
            for m in re.finditer(re.escape(func), source_code, re.IGNORECASE):
                result["dex_interactions"].append(m.group())

        # Find transfer calls
        for func in ["transfer(", "transferFrom(", "safeTransfer("]:
            for m in re.finditer(re.escape(func), source_code):
                result["transfer_calls"].append(m.group())

        result["external_addresses"] = list(result["external_addresses"])
        return result

    def _extract_call_target(self, source: str, idx: int) -> Optional[str]:
        """Extract the address/contract being called on."""
        before = source[max(0, idx - 200):idx]
        addr_match = re.search(r'0x[a-fA-F0-9]{40}', before)
        if addr_match:
            return addr_match.group()
        var_match = re.search(r'(\w+)\s*\.\s*(?:call|delegatecall)\s*', source[max(0, idx - 100):idx + 50])
        if var_match:
            return var_match.group(1)
        return None

    def detect_interaction_risks(self, source_code: str) -> list:
        """Flag risky interaction patterns."""
        sl = source_code.lower()
        risks = []
        interactions = self.analyze_contract_interactions(source_code)

        # Risk 1: External call inside loop
        loop_pattern = re.compile(r'(for|while)\s*\(.*\{')
        for m in loop_pattern.finditer(sl):
            loop_start = m.end()
            after_loop = sl[loop_start:loop_start + 2000]
            if re.search(r'\.(call|delegatecall)\s*\{', after_loop):
                risks.append({
                    "risk": "call-in-loop",
                    "severity": "High",
                    "detail": "External call inside loop — gas griefing / DoS risk",
                })
                break

        # Risk 2: Multiple delegatecall targets
        if len(interactions["delegatecalls"]) > 1:
            risks.append({
                "risk": "multiple-delegatecalls",
                "severity": "High",
                "detail": f"{len(interactions['delegatecalls'])} delegatecall(s) found — storage corruption risk",
            })

        # Risk 3: Flash loan + DEX interaction
        if interactions["flash_loan_calls"] and interactions["dex_interactions"]:
            risks.append({
                "risk": "flash-loan-dex-combo",
                "severity": "Medium",
                "detail": "Flash loan + DEX swap combo — possible price manipulation attack surface",
            })

        # Risk 4: Oracle-sensitive function + unvalidated input
        for func in ORACLE_SENSITIVE_FUNCTIONS:
            if func in sl:
                risks.append({
                    "risk": "oracle-function-exposed",
                    "severity": "Medium",
                    "detail": f"Oracle-sensitive function '{func}()' found — check for manipulation resistance",
                })

        # Risk 5: Low-level call in reentrancy-sensitive context
        for m in re.finditer(r'\.(call|delegatecall)\s*\{', sl):
            before = sl[max(0, m.start() - 500):m.start()]
            state_after = re.search(r'(transfer|send|mint|burn)\s*\(', before)
            if state_after:
                risks.append({
                    "risk": "reentrancy-context",
                    "severity": "High",
                    "detail": "External call after state-changing operation — reentrancy risk",
                })
                break

        # Risk 6: Hardcoded address + mutable state
        if interactions["external_addresses"]:
            for addr in interactions["external_addresses"][:10]:
                if addr not in ["0x" + "0" * 40]:
                    risks.append({
                        "risk": "hardcoded-address",
                        "severity": "Info",
                        "detail": f"Hardcoded address {addr[:20]}... — verify it's the intended contract",
                    })

        return risks

    def build_interaction_graph(self, contract_address: str, depth: int = 1) -> dict:
        """Build a graph of contracts that interact with the target."""
        graph = {
            "target": contract_address,
            "pairs": [],
            "interacting_contracts": set(),
            "tokens": set(),
        }

        pairs = self.find_pairs_for_token(contract_address)
        graph["pairs"] = pairs
        for p in pairs:
            graph["interacting_contracts"].add(p["pair"])
            graph["tokens"].add(p["quote_token"])

        if depth > 1:
            for p in pairs:
                deeper = self.find_pairs_for_token(p["quote_token"])
                for dp in deeper:
                    graph["interacting_contracts"].add(dp["pair"])

        graph["interacting_contracts"] = list(graph["interacting_contracts"])
        graph["tokens"] = list(graph["tokens"])
        return graph


def scan_interactions(contract_address: str, chain: str = "bsc", source_code: str = "") -> dict:
    """Entry point — scan cross-contract risks for a target."""
    scanner = CrossContractScanner(chain=chain)

    result = {
        "address": contract_address,
        "chain": chain,
        "pairs": [],
        "interaction_risks": [],
        "contract_interactions": {},
    }

    pairs = scanner.find_pairs_for_token(contract_address)
    result["pairs"] = pairs

    if source_code:
        result["interaction_risks"] = scanner.detect_interaction_risks(source_code)
        result["contract_interactions"] = scanner.analyze_contract_interactions(source_code)

    return result
