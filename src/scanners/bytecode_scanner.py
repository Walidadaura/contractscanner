"""Bytecode-level vulnerability scanner for unverified contracts.

Fetches runtime bytecode via RPC, disassembles to opcodes, and scans for
known vulnerability patterns without needing source code.
"""
import os
import re
import json
import time
import requests
from typing import Optional

RPC_URLS = {
    "bsc": "https://bsc-dataseed1.binance.org",
    "ethereum": "https://eth.llamarpc.com",
    "base": "https://mainnet.base.org",
    "arbitrum": "https://arb1.arbitrum.io/rpc",
}

# Known suspicious function selectors
# Format: selector -> (name, vulnerability_type, severity)
SUSPICIOUS_SELECTORS = {
    # Mint/burn without access control
    "40c10f19": ("mint(address,uint256)", "unprotected-mint", "High"),
    "a0712d68": ("mint(uint256)", "unprotected-mint", "High"),
    "9dc29fac": ("burn(address,uint256)", "unprotected-burn", "Medium"),
    "79cc6790": ("burnFrom(address,uint256)", "unprotected-burn", "Medium"),
    # Selfdestruct / kill
    "41c0e1b5": ("kill()", "selfdestruct-unprotected", "High"),
    "9d118770": ("selfdestruct()", "selfdestruct-unprotected", "High"),
    "0385ae59": ("destroy(address)", "selfdestruct-unprotected", "High"),
    "3fc8cef3": ("destroy()", "selfdestruct-unprotected", "High"),
    "b3feb49d": ("suicide()", "selfdestruct-unprotected", "High"),
    # Ownership / access control
    "f2fde38b": ("transferOwnership(address)", "access-control", "Medium"),
    "715018a6": ("renounceOwnership()", "access-control", "Info"),
    "5e35359e": ("setRouter(address)", "access-control", "Medium"),
    "e6b37e88": ("setPair(address)", "access-control", "Medium"),
    "4f35e4b0": ("setMinter(address)", "access-control", "High"),
    "3f4ba83a": ("unpause()", "access-control", "Medium"),
    "8456cb59": ("pause()", "access-control", "Low"),
    # Swap/pair manipulation
    "a9059cbb": ("transfer(address,uint256)", "standard", "Info"),
    "23b872dd": ("transferFrom(address,address,uint256)", "standard", "Info"),
    "095ea7b3": ("approve(address,uint256)", "standard", "Info"),
    "70a08231": ("balanceOf(address)", "standard", "Info"),
    "18160ddd": ("totalSupply()", "standard", "Info"),
    "313ce567": ("decimals()", "standard", "Info"),
    "06fdde03": ("name()", "standard", "Info"),
    "95d89b41": ("symbol()", "standard", "Info"),
    # Reflection / fee
    "0edb8a77": ("reflect(uint256)", "reflection", "Low"),
    "4549b48f": ("takeFee(address,address,uint256)", "fee", "Low"),
    "cc872b66": ("_update(address,address,uint256)", "core", "Info"),
    # Proxy / upgrade
    "3659cfe6": ("upgradeTo(address)", "proxy-upgrade", "Medium"),
    "f1f7b09f": ("upgradeToAndCall(address,bytes)", "proxy-upgrade", "High"),
    "4f1ef286": ("upgradeToAndCall(address,bytes)", "proxy-upgrade", "High"),
    "8f283970": ("changeAdmin(address)", "proxy-upgrade", "Medium"),
}

