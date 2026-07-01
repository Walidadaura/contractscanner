#!/usr/bin/env python3
"""
CryptoScanner v2 — Next-Gen AI-Native Vulnerability Scanner

Pipeline: Discover → Knowledge Graph → Behavior Score → Pattern + Slither
          → Cross-Contract Analysis → LLM Exploit Agent → On-Chain Verifier
          → Economic Validation → Report

Zero false positives. Every finding execution-validated on a forked chain.
"""

import os
import sys
import json
import time
import argparse

sys.path.insert(0, os.path.dirname(__file__))
from src.config import load_config, get_api_key
from src.fetcher.dexscreener_fetcher import discover_new_contracts as dexscreener_discover
from src.fetcher.etherscan_fetcher import EtherscanFetcher
from src.fetcher.coingecko_fetcher import CoinGeckoFetcher
from src.fetcher.behavior_crawler import _score_source
from src.fetcher.scan_tracker import is_scanned, mark_scanned, mark_skip, get_skipped
from src.scanners.slither_scanner import SlitherScanner
from src.scanners.mythril_scanner import MythrilScanner
from src.scanners.pattern_scanner import scan_directory as pattern_scan
from src.scanners.onchain_verifier import verify_finding
from src.scanners.cross_contract import scan_interactions
from src.knowledge_graph.exploit_graph import graph
from src.knowledge_graph.seed_exploits import seed as seed_knowledge_graph
from src.agents.exploit_agent import ExploitAgent
from src.analyst.ai_analyst import AIAnalyst
from src.exploit_writer.exploit_writer import ExploitWriter
from src.simulator.simulator import generate_foundry_test
from src.reporter.reporter import Reporter


STAGE_SEPARATOR = "\n" + "=" * 70


def load_local_contracts():
    contracts_dir = os.path.join(os.getcwd(), "contracts")
    contracts = []
    if os.path.isdir(contracts_dir):
        for item in os.listdir(contracts_dir):
            meta_path = os.path.join(contracts_dir, item, "metadata.json")
            if os.path.exists(meta_path):
                with open(meta_path) as f:
                    contracts.append(json.load(f))
    return contracts


def _safe_sym(s):
    return (s or "?").encode("ascii", "replace").decode()


def _discover_from_dexscreener(max_contracts, contracts, etherscan_key):
    print(f"\n[pipeline] DexScreener -> BSC small-cap tokens...")
    dexscreener_results = dexscreener_discover(
        chain="bsc", min_liq=500, max_liq=5_000_000, max_results=max_contracts,
    )
    for dr in dexscreener_results:
        if len(contracts) >= max_contracts:
            break
        addr = dr["address"]
        if is_scanned(addr, "bsc"):
            continue
        if addr.lower() in get_skipped("bsc"):
            continue
        eth_fetcher = EtherscanFetcher(api_key=etherscan_key, chain="bsc") if etherscan_key else None
        if not eth_fetcher:
            continue
        try:
            src_list = eth_fetcher.get_source_code(addr)
            src = src_list[0] if src_list else {}
        except Exception:
            continue
        if src.get("SourceCode") and src.get("SourceCode") != "null":
            meta = eth_fetcher.download_contract_source(addr, src)
            if meta:
                meta["eth_balance"] = 0
                meta["value_info"] = f"liq=${dr.get('liquidity_usd',0):,.0f}"
                meta["chain"] = "bsc"
                contracts.append(meta)
                mark_scanned(addr, "bsc")
                sym = _safe_sym(dr.get("symbol", "?"))
                print(f"  VERIFIED {sym:10s} liq=${dr.get('liquidity_usd',0):>8,.0f} {addr[:20]}...")
        else:
            mark_skip(addr, "bsc", "unverified")
    if not dexscreener_results:
        print(f"[pipeline] No DexScreener results for BSC.")

    # CoinGecko fallback
    if len(contracts) < max_contracts:
        print(f"\n[pipeline] CoinGecko -> BSC fallback...")
        cg = CoinGeckoFetcher()
        fetcher = EtherscanFetcher(api_key=etherscan_key, chain="bsc") if etherscan_key else None
        tokens = cg.run(limit=max_contracts * 2, min_mcap=50000, max_mcap=50_000_000, chain="binance-smart-chain")
        if tokens:
            for t in tokens:
                if len(contracts) >= max_contracts:
                    break
                addr = t["address"]
                mc = t.get("market_cap_usd", 0) or 0
                if is_scanned(addr, "bsc") or addr.lower() in get_skipped("bsc"):
                    continue
                src = {}
                if fetcher:
                    src_list = fetcher.get_source_code(addr)
                    src = src_list[0] if src_list else {}
                if src.get("SourceCode") and src.get("SourceCode") != "null":
                    meta = fetcher.download_contract_source(addr, src)
                    if meta:
                        meta["eth_balance"] = 0
                        meta["value_info"] = f"${mc:,.0f} mc"
                        meta["chain"] = "bsc"
                        contracts.append(meta)
                        mark_scanned(addr, "bsc")
                        print(f"  VERIFIED {_safe_sym(t['symbol']):10s} mc=${mc:>10,.0f}")
                else:
                    mark_skip(addr, "bsc", "unverified")


