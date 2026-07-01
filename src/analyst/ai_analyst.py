import json

# Only these checks represent real, potentially exploitable vulnerabilities
EXPLOITABLE_CHECKS = {
    "reentrancy-eth", "reentrancy", "reentrancy-unlimited-gas",
    "reentrancy-benign", "reentrancy-events",
    "controlled-delegatecall", "controlled-interface",
    "delegatecall-to-tx-origin",
    "tx-origin",
    "arbitrary-send", "arbitrary-send-erc20", "arbitrary-send-erc20-permit",
    "unchecked-lowlevel", "unchecked-send", "low-level-calls",
    "incorrect-unary", "incorrect-modifier",
    "write-after-write", "variable-scope",
    "uninitialized-state", "uninitialized-local", "uninitialized-storage",
    "unused-return", "unchecked-return",
    "shadowing-state", "shadowing-abstract",
    "selfdestruct", "suicidal",
    "incorrect-equality",
    "locked-ether",
    "controlled-array-length",
    "weak-prng",
    "calls-loop",
    "dangerous-strict-equality",
    # Pattern scanner checks
    "sync-during-transfer",
    "unchecked-flashloan-callback",
    "pair-sync-in-business-logic",
    "fee-on-transfer",
}

SEVERITY_MAP = {
    "reentrancy-eth": {"severity": "Critical", "exploitability": "Easy", "gas": 60000},
    "reentrancy": {"severity": "Critical", "exploitability": "Easy", "gas": 60000},
    "reentrancy-unlimited-gas": {"severity": "Critical", "exploitability": "Easy", "gas": 80000},
    "controlled-delegatecall": {"severity": "Critical", "exploitability": "Easy", "gas": 50000},
    "controlled-interface": {"severity": "Critical", "exploitability": "Easy", "gas": 50000},
    "delegatecall-to-tx-origin": {"severity": "Critical", "exploitability": "Easy", "gas": 50000},
    "tx-origin": {"severity": "High", "exploitability": "Moderate", "gas": 30000},
    "arbitrary-send": {"severity": "High", "exploitability": "Moderate", "gas": 40000},
    "arbitrary-send-erc20": {"severity": "High", "exploitability": "Moderate", "gas": 40000},
    "unchecked-lowlevel": {"severity": "High", "exploitability": "Easy", "gas": 30000},
    "low-level-calls": {"severity": "High", "exploitability": "Easy", "gas": 30000},
    "unchecked-send": {"severity": "High", "exploitability": "Easy", "gas": 25000},
    "uninitialized-state": {"severity": "High", "exploitability": "Moderate", "gas": 30000},
    "unused-return": {"severity": "High", "exploitability": "Moderate", "gas": 25000},
    "unchecked-return": {"severity": "High", "exploitability": "Moderate", "gas": 25000},
    "selfdestruct": {"severity": "Critical", "exploitability": "Easy", "gas": 30000},
    "suicidal": {"severity": "Critical", "exploitability": "Easy", "gas": 30000},
    "locked-ether": {"severity": "Medium", "exploitability": "Moderate", "gas": 30000},
    "shadowing-state": {"severity": "Medium", "exploitability": "Hard", "gas": 20000},
    "incorrect-equality": {"severity": "Medium", "exploitability": "Hard", "gas": 30000},
    "calls-loop": {"severity": "Medium", "exploitability": "Moderate", "gas": 50000},
    "dangerous-strict-equality": {"severity": "Medium", "exploitability": "Hard", "gas": 30000},
    "weak-prng": {"severity": "Medium", "exploitability": "Hard", "gas": 30000},
    # Pattern scanner checks
    "sync-during-transfer": {"severity": "Critical", "exploitability": "Easy", "gas": 800000},
    "unchecked-flashloan-callback": {"severity": "Critical", "exploitability": "Easy", "gas": 500000},
    "pair-sync-in-business-logic": {"severity": "High", "exploitability": "Moderate", "gas": 300000},
    "fee-on-transfer": {"severity": "Low", "exploitability": "Hard", "gas": 100000},
}