# Critical opcodes to detect
OPCODE_NAMES = {
    0x00: "STOP", 0x01: "ADD", 0x02: "MUL", 0x03: "SUB", 0x04: "DIV",
    0x05: "SDIV", 0x06: "MOD", 0x07: "SMOD", 0x08: "ADDMOD", 0x09: "MULMOD",
    0x0a: "EXP", 0x0b: "SIGNEXTEND",
    0x10: "LT", 0x11: "GT", 0x12: "SLT", 0x13: "SGT", 0x14: "EQ",
    0x15: "ISZERO", 0x16: "AND", 0x17: "OR", 0x18: "XOR", 0x19: "NOT",
    0x1a: "BYTE", 0x1b: "SHL", 0x1c: "SHR", 0x1d: "SAR",
    0x20: "SHA3",
    0x31: "BALANCE", 0x32: "ORIGIN", 0x33: "CALLER",
    0x34: "CALLVALUE", 0x35: "CALLDATALOAD", 0x36: "CALLDATASIZE",
    0x37: "CALLDATACOPY", 0x38: "CODESIZE", 0x39: "CODECOPY",
    0x3a: "GASPRICE", 0x3b: "EXTCODESIZE", 0x3c: "EXTCODECOPY",
    0x3d: "RETURNDATASIZE", 0x3e: "RETURNDATACOPY",
    0x40: "BLOCKHASH", 0x41: "COINBASE", 0x42: "TIMESTAMP",
    0x43: "NUMBER", 0x44: "PREVRANDAO", 0x45: "GASLIMIT",
    0x46: "CHAINID", 0x47: "SELFBALANCE", 0x48: "BASEFEE",
    0x50: "POP", 0x51: "MLOAD", 0x52: "MSTORE", 0x53: "MSTORE8",
    0x54: "SLOAD", 0x55: "SSTORE",
    0x56: "JUMP", 0x57: "JUMPI", 0x58: "PC", 0x59: "MSIZE", 0x5a: "GAS",
    0x5b: "JUMPDEST",
    0xf0: "CREATE", 0xf1: "CALL", 0xf2: "CALLCODE",
    0xf3: "RETURN", 0xf4: "DELEGATECALL",
    0xf5: "CREATE2",
    0xfa: "STATICCALL", 0xfb: "REVERT", 0xfc: "INVALID",
    0xfd: "REVERT", 0xfe: "INVALID", 0xff: "SELFDESTRUCT",
}


def fetch_bytecode(address, chain="bsc"):
    """Fetch runtime bytecode via eth_getCode."""
    rpc = RPC_URLS.get(chain)
    if not rpc:
        return None
    try:
        payload = {
            "jsonrpc": "2.0",
            "method": "eth_getCode",
            "params": [address, "latest"],
            "id": 1,
        }
        resp = requests.post(rpc, json=payload, timeout=15)
        data = resp.json()
        code = data.get("result", "")
        if code in ("0x", "0x0"):
            return None
        return code
    except Exception as e:
        return None


def disassemble(bytecode_hex):
    """Disassemble hex bytecode to list of (offset, opcode, operand) tuples."""
    if bytecode_hex.startswith("0x"):
        bytecode_hex = bytecode_hex[2:]
    
    ops = []
    i = 0
    while i < len(bytecode_hex):
        offset = i // 2
        byte_val = int(bytecode_hex[i:i+2], 16)
        i += 2
        
        if 0x60 <= byte_val <= 0x7f:
            # PUSH1-PUSH32
            push_bytes = byte_val - 0x60 + 1
            operand = bytecode_hex[i:i+push_bytes*2]
            i += push_bytes * 2
            ops.append((offset, f"PUSH{push_bytes}", operand))
        else:
            name = OPCODE_NAMES.get(byte_val, f"UNKNOWN(0x{byte_val:02x})")
            ops.append((offset, name, None))
    
    return ops


def extract_selectors(ops):
    """Extract all 4-byte function selectors from the bytecode.
    
    Look for PUSH4 (0x63) patterns that are likely function selectors
    in the dispatcher.
    """
    selectors = {}
    for i, (offset, op, operand) in enumerate(ops):
        if op == "PUSH4" and operand and len(operand) == 8:
            selector = operand.lower()
            if selector in SUSPICIOUS_SELECTORS:
                name, vuln_type, sev = SUSPICIOUS_SELECTORS[selector]
                selectors[selector] = {
                    "name": name,
                    "type": vuln_type,
                    "severity": sev,
                    "offset": offset,
                }
    return selectors