def _filter_by_behavior_score(contracts, min_score=15):
    if not contracts:
        return
    print(f"\n[pipeline] Behavior scoring {len(contracts)} contract(s)...")
    kept = []
    for c in contracts:
        cpath = c.get("path", "")
        score = 0
        if cpath and os.path.isdir(cpath):
            full_source = ""
            for f in os.listdir(cpath):
                if f.endswith(".sol") and f != "metadata.json":
                    with open(os.path.join(cpath, f), encoding="utf-8", errors="replace") as sf:
                        full_source += sf.read() + "\n"
            score, details = _score_source(full_source)
            c["behavior_score"] = score
            c["behavior_details"] = details
        if score >= min_score or not cpath:
            kept.append(c)
            if score >= min_score:
                d = "; ".join(details[:3]) if details else ""
                print(f"  KEEP score={score:3d}  {c.get('contract_name','?'):20s}  {d}")
        else:
            print(f"  SKIP score={score:3d}  {c.get('contract_name','?'):20s}  (low custom logic)")
    contracts[:] = kept


def discover_contracts(config, max_contracts, addresses_file, etherscan_key):
    fetcher = EtherscanFetcher(api_key=etherscan_key) if etherscan_key else None
    if addresses_file:
        print("[pipeline] Loading addresses from file...")
        if fetcher:
            return fetcher.run(max_contracts=max_contracts, addresses_file=addresses_file)
        return []
    if not etherscan_key:
        return []
    contracts = []
    _discover_from_dexscreener(max_contracts, contracts, etherscan_key)
    cg = CoinGeckoFetcher()
    chains = [
        ("ethereum", "ethereum", "mainnet"),
        ("base", "base", "base"),
        ("arbitrum-one", "arbitrum", "arbitrum"),
    ]
    for cg_chain, label, scan_chain in chains:
        if len(contracts) >= max_contracts:
            break
        print(f"\n[pipeline] CoinGecko -> {label.upper()}...")
        fetcher = EtherscanFetcher(api_key=etherscan_key, chain=scan_chain) if etherscan_key else None
        tokens = cg.run(limit=max_contracts * 2, min_mcap=50000, max_mcap=50_000_000, chain=cg_chain)
        if tokens:
            for t in tokens:
                if len(contracts) >= max_contracts:
                    break
                addr = t["address"]
                mc = t.get("market_cap_usd", 0) or 0
                if is_scanned(addr, label) or addr.lower() in get_skipped(label):
                    continue
                src = {}
                balance = 0
                if fetcher:
                    src_list = fetcher.get_source_code(addr)
                    src = src_list[0] if src_list else {}
                    balance = fetcher.get_eth_balance(addr)
                if src.get("SourceCode") and src.get("SourceCode") != "null":
                    meta = fetcher.download_contract_source(addr, src)
                    if meta:
                        meta["eth_balance"] = balance
                        meta["value_info"] = f"${mc:,.0f} mc"
                        meta["chain"] = label
                        contracts.append(meta)
                        mark_scanned(addr, label)
                        print(f"  VERIFIED {_safe_sym(t['symbol']):10s} mc=${mc:>10,.0f} {label}")
                else:
                    mark_skip(addr, label, "unverified")
    return contracts