VULN_EXPLANATIONS = {
    "reentrancy-eth": {
        "explanation": "ETH sent via low-level call BEFORE balance update. Recipient can call back into withdraw() recursively, draining the contract.",
        "attack": "1. Deploy attacker contract with receive() fallback\n2. Deposit ETH to victim\n3. Call withdraw() — receive() fires before balance update\n4. In receive(), call withdraw() again — balance check still passes\n5. Repeat until drained",
    },
    "reentrancy": {
        "explanation": "External call before state update allows reentrancy. Attacker can recursively call back into the function to drain funds or manipulate state.",
        "attack": "Same pattern as reentrancy-eth: use a fallback function that re-enters the vulnerable function before the first invocation completes.",
    },
    "controlled-delegatecall": {
        "explanation": "Delegatecall to a user-controllable address. An attacker can set the target to malicious code that executes in the victim's storage context, gaining full control of all state variables and funds.",
        "attack": "1. Deploy malicious implementation with a selfdestruct\n2. Call upgradeTo() with malicious address\n3. Trigger delegatecall — malicious code runs in proxy storage\n4. All ETH sent to attacker",
    },
    "tx-origin": {
        "explanation": "Uses tx.origin for authorization instead of msg.sender. Any contract called by the owner will pass the tx.origin check, enabling phishing attacks.",
        "attack": "1. Deploy phishing contract\n2. Trick owner into calling the phishing contract\n3. Phishing contract calls victim — tx.origin = owner, check passes\n4. Funds stolen",
    },
    "arbitrary-send": {
        "explanation": "Allows sending ETH/tokens to any address without restrictions. Can drain the contract if combined with other issues or if the function is public with no access control.",
        "attack": "Call the function with attacker address as recipient parameter.",
    },
    "low-level-calls": {
        "explanation": "Raw call() without checking return value. If the call fails, execution continues as if it succeeded, leading to incorrect state and potential double-spending.",
        "attack": "1. Call function with recipient that rejects ETH\n2. call() returns false but execution continues\n3. State updated as if transfer succeeded\n4. Can withdraw same amount again",
    },
    "unchecked-lowlevel": {
        "explanation": "Low-level call return value not checked. Failed calls are silently ignored, causing the contract to operate with incorrect state.",
        "attack": "Same as low-level-calls: supply a reverting recipient to cause silent failure.",
    },
    "selfdestruct": {
        "explanation": "Contract can be selfdestructed, sending all ETH to a target address. If accessible to unauthorized users, an attacker can drain all funds and kill the contract.",
        "attack": "Call the function that triggers selfdestruct with attacker's address as recipient.",
    },
    "suicidal": {
        "explanation": "Anyone can call selfdestruct on this contract, permanently destroying it and sending its ETH balance to an arbitrary address.",
        "attack": "Call the publicly accessible selfdestruct function.",
    },
    "uninitialized-state": {
        "explanation": "State variable not initialized. Can be exploited by an attacker to set it to a controlled value, potentially hijacking the contract.",
        "attack": "Initialize the variable to a controlled value before legitimate initialization occurs.",
    },
    "unused-return": {
        "explanation": "Return value of an external call is ignored. If the call fails, the contract doesn't detect it and proceeds with incorrect state.",
        "attack": "Supply inputs that cause the external call to fail — the contract won't revert and will continue with inconsistent state.",
    },
    "locked-ether": {
        "explanation": "Contract can receive ETH but has no withdrawal function. ETH sent to the contract is permanently locked.",
        "attack": "No exploit path — funds are simply stuck.",
    },
    "shadowing-state": {
        "explanation": "Local variable shadows a state variable, causing confusion between the two. Can lead to incorrect state modifications if developers mistake one for the other.",
        "attack": "Craft input that causes the shadowing variable to diverge from intended state.",
    },
    "calls-loop": {
        "explanation": "External calls inside a loop. If one call reverts, the entire transaction reverts. Also enables reentrancy across multiple iterations.",
        "attack": "Make one iteration's external call revert to block the entire function, or re-enter during one of the iterations.",
    },
    "dangerous-strict-equality": {
        "explanation": "Uses strict equality (==) with balances or exchange rates that can be manipulated. An attacker can cause the check to pass at an inopportune time.",
        "attack": "Manipulate the compared value (e.g., token balance or rate) to force the equality check to pass when it shouldn't.",
    },
    "weak-prng": {
        "explanation": "Uses predictable values like block.timestamp or blockhash for randomness. An attacker can predict or manipulate the outcome.",
        "attack": "Mine blocks until the desired random outcome occurs, then execute the transaction.",
    },
    # Pattern scanner explanations
    "sync-during-transfer": {
        "explanation": "Token calls sync() on the AMM pair INSIDE _update()/_transfer(), after burning tokens from the pair but before the actual transfer completes. This sets the pair's reserve to an artificially low value mid-transaction. When PancakeSwap's router calculates the output amount, it uses these manipulated reserves, allowing the attacker to drain virtually all paired tokens (e.g. USDT) from the pool.",
        "attack": "1. Flash loan a large amount of paired token\n2. Buy the vulnerable token through the AMM pair\n3. Sell the vulnerable token back to the pair -- triggers burn+sync in _update()\n4. sync() sets pair's token reserve near zero\n5. Router's output calculation sees reserveInput ~= 0, returns entire paired-token balance\n6. Repay flash loan, keep the profit",
    },
    "unchecked-flashloan-callback": {
        "explanation": "Contract implements a flash loan callback (pancakeCall/uniswapV2Call) but may not properly validate msg.sender is the pair contract. This allows arbitrary contracts to trigger state-changing logic.",
        "attack": "Deploy a contract that calls pancakeCall() directly instead of through the actual PancakeSwap pair, bypassing any pair-level checks.",
    },
    "pair-sync-in-business-logic": {
        "explanation": "Contract calls sync() on an AMM pair outside standard DEX operations. This can manipulate the pool's internal reserve tracking at attacker-controlled times, enabling price manipulation.",
        "attack": "If sync() is called in a publicly accessible function or a function triggered by a token transfer, an attacker can manipulate pool reserves at a strategic moment to extract excess liquidity.",
    },
    "fee-on-transfer": {
        "explanation": "Token implements fee-on-transfer in _update()/_transfer(). Fee-on-transfer tokens interacting with AMM pools must handle reserve tracking carefully to avoid price manipulation.",
        "attack": "Fee-on-transfer tokens require special handling (swapExactTokensForTokensSupportingFeeOnTransferTokens). Improper sync() handling can lead to the burn-before-sync vulnerability. Review the fee logic and reserve management.",
    },
}


