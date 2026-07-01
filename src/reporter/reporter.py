import os
import json
from datetime import datetime

class Reporter:
    def __init__(self, output_dir="reports"):
        self.output_dir = output_dir

    def write_report(self, contract_address, contract_name, slither_results, mythril_results, analysis, exploit_files=None):
        os.makedirs(self.output_dir, exist_ok=True)
        timestamp = datetime.utcnow().strftime("%Y-%m-%d_%H-%M-%S")
        safe_addr = contract_address[:8]
        filename = f"report_{safe_addr}_{timestamp}.md"
        filepath = os.path.join(self.output_dir, filename)

        lines = []
        lines.append(f"# Security Report: {contract_name}")
        lines.append(f"**Contract Address:** `{contract_address}`")
        lines.append(f"**Generated:** {datetime.utcnow().isoformat()}Z")
        lines.append("")
        lines.append("## Summary")
        lines.append("")
        summary = analysis.get("summary", "No summary available.")
        lines.append(summary)
        lines.append("")

        lines.append("## Scanner Findings")
        lines.append("")

        slither_count = len(slither_results.get("findings", [])) if slither_results.get("success") else 0
        mythril_count = len(mythril_results.get("findings", [])) if mythril_results.get("success") else 0
        lines.append(f"- **Slither:** {slither_count} finding(s) — {'success' if slither_results.get('success') else 'failed'}")
        lines.append(f"- **Mythril:** {mythril_count} finding(s) — {'success' if mythril_results.get('success') else 'skipped/failed'}")
        lines.append("")

        if slither_results.get("findings"):
            lines.append("### Slither Detections")
            lines.append("")
            lines.append("| Check | Impact | Confidence | Description |")
            lines.append("|-------|--------|------------|-------------|")
            for f in slither_results["findings"]:
                desc = f.get("description", "")[:80]
                lines.append(f"| {f.get('check', '?')} | {f.get('impact', '?')} | {f.get('confidence', '?')} | {desc} |")
            lines.append("")

        if mythril_results.get("findings"):
            lines.append("### Mythril Detections")
            lines.append("")
            for f in mythril_results["findings"]:
                lines.append(f"- {f.get('raw', 'Unknown')}")
            lines.append("")

        lines.append("## AI Analysis & Ranking")
        lines.append("")
        for finding in analysis.get("findings", []):
            lines.append(f"### {finding.get('type', 'Unknown').title()}")
            lines.append(f"- **Severity:** {finding.get('severity', 'N/A')}")
            lines.append(f"- **Exploitability:** {finding.get('exploitability', 'N/A')}")
            lines.append(f"- **Explanation:** {finding.get('explanation', 'N/A')}")
            lines.append(f"- **Attack Vector:** {finding.get('attack_vector', 'N/A')}")
            lines.append(f"- **Gas Estimate:** {finding.get('gas_estimate', 'N/A')}")
            lines.append("")

        recommendation = analysis.get("recommendation", "")
        if recommendation:
            lines.append("## Recommendation")
            lines.append("")
            lines.append(recommendation)
            lines.append("")

        if exploit_files:
            lines.append("## Generated Exploit Scripts")
            lines.append("")
            for ef in exploit_files:
                lines.append(f"- `{ef}`")
            lines.append("")

        with open(filepath, "w", encoding="utf-8") as f:
            f.write("\n".join(lines))

        print(f"[reporter] Report saved to {filepath}")
        return filepath
