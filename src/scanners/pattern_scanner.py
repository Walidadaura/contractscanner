import os
import re
import json


def _func_body(lines, func_name):
    """Return lines from `function func_name(` up to its matching closing brace.
    Returns [] for interface stubs (semicolon-terminated)."""
    start = None
    for i, line in enumerate(lines):
        if re.search(rf'\bfunction\s+{re.escape(func_name)}\b', line):
            start = i
            break
    if start is None:
        return []
    # Check if this is an interface stub — scan from declaration to first ; or {
    stub_text = ""
    for j in range(start, min(start+15, len(lines))):
        stub_text += lines[j]
        if ';' in lines[j] and '{' not in lines[j]:
            return []  # interface stub, no body
        if '{' in lines[j]:
            # Found opening brace
            brace_start_idx = j
            break
    else:
        return []  # no brace found in reasonable range
    depth = 0
    for i in range(brace_start_idx, len(lines)):
        for ch in lines[i]:
            if ch == '{':
                depth += 1
            elif ch == '}':
                depth -= 1
                if depth == 0:
                    return lines[start:i+1]
    return lines[start:]


def _all_func_names(lines):
    """Return set of all function names that have real implementations (not interface stubs)."""
    names = set()
    current_kind = None
    depth = 0
    for line in lines:
        stripped = line.strip()
        # Track contract/interface/library declarations
        m = re.search(r'\b(contract|interface|library)\s+(\w+)', stripped)
        if m and '{' in stripped:
            current_kind = m.group(1)
            depth = stripped.count('{')
            continue
        elif m:
            current_kind = m.group(1)
            depth = 0
            continue
        if not current_kind:
            continue
        depth += stripped.count('{') - stripped.count('}')
        if depth <= 0:
            current_kind = None
            depth = 0
            continue
        # Skip interface internal declarations
        if current_kind == 'interface':
            continue
        fn = re.search(r'\bfunction\s+(\w+)\b', stripped)
        if fn:
            names.add(fn.group(1))
    return names


def _func_contains_call_to(lines, func_body, target_funcs):
    """Check if func_body calls any of target_funcs directly."""
    text = '\n'.join(func_body)
    for tf in target_funcs:
        if re.search(rf'\b{re.escape(tf)}\s*\(', text):
            return True
    return False


def _find_related_funcs(lines, roots, depth=3):
    """Find all function names reachable from roots by following calls."""
    all_funcs = _all_func_names(lines)
    related = set(roots)
    prev = set(roots)
    for _ in range(depth):
        new = set()
        for fn in prev:
            body = _func_body(lines, fn)
            if not body:
                continue
            text = '\n'.join(body)
            for candidate in all_funcs:
                if candidate in related or candidate in roots:
                    continue
                if re.search(rf'\b{re.escape(candidate)}\s*\(', text):
                    new.add(candidate)
        if not new:
            break
        related.update(new)
        prev = new
    return related


def _func_has_modifier(lines, func_name, modifier_keywords):
    """Check if a function declaration line contains any modifier keyword."""
    for i, line in enumerate(lines):
        if re.search(rf'\bfunction\s+{re.escape(func_name)}\b', line):
            # Check this line and the next for modifiers
            combined = line
            for j in range(i+1, min(i+10, len(lines))):
                # Stop at opening brace
                if '{' in combined:
                    break
                combined += lines[j]
            for kw in modifier_keywords:
                if re.search(rf'\b{re.escape(kw)}\b', combined):
                    return True
            return False
    return False


def _function_is_public_external(lines, func_name):
    """Check if a function is public or external (not internal/private)."""
    for i, line in enumerate(lines):
        if re.search(rf'\bfunction\s+{re.escape(func_name)}\b', line):
            combined = line
            for j in range(i+1, min(i+8, len(lines))):
                if '{' in combined:
                    break
                combined += lines[j]
            if re.search(r'\b(internal|private)\b', combined):
                return False
            return True
    return False