def find_opcode_sequences(ops):
    """Find specific opcode sequences that indicate vulnerabilities."""
    findings = []
    
    # Find SELFDESTRUCT opcode
    for offset, op, operand in ops:
        if op == "SELFDESTRUCT":
            findings.append({
                "check": "selfdestruct-in-bytecode",
                "severity": "High",
                "title": "SELFDESTRUCT opcode present in runtime bytecode",
                "description": "Contract contains SELFDESTRUCT (0xFF) opcode. If callable by anyone, "
                              "this allows destroying the contract and stealing funds.",
                "offset": offset,
            })
    
    # Find DELEGATECALL
    for offset, op, operand in ops:
        if op == "DELEGATECALL":
            findings.append({
                "check": "delegatecall-in-bytecode",
                "severity": "High",
                "title": "DELEGATECALL opcode present",
                "description": "Contract uses delegatecall. If target address is user-controlled, "
                              "this can lead to arbitrary code execution.",
                "offset": offset,
            })
    
    # Count CALL occurrences
    call_count = sum(1 for _, op, _ in ops if op == "CALL")
    if call_count > 5:
        findings.append({
            "check": "high-call-count",
            "severity": "Info",
            "title": f"High external call count ({call_count} CALLs)",
            "description": "Contract makes many external calls, increasing reentrancy risk.",
            "offset": 0,
        })
    
    # Quick SSTORE-after-CALL check (potential reentrancy)
    # Look for SSTORE near a CALL (within 10 opcodes)
    for i in range(len(ops) - 1):
        if ops[i][1] == "CALL":
            for j in range(i + 1, min(i + 15, len(ops))):
                if ops[j][1] == "SSTORE":
                    findings.append({
                        "check": "potential-reentrancy",
                        "severity": "Medium",
                        "title": "SSTORE after CALL - potential reentrancy",
                        "description": "State change (SSTORE) after external call (CALL). "
                                      "Violates checks-effects-interactions pattern.",
                        "offset": ops[j][0],
                    })
                    break
    
    # Check for ORIGIN vs CALLER (tx.origin misuse)
    has_origin = any(op == "ORIGIN" for _, op, _ in ops)
    if has_origin:
        findings.append({
            "check": "tx-origin-usage",
            "severity": "Medium",
            "title": "ORIGIN opcode used (tx.origin)",
            "description": "Contract uses tx.origin for authorization. This is vulnerable to "
                          "phishing attacks where a legitimate contract calls the target.",
            "offset": 0,
        })
    
    # Check for GAS opcode (potential gas griefing)
    has_gas = any(op == "GAS" for _, op, _ in ops)
    if has_gas and call_count > 2:
        findings.append({
            "check": "gas-usage-in-loops",
            "severity": "Info",
            "title": "GAS opcode with multiple CALLs - potential gas griefing",
            "description": "Contract checks gas remaining while making external calls. "
                          "Could indicate gas griefing vulnerability.",
            "offset": 0,
        })
    
    return findings


def scan_bytecode(address, chain="bsc", bytecode=None):
    """Full bytecode scan for a contract. Returns findings.
    If bytecode is provided (hex string), skips the RPC fetch."""
    if bytecode is None:
        bytecode = fetch_bytecode(address, chain)
    if not bytecode:
        return None
    
    ops = disassemble(bytecode)
    
    findings = []
    
    # 1. Check for suspicious function selectors
    selectors = extract_selectors(ops)
    vuln_selectors = {s: info for s, info in selectors.items()
                      if info["type"] not in ("standard", "core", "Info")}
    
    if vuln_selectors:
        for sel, info in vuln_selectors.items():
            findings.append({
                "check": f"selector-{info['type']}",
                "severity": info["severity"],
                "title": f"Function: {info['name']}",
                "description": f"Contract has function signature {info['name']} (0x{sel}). "
                             f"May be vulnerable to {info['type'].replace('-', ' ')}.",
                "offset": info["offset"],
                "confidence": "High" if info["severity"] == "High" else "Medium",
            })
    
    # 2. Check opcode-level patterns
    op_findings = find_opcode_sequences(ops)
    findings.extend(op_findings)
    
    # 3. Contract metadata
    metadata = {
        "bytecode_length": len(bytecode) // 2 - 1,  # bytes (minus 0x)
        "num_opcodes": len(ops),
        "num_selectors": len(selectors),
        "num_findings": len(findings),
        "has_selfdestruct": any(f["check"] == "selfdestruct-in-bytecode" for f in findings),
        "has_delegatecall": any(f["check"] == "delegatecall-in-bytecode" for f in findings),
        "has_suspicious_selectors": bool(vuln_selectors),
    }
    
    return {
        "success": True,
        "address": address,
        "chain": chain,
        "findings": findings,
        "metadata": metadata,
    }


def quick_check(address, chain="bsc"):
    """Quick check: returns True if contract has high-risk bytecode patterns."""
    result = scan_bytecode(address, chain)
    if not result:
        return None
    
    high_risk = [f for f in result["findings"] if f.get("severity") == "High"]
    medium_risk = [f for f in result["findings"] if f.get("severity") == "Medium"]
    
    return {
        "address": address,
        "high_risk": len(high_risk),
        "medium_risk": len(medium_risk),
        "findings": result["findings"],
        "metadata": result["metadata"],
    }


if __name__ == "__main__":
    import sys
    addr = sys.argv[1] if len(sys.argv) > 1 else "0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c"
    result = scan_bytecode(addr)
    if result:
        print(f"Bytecode: {result['metadata']['bytecode_length']} bytes, {result['metadata']['num_opcodes']} opcodes")
        print(f"Selectors found: {result['metadata']['num_selectors']}")
        print(f"Findings: {len(result['findings'])}")
        for f in result['findings']:
            print(f"  [{f['severity']:6s}] {f['check'][:30]:30s} {f['title'][:60]}")
    else:
        print("Failed to fetch bytecode")