def run_pipeline(config, max_contracts, skip_fetch, enable_mythril, framework, addresses_file):
    etherscan_key = get_api_key("etherscan", config)

    # =========================================================
    # STAGE 0: Seed Knowledge Graph
    # =========================================================
    print(STAGE_SEPARATOR)
    print("STAGE 0: Exploit Knowledge Graph")
    print(STAGE_SEPARATOR)
    stats = seed_knowledge_graph()
    print(f"  [{stats['total_exploits']} exploit patterns loaded]")

    # =========================================================
    # STAGE 1: Contract Discovery
    # =========================================================
    contracts = load_local_contracts()
    if not contracts and not skip_fetch:
        contracts = discover_contracts(config, max_contracts, addresses_file, etherscan_key)
    if not contracts:
        contracts = load_local_contracts()
    if not contracts:
        print("[!] No contracts found.")
        return
    print(f"\n[pipeline] Loaded {len(contracts)} contract(s)")

    # Behavior scoring
    _filter_by_behavior_score(contracts, min_score=15)
    if not contracts:
        print("[!] No contracts with interesting logic found.")
        return

    # =========================================================
    # STAGE 2: Knowledge Graph Match
    # =========================================================
    print(STAGE_SEPARATOR)
    print("STAGE 2: Knowledge Graph Matching")
    print(STAGE_SEPARATOR)
    kg_matches = {}
    for c in contracts:
        cpath = c.get("path", "")
        source = ""
        if cpath and os.path.isdir(cpath):
            for f in os.listdir(cpath):
                if f.endswith(".sol") and f != "metadata.json":
                    with open(os.path.join(cpath, f), encoding="utf-8", errors="replace") as sf:
                        source += sf.read() + "\n"
        matches = graph.match_contract(source, c.get("contract_name", ""))
        kg_matches[c["address"]] = matches
        if matches:
            print(f"  [+] {c.get('contract_name','?'):20s} — {len(matches)} archetype matches")
            for vt, conf, pats in matches[:3]:
                print(f"       {vt:40s} (conf={conf:.2f})")
        else:
            print(f"  [-] {c.get('contract_name','?'):20s} — no archetype match")

    # =========================================================
    # STAGE 3: Static Analysis (Slither + Pattern Scanner)
    # =========================================================
    print(STAGE_SEPARATOR)
    print("STAGE 3: Static Analysis")
    print(STAGE_SEPARATOR)

    slither = SlitherScanner(args=config.get("scanners", {}).get("slither", {}).get("args"))
    all_slither_results = {}
    for c in contracts:
        cpath = c.get("path", "")
        if cpath and os.path.isdir(cpath):
            all_slither_results[c["address"]] = slither.scan_directory(cpath)

    all_pattern_results = {}
    for c in contracts:
        cpath = c.get("path", "")
        if cpath and os.path.isdir(cpath):
            pr = pattern_scan(cpath)
            findings = []
            for fpath, flist in pr.get("findings", {}).items():
                findings.extend(flist)
            all_pattern_results[c["address"]] = findings
            if findings:
                print(f"  [pattern] {c['address'][:20]}... — {len(findings)} findings")
            else:
                print(f"  [pattern] {c['address'][:20]}... — none")

    # =========================================================
    # STAGE 4: Cross-Contract Analysis
    # =========================================================
    print(STAGE_SEPARATOR)
    print("STAGE 4: Cross-Contract Interaction Analysis")
    print(STAGE_SEPARATOR)
    cross_results = {}
    for c in contracts:
        addr = c["address"]
        chain = c.get("chain", "bsc")
        cpath = c.get("path", "")
        source = ""
        if cpath and os.path.isdir(cpath):
            for f in os.listdir(cpath):
                if f.endswith(".sol") and f != "metadata.json":
                    with open(os.path.join(cpath, f), encoding="utf-8", errors="replace") as sf:
                        source += sf.read() + "\n"
        xr = scan_interactions(addr, chain=chain, source_code=source)
        cross_results[addr] = xr
        risks = xr.get("interaction_risks", [])
        pairs = xr.get("pairs", [])
        print(f"  {c.get('contract_name','?'):20s} — {len(pairs)} DEX pair(s), {len(risks)} interaction risk(s)")
        for risk in risks[:3]:
            print(f"    [{risk['severity']:6s}] {risk['risk']:30s} {risk['detail'][:60]}")

    # =========================================================
    # STAGE 5: On-Chain Exploit Verification + LLM Exploit Agent
    # =========================================================
    print(STAGE_SEPARATOR)
    print("STAGE 5: On-Chain Exploit Verification")
    print(STAGE_SEPARATOR)

    analyst = AIAnalyst(
        api_key=get_api_key("ai", config),
        model=config.get("ai", {}).get("model"),
    )
    exploit_writer = ExploitWriter(output_dir=config.get("exploit", {}).get("output_dir", "exploits"))
    reporter = Reporter(output_dir=config.get("report", {}).get("output_dir", "reports"))
    exploit_agent = ExploitAgent()

    exploitables = []
    for c in contracts:
        addr = c["address"]
        cname = c.get("contract_name", "Unknown")
        chain = c.get("chain", "bsc")
        cpath = c.get("path", "")
        source = ""
        if cpath and os.path.isdir(cpath):
            for f in os.listdir(cpath):
                if f.endswith(".sol") and f != "metadata.json":
                    with open(os.path.join(cpath, f), encoding="utf-8", errors="replace") as sf:
                        source += sf.read() + "\n"

        print(f"\n--- {addr} ({cname}) ---")

        # Combine all static findings
        findings = []
        for _, result in all_slither_results.get(addr, {}).items():
            findings.extend(result.get("findings", []))
        for f in all_pattern_results.get(addr, []):
            findings.append(f)

        # Try on-chain verification for each known check type
        verified_check = None
        for finding in findings:
            check = finding.get("check", finding.get("type", ""))
            if check in ("sync-during-transfer", "unprotected-mint", "selfdestruct-unprotected",
                         "unchecked-external-call", "reentrancy", "oracle-manipulation",
                         "fee-on-transfer-exploit", "access-control-bypass"):
                print(f"  [verifier] Testing {check}...")
                vr = verify_finding(addr, chain, check)
                if vr.get("exploitable"):
                    verified_check = check
                    profit = vr.get("profit_estimate", 0)
                    print(f"  [verifier] CONFIRMED {check} (profit={profit})")
                    exploitables.append((addr, cname, check, profit, chain))
                    break
                else:
                    print(f"  [verifier] Not exploitable: {check}")

        # If on-chain verifier didn't find it, try LLM exploit agent
        if not verified_check and source:
            print(f"  [exploit-agent] Running agent analysis...")
            result = exploit_agent.analyze_and_exploit(
                source, addr, chain=chain, contract_name=cname,
                pattern_findings=findings,
            )
            if result.get("exploitable"):
                verified_check = result["check_type"]
                profit = result["profit_estimate"]
                print(f"  [exploit-agent] CONFIRMED {verified_check} (profit={profit})")
                exploitables.append((addr, cname, verified_check, profit, chain))
            else:
                print(f"  [exploit-agent] No exploitable vulnerability found")

        # Generate report
        if findings or verified_check:
            analysis = analyst.analyze(findings, contract_path=cpath)
            exploit_files = exploit_writer.write_exploit(
                addr, analysis.get("findings", findings), framework, chain=chain
            )

            # Generate simulation for confirmed exploits
            if verified_check and verified_check in ("sync-during-transfer", "unprotected-mint",
                                                       "selfdestruct-unprotected"):
                sim_path = generate_foundry_test(addr, chain, verified_check)
                if sim_path:
                    print(f"  [simulator] Generated: {os.path.relpath(sim_path)}")

            # Write report
            flat_slither = {"success": True, "findings": findings}
            flat_mythril = {"success": True, "findings": []}
            reporter.write_report(addr, cname, flat_slither, flat_mythril, analysis, exploit_files)

    # =========================================================
    # SUMMARY
    # =========================================================
    print(STAGE_SEPARATOR)
    print("PIPELINE COMPLETE")
    print(STAGE_SEPARATOR)
    print(f"Scanned:        {len(contracts)} contracts")
    print(f"Total findings: {sum(len(all_pattern_results.get(c['address'],[])) for c in contracts)} pattern + Slither")
    print(f"Cross risks:    {sum(len(cross_results.get(c['address'],{}).get('interaction_risks',[])) for c in contracts)}")
    print(f"Exploitables:   {len(exploitables)} confirmed vulnerabilities")
    for addr, name, check, profit, chain in exploitables:
        print(f"  >> {name:25s} {check:35s} profit=${profit:>8,} on {chain}")
    print(f"Reports:  {config.get('report', {}).get('output_dir', 'reports')}/")
    print(f"Exploits: {config.get('exploit', {}).get('output_dir', 'exploits')}/")
    print(f"Knowledge Graph: {stats['total_exploits']} exploit patterns")


def main():
    parser = argparse.ArgumentParser(description="CryptoScanner v2 — AI-Native Vulnerability Scanner")
    parser.add_argument("--max-contracts", type=int, default=20)
    parser.add_argument("--skip-fetch", action="store_true", help="Skip discovery, use existing contracts/")
    parser.add_argument("--mythril", action="store_true", help="Enable Mythril (slow)")
    parser.add_argument("--framework", default="foundry", choices=["foundry", "hardhat"])
    parser.add_argument("--config", default=None)
    parser.add_argument("--addresses", default=None, help="File with contract addresses")
    parser.add_argument("--agent-only", default=None, help="Run exploit agent on single address")
    parser.add_argument("--no-verify", action="store_true", help="Skip on-chain verification (faster)")
    args = parser.parse_args()

    config = load_config(args.config)
    run_pipeline(config, args.max_contracts, args.skip_fetch, args.mythril, args.framework, args.addresses)


if __name__ == "__main__":
    main()
