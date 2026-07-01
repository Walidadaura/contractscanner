"""Verify pattern scanner fixes."""
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
from src.scanners.pattern_scanner import scan_directory

targets = [
    ("SafeDefi", "0xc87643ead6591775baf25e6cedc7d292dd5046dd"),
    ("LightDeFi", "0x842668e2b9a73240abf6532dedc89c9c3e050c98"),
    ("BurnableMintable", "0x8b1f4432f943c465a973fedc6d7aa50fc96f1f65"),
]

for name, addr in targets:
    path = os.path.join(os.getcwd(), "contracts", addr)
    if not os.path.isdir(path):
        continue
    r = scan_directory(path)
    findings = []
    for fpath, flist in r.get("findings", {}).items():
        findings.extend(flist)
    print(f"\n=== {name} ({len(findings)} findings) ===")
    for f in findings:
        print(f"  [{f['severity']:8s}] {f['check']:35s} {f.get('evidence','')[:80]}")
