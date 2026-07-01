"""Check liquidity for discovered tokens."""
import requests

tokens = [
    ("SafeDefi", "0xc87643ead6591775baf25e6cedc7d292dd5046dd"),
    ("LightDeFi", "0x842668e2b9a73240abf6532dedc89c9c3e050c98"),
    ("BurnableMintable", "0x8b1f4432f943c465a973fedc6d7aa50fc96f1f65"),
]

for name, addr in tokens:
    resp = requests.get(f"https://api.dexscreener.com/latest/dex/search/?q={addr}", timeout=15)
    data = resp.json()
    pairs = data.get("pairs", [])
    print(f"\n{name} ({addr[:20]}...) pairs: {len(pairs)}")
    for p in pairs:
        liq = float(p.get("liquidity", {}).get("usd", 0))
        fdv = float(p.get("fdv", 0) or 0)
        print(f"  {p['chainId']}/{p['dexId']:12s} pair={p['pairAddress'][:20]}... liq=${liq:>10,.0f} fdv=${fdv:>10,.0f}")