def _is_noise_finding(finding):
    """Check if a finding is noise (low-value, not actionable)."""
    check = finding.get("check", finding.get("type", "")).lower()
    if check == "dead-code" or check == "dead_code":
        return True
    if check in ("solc-version", "solc_version"):
        return True
    if check in ("naming-convention", "naming_convention"):
        return True
    if check in ("assembly",):
        return True
    if check in ("too-many-digits", "too_many_digits"):
        return True
    if check in ("timestamp",):
        return True
    if check in ("pragma", "pragma_version"):
        return True
    if check in ("constable-states", "constable_states", "constant-similar-variables"):
        return True
    if check in ("similar-names", "similar_names"):
        return True
    if check in ("external-function", "external_function"):
        return True
    return False


def _is_false_positive(finding):
    """Detect known false positive patterns that Slither flags but are not exploitable.

    1. Simulation patterns: delegatecall wrapped in revert (safe simulation tools like StorageAccessible)
       Function name contains 'simulate', description mentions 'simulate'
    2. Standard library send patterns: low-level-calls in Address.sendValue (OZ pattern)
       Only filters low-level-calls and unused-return in known library paths.
    """
    desc = finding.get("description", "") + " " + finding.get("check", "")
    desc_lower = desc.lower()
    check = finding.get("check", "").lower()

    # Simulation pattern: controlled-delegatecall in a function named "simulate*"
    if check in ("controlled-delegatecall", "controlled-interface"):
        if "simulate" in desc_lower:
            return True

    return False