def _func_calls_sync(lines, func_name):
    """Check if a function directly calls .sync()."""
    body = _func_body(lines, func_name)
    if not body:
        return False, None
    for line in body:
        if '.sync(' in line or '.sync (' in line:
            return True, line.strip()
    return False, None


def _source_contains(text, keywords):
    """Check if source text contains any of the keywords."""
    for kw in keywords:
        if kw in text:
            return True
    return False


def scan_source(source_text, contract_name="Unknown"):
    lines = source_text.split('\n')
    findings = []
    source_lower = source_text.lower()

    # --- Pattern 1: sync-during-transfer (improved with call chain) ---
    roots = ["_update", "_transfer"]
    related = _find_related_funcs(lines, roots, depth=3)
    for fn in related:
        has_sync, evidence = _func_calls_sync(lines, fn)
        if has_sync:
            # Determine if root or indirect
            is_root = fn in roots
            findings.append({
                "tool": "pattern-scanner",
                "check": "sync-during-transfer",
                "severity": "High",
                "title": "sync() called during token transfer — possible burn-before-sync price manipulation",
                "description": f"The contract calls .sync() in {'_update/_transfer' if is_root else fn+'() (called from _update/_transfer)'}. "
                              "This allows manipulating the pool's internal reserve mid-transaction.",
                "impact": "An attacker can artificially inflate token price within a single transaction "
                         "by burning tokens from the pair before sync(), then extracting excess DEX liquidity.",
                "confidence": "Medium" if is_root else "Low",
                "contract": contract_name,
                "evidence": evidence,
            })
            break

    # --- Pattern 2: unchecked-flashloan-callback ---
    for i, line in enumerate(lines):
        m = re.search(r'\bfunction\s+(pancakeCall|uniswapV2Call)\b', line)
        if m:
            fn_name = m.group(1)
            body = _func_body(lines, fn_name)
            has_sender_check = any('msg.sender' in l for l in body) if body else False
            has_balance_check = any('balance' in l.lower() for l in body) if body else False
            findings.append({
                "tool": "pattern-scanner",
                "check": "unchecked-flashloan-callback",
                "severity": "High" if not has_sender_check else "Medium" if not has_balance_check else "Info",
                "title": "Flash loan callback" + (" (sender validated)" if has_sender_check else " — sender not validated"),
                "description": f"Contract implements {fn_name}(). "
                              + ("msg.sender is validated." if has_sender_check else "msg.sender not validated! ")
                              + (" Balance checks present." if has_balance_check else " No balance checks."),
                "impact": "Unvalidated flash loan callbacks can be exploited to manipulate pool state.",
                "confidence": "High" if not has_sender_check else "Medium",
                "contract": contract_name,
                "evidence": line.strip(),
            })

    # --- Pattern 3: pair-sync-in-business-logic (not in _update/_transfer or called funcs) ---
    sync_in_roots = _find_related_funcs(lines, roots, depth=3)
    for i, line in enumerate(lines):
        if not re.search(r'\.sync\s*\(\s*\)', line):
            continue
        # Check if this sync is in any of the root-related functions
        in_related = False
        for rf in sync_in_roots:
            body = _func_body(lines, rf)
            if body and i >= lines.index(body[0]) if body else False:
                in_related = True
                break
        if not in_related:
            findings.append({
                "tool": "pattern-scanner",
                "check": "pair-sync-in-business-logic",
                "severity": "Medium",
                "title": "UniswapV2Pair.sync() called outside standard operations",
                "description": "sync() is called in a function not related to _update/_transfer.",
                "impact": "Potential price manipulation if sync() is called at attacker-controlled times.",
                "confidence": "Medium",
                "contract": contract_name,
                "evidence": line.strip(),
            })

    # --- Pattern 4: fee-on-transfer ---
    for root in roots:
        body = _func_body(lines, root)
        if body:
            has_tax = any('tax' in l.lower() for l in body)
            has_fee = any(re.search(r'fe+', l.lower()) for l in body)
            if has_tax or has_fee:
                findings.append({
                    "tool": "pattern-scanner",
                    "check": "fee-on-transfer",
                    "severity": "Low",
                    "title": "Transfer fee mechanism detected",
                    "description": f"Fee/tax logic found in {root}(). Review reserve management.",
                    "impact": "Improper sync handling in fee-on-transfer tokens can lead to price manipulation.",
                    "confidence": "Low",
                    "contract": contract_name,
                    "evidence": f"fee/tax in {root}()",
                })
                break

    # --- Pattern 5: unprotected-set-pair ---
    for fn_prefix in ['setPair', 'setRouter', 'setSwapAddress', 'setPairAddress',
                       'setUniswapRouter', 'updateRouter', 'updatePair']:
        for fn in _all_func_names(lines):
            if not fn.lower().startswith(fn_prefix.lower()):
                continue
            has_owner = _func_has_modifier(lines, fn, ['onlyOwner', 'onlyowner', 'only_admin', 'onlyAdmin', 'auth'])
            is_pub = _function_is_public_external(lines, fn)
            if is_pub and not has_owner:
                findings.append({
                    "tool": "pattern-scanner",
                    "check": "unprotected-set-pair",
                    "severity": "High",
                    "title": f"{fn}() is public without access control",
                    "description": f"{fn}() can be called by anyone. An attacker can redirect swaps to a malicious pair contract, draining user approvals.",
                    "impact": "Anyone can change the pair/router address, redirecting trades through attacker-controlled contracts.",
                    "confidence": "High",
                    "contract": contract_name,
                    "evidence": f"{fn}() public, no onlyOwner",
                })

    # --- Pattern 6: unprotected-mint ---
    for fn in _all_func_names(lines):
        fnl = fn.lower()
        if fnl not in ('mint', 'mintto', 'batchmint'):
            continue
        if fnl.startswith('_'):
            continue
        # Skip if body is empty (interface stub)
        body = _func_body(lines, fn)
        if not body or not any('{' in l for l in body):
            continue
        has_owner = _func_has_modifier(lines, fn, ['onlyOwner', 'onlyowner', 'only_admin', 'onlyAdmin', 'auth'])
        is_pub = _function_is_public_external(lines, fn)
        if is_pub and not has_owner:
            findings.append({
                "tool": "pattern-scanner",
                "check": "unprotected-mint",
                "severity": "Critical",
                "title": f"{fn}() is public without access control",
                "description": f"{fn}() can be called by anyone, allowing arbitrary token minting and infinite supply.",
                "impact": "Anyone can mint unlimited tokens, destroying token value and draining liquidity pools.",
                "confidence": "High",
                "contract": contract_name,
                "evidence": f"{fn}() public, no onlyOwner",
            })

    # --- Pattern 7: uninitialized-proxy ---
    for i, line in enumerate(lines):
        m = re.search(r'\bfunction\s+(initialize|init)\b', line)
        if not m:
            continue
        fn_name = m.group(1)
        # Skip interface stubs
        body = _func_body(lines, fn_name)
        if not body or not any('{' in l for l in body):
            continue
        has_initializer = False
        if body:
            bl = '\n'.join(body).lower()
            if re.search(r'(initializer|initialized|_initialized|init\s*=\s*true|require\s*\(.*init)', bl):
                has_initializer = True
        is_pub = _function_is_public_external(lines, fn_name)
        if is_pub and not has_initializer:
            findings.append({
                "tool": "pattern-scanner",
                "check": "uninitialized-proxy",
                "severity": "Critical",
                "title": f"{fn_name}() is public without reinitialization guard",
                "description": "Anyone can call initialize() to reset proxy state, including owner, potentially hijacking the contract.",
                "impact": "Proxy can be re-initialized by an attacker, granting them ownership and full control.",
                "confidence": "High",
                "contract": contract_name,
                "evidence": f"{fn_name}() — no initializer modifier found",
            })

    # --- Pattern 8: selfdestruct-unprotected ---
    if 'selfdestruct' in source_lower or 'suicide' in source_lower:
        # Only flag selfdestruct in the MAIN contract (not helper/deposit contracts)
        main_contract = contract_name.replace('.sol', '')
        for i, line in enumerate(lines):
            if 'selfdestruct' not in line.lower() and 'suicide' not in line.lower():
                continue
            # Find containing function
            fn_name = None
            for j in range(i, max(i-50, 0), -1):
                m = re.search(r'\bfunction\s+(\w+)\b', lines[j])
                if m:
                    fn_name = m.group(1)
                    break
            # Find containing contract name
            containing_contract = None
            for j in range(i, max(i-200, 0), -1):
                m = re.search(r'contract\s+(\w+)', lines[j])
                if m:
                    containing_contract = m.group(1)
                    break
            # Skip if selfdestruct is in a helper contract (not the main one)
            if containing_contract and containing_contract != main_contract:
                continue
            if fn_name and not _func_has_modifier(lines, fn_name, ['onlyOwner', 'onlyowner', 'only_admin', 'onlyAdmin', 'auth']):
                findings.append({
                    "tool": "pattern-scanner",
                    "check": "selfdestruct-unprotected",
                    "severity": "Critical",
                    "title": f"selfdestruct in {fn_name}() without access control",
                    "description": "Anyone can call selfdestruct, destroying the contract and sending its ETH balance to an arbitrary address.",
                    "impact": "Contract can be killed by anyone, losing all ETH.",
                    "confidence": "High",
                    "contract": contract_name,
                    "evidence": line.strip(),
                })

    # --- Pattern 9: incorrect-fee-basis ---
    for line in lines:
        # Look for fee > 100% (10000 basis points)
        m = re.search(r'(\d+)\s*/\s*10000', line)
        if m:
            num = int(m.group(1))
            if num > 10000:
                findings.append({
                    "tool": "pattern-scanner",
                    "check": "incorrect-fee-basis",
                    "severity": "High",
                    "title": "Fee basis points exceed 10000 (100%)",
                    "description": f"Fee calculation uses {num}/10000 which exceeds 100%. This can cause overflow or incorrect fee logic.",
                    "impact": "Transfers may revert due to fee > amount, or fees can be exploited to drain tokens.",
                    "confidence": "High",
                    "contract": contract_name,
                    "evidence": line.strip(),
                })

    # --- Pattern 10: reentrancy-via-token-hook ---
    for hook in ['tokensReceived', 'tokensToSend', 'beforeTokenTransfer', 'afterTokenTransfer']:
        if any(hook in l for l in lines):
            # Check if there's an ERC777 or ERC1155 import
            has_erc777 = _source_contains(source_lower, ['erc777', 'erc1155', 'erc1820'])
            findings.append({
                "tool": "pattern-scanner",
                "check": "reentrancy-via-token-hook",
                "severity": "Medium",
                "title": f"{hook}() detected — possible reentrancy via token hooks",
                "description": f"Contract implements {hook}(). Token hooks can be re-entered during transfer, enabling reentrancy attacks if state changes after calling _transfer.",
                "impact": "An attacker can re-enter the contract during a token transfer via the hook, exploiting race conditions.",
                "confidence": "Low" if not has_erc777 else "Medium",
                "contract": contract_name,
                "evidence": f"{hook} detected",
            })

    # --- Pattern 11: controlled-proxy-upgrade ---
    for fn_name_list in [['upgradeTo', 'upgrade', 'setImplementation', 'setLogic',
                           'updateImplementation', 'changeImplementation']]:
        for fn in _all_func_names(lines):
            fnl = fn.lower()
            if fnl not in [x.lower() for x in fn_name_list]:
                continue
            has_owner = _func_has_modifier(lines, fn, ['onlyOwner', 'onlyowner', 'only_admin', 'onlyAdmin', 'auth'])
            is_pub = _function_is_public_external(lines, fn)
            if is_pub and not has_owner:
                findings.append({
                    "tool": "pattern-scanner",
                    "check": "controlled-proxy-upgrade",
                    "severity": "Critical",
                    "title": f"{fn}() is public without access control",
                    "description": "Anyone can change the implementation address, redirecting all calls to arbitrary code in the proxy's storage context.",
                    "impact": "Full contract hijack: attacker deploys malicious implementation, calls upgradeTo, then drains all funds via delegatecall.",
                    "confidence": "High",
                    "contract": contract_name,
                    "evidence": f"{fn}() public, no onlyOwner",
                })

    # --- Pattern 12: unchecked-external-call ---
    if 'call{' in source_text or '.call(' in source_text or '.delegatecall(' in source_text:
        for i, line in enumerate(lines):
            if not re.search(r'\.(call|delegatecall)\s*\{', line) and not re.search(r'\.(call|delegatecall)\s*\(', line):
                continue
            # Skip calls in helper contracts (Handler, Helper, Deposit, Proxy, etc.)
            containing_contract = None
            for j in range(i, max(i-200, 0), -1):
                m = re.search(r'contract\s+(\w+)', lines[j])
                if m:
                    containing_contract = m.group(1)
                    break
            if containing_contract and re.search(
                r'(Handler|Helper|Deposit|Proxy|Lib|Utils|Distributor)',
                containing_contract
            ):
                continue
            # Check next few lines for common return-value check patterns
            context = '\n'.join(lines[i:i+5]).lower()
            has_return_check = bool(re.search(
                r'(require\s*\(\s*success|require\s*\(\s*ok\b|if\s*\(\s*!?\s*success|if\s*\(\s*!?\s*ok\b)',
                context
            ))
            if not has_return_check:
                findings.append({
                    "tool": "pattern-scanner",
                    "check": "unchecked-external-call",
                    "severity": "High",
                    "title": "External call return value not checked",
                    "description": "call()/delegatecall() return value is not checked. Failed calls are silently ignored.",
                    "impact": "Silent failure can corrupt contract state and enable double-spend attacks.",
                    "confidence": "Medium",
                    "contract": contract_name,
                    "evidence": line.strip(),
                })

    # Deduplicate by check type
    seen = set()
    deduped = []
    for f in findings:
        key = (f["check"], f.get("evidence", ""))
        if key not in seen:
            seen.add(key)
            deduped.append(f)
    return deduped


LIBRARY_DIRS = {"@openzeppelin", "solmate", "forge-std", "node_modules", "@uniswap", "solady"}

def _is_library_path(fpath):
    parts = fpath.replace("\\", "/").split("/")
    for p in parts:
        if p.lower() in LIBRARY_DIRS:
            return True
    return False


def scan_directory(contract_dir):
    results = {}
    seen_checks = set()
    for root, dirs, files in os.walk(contract_dir):
        for f in files:
            if not f.endswith(".sol"):
                continue
            fpath = os.path.join(root, f)
            if _is_library_path(fpath):
                continue
            try:
                with open(fpath, "r", encoding="utf-8", errors="replace") as fh:
                    source = fh.read()
                findings = scan_source(source, contract_name=f.replace(".sol", ""))
                if findings:
                    # Deduplicate globally by check type across all files in this contract
                    deduped = []
                    for fi in findings:
                        key = fi["check"]
                        if key not in seen_checks:
                            seen_checks.add(key)
                            deduped.append(fi)
                    if deduped:
                        results[fpath] = deduped
            except Exception as e:
                print(f"[pattern-scanner] Error reading {fpath}: {e}")
    return {"success": True, "findings": results}