# Library path patterns — only applied to specific low-value checks
LIBRARY_NOISE_CHECKS = {"low-level-calls", "unused-return", "unchecked-return", "incorrect-modifier", "locked-ether"}
LIBRARY_PATTERNS = [
    r"[/\\]@openzeppelin[/\\]",
    r"[/\\]openzeppelin[/\\]",
    r"(?:^|[/\\])lib[/\\]",
    r"[/\\]node_modules[/\\]",
    r"[/\\]solmate[/\\]",
    r"[/\\]forge-std[/\\]",
    r"[/\\]solc_0\.\d+[/\\]openzeppelin[/\\]",
]


def _in_library_path(finding):
    """Check if a finding's source is in a library path."""
    import re
    elements = finding.get("elements", [])
    for el in elements:
        if isinstance(el, dict):
            sm = el.get("source_mapping", {})
            if isinstance(sm, dict):
                filename = sm.get("filename", "") or sm.get("file", "")
                if filename:
                    for pat in LIBRARY_PATTERNS:
                        if re.search(pat, filename):
                            return True
    # Also check the description for library path hints
    desc = finding.get("description", "")
    if re.search(r'[/\\]@?openzeppelin[/\\]', desc):
        return True
    if re.search(r'[/\\]solc_\d+\.\d+[/\\]openzeppelin[/\\]', desc):
        return True
    return False


def _is_actionable(finding, contract_path):
    """A finding is actionable if:
    1. Not a noise finding (dead-code, solc-version, etc.)
    2. Is an exploitable check type
    3. Not a known false positive pattern
    4. Not a low-value check (low-level-calls, unused-return) in library code
    """
    if _is_noise_finding(finding):
        return False
    if _is_false_positive(finding):
        return False
    check = finding.get("check", finding.get("type", "")).lower()
    if check not in EXPLOITABLE_CHECKS:
        return False
    # Filter low-level-calls and unused-return if they're in library code
    if check in LIBRARY_NOISE_CHECKS and _in_library_path(finding):
        return False
    return True


def _extract_functions(text):
    funcs = re.findall(r'(\w+)\s*\([^)]*\)', text)
    return funcs


def _build_explanation(check, description):
    check_lower = check.lower()
    for key in VULN_EXPLANATIONS:
        if key in check_lower or check_lower in key:
            return VULN_EXPLANATIONS[key]
    return {
        "explanation": description[:300] if description else f"'{check}' issue detected. Review manually.",
        "attack": f"Review the function manually.",
    }


class AIAnalyst:
    def __init__(self, api_key=None, model=None):
        self.api_key = api_key
        self.model = model

    def analyze(self, all_findings, contract_path=None):
        if not all_findings:
            return {"summary": "No vulnerabilities found.", "findings": []}

        if self.api_key:
            return self._call_ai_api(all_findings)

        return self._local_analysis(all_findings, contract_path)

    def _local_analysis(self, findings, contract_path=None):
        actionable = []
        skipped_count = 0
        for f in findings:
            if _is_actionable(f, contract_path):
                actionable.append(f)
            else:
                skipped_count += 1

        if not actionable:
            return {
                "summary": f"No exploitable vulnerabilities found. ({skipped_count} low-severity/noise findings filtered out).",
                "findings": [],
                "recommendation": "No actionable vulnerabilities detected.",
            }

        analyzed = []
        seen_types = {}

        for f in actionable:
            check = f.get("check", f.get("type", "unknown")).lower()
            description = f.get("description", f.get("raw", ""))
            elements = f.get("elements", [])

            if check in seen_types:
                continue
            seen_types[check] = True

            base = SEVERITY_MAP.get(check, {"severity": "High", "exploitability": "Moderate", "gas": 30000})
            vuln_info = _build_explanation(check, description)

            functions_affected = []
            for el in elements:
                if isinstance(el, dict):
                    sig = el.get("signature") or el.get("name", "")
                    if sig and sig not in functions_affected:
                        functions_affected.append(sig)

            func_text = ", ".join(functions_affected[:5]) if functions_affected else "unknown"

            attack_vector = vuln_info["attack"]
            if functions_affected:
                func_list = ", ".join(functions_affected[:3])
                attack_vector = attack_vector + f"\n\nAffected functions: {func_list}."

            gas_estimate = base["gas"]
            gas_str = f"{gas_estimate} gas" if gas_estimate else "Negligible"

            analyzed.append({
                "type": check,
                "severity": base["severity"],
                "exploitability": base["exploitability"],
                "explanation": vuln_info["explanation"],
                "attack_vector": attack_vector,
                "gas_estimate": gas_str,
                "functions_affected": functions_affected[:5],
            })

        analyzed.sort(key=lambda x: {"Critical": 0, "High": 1, "Medium": 2, "Low": 3}.get(x["severity"], 4))

        summary_parts = []
        critical = [a for a in analyzed if a["severity"] == "Critical"]
        high = [a for a in analyzed if a["severity"] == "High"]
        if critical:
            summary_parts.append(f"{len(critical)} Critical")
        if high:
            summary_parts.append(f"{len(high)} High")
        if not critical and not high:
            summary_parts.append("Medium+")
        if skipped_count:
            summary_parts.append(f"({skipped_count} noise filtered)")
        summary_parts.append(f"{len(analyzed)} actionable")

        recommendation = analyzed[0]["type"] if analyzed else "No issues found"
        if analyzed and analyzed[0]["severity"] in ("Critical", "High"):
            recommendation = f"Prioritize {analyzed[0]['type']} — {analyzed[0]['exploitability']} to exploit, {analyzed[0]['severity']} severity"

        return {
            "summary": f"Found {' / '.join(summary_parts)}.",
            "findings": analyzed,
            "recommendation": recommendation,
        }

    def _call_ai_api(self, findings):
        try:
            prompt = self._build_prompt(findings)
            import anthropic
            client = anthropic.Anthropic(api_key=self.api_key)
            response = client.messages.create(
                model=self.model or "claude-sonnet-4-20250514",
                max_tokens=4096,
                messages=[{"role": "user", "content": prompt}],
            )
            text = response.content[0].text
            start = text.find("{")
            end = text.rfind("}") + 1
            if start >= 0 and end > start:
                return json.loads(text[start:end])
        except ImportError:
            print("[analyst] anthropic not installed. Using local analysis.")
        except Exception as e:
            print(f"[analyst] AI API call failed: {e}. Using local analysis.")
        return self._local_analysis(findings)

    def _build_prompt(self, findings):
        prompt = """You are a smart contract security analyst. Given the following scanner findings, rank the vulnerabilities by exploitability and explain each in plain English.

For each finding, provide:
1. Vulnerability type
2. Severity (Critical / High / Medium)
3. Exploitability (Easy / Moderate / Hard)
4. Plain English explanation of what the bug is
5. Concrete attack vector — which function(s) to call and in what order
6. Estimated gas cost

Scanner findings:
"""
        for finding in findings:
            prompt += json.dumps(finding, indent=2) + "\n"

        prompt += '\nOutput analysis as JSON with: {"summary": "...", "findings": [...], "recommendation": "..."}'
        return prompt
