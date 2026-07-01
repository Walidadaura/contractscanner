import os
import json

SCANNED_FILE = os.path.join(os.getcwd(), "contracts", "scanned.json")


def _load():
    if os.path.exists(SCANNED_FILE):
        with open(SCANNED_FILE) as f:
            return json.load(f)
    return {}


def _save(data):
    os.makedirs(os.path.dirname(SCANNED_FILE), exist_ok=True)
    with open(SCANNED_FILE, "w") as f:
        json.dump(data, f, indent=2)


def is_scanned(address, chain="ethereum"):
    scanned = _load()
    chain_list = scanned.get(chain, [])
    return address.lower() in chain_list


def mark_scanned(address, chain="ethereum"):
    scanned = _load()
    if chain not in scanned:
        scanned[chain] = []
    addr = address.lower()
    if addr not in scanned[chain]:
        scanned[chain].append(addr)
    _save(scanned)


def mark_skip(address, chain="ethereum", reason="unverified"):
    scanned = _load()
    key = f"skipped_{chain}"
    if key not in scanned:
        scanned[key] = {}
    scanned[key][address.lower()] = reason
    _save(scanned)


def get_skipped(chain="ethereum"):
    scanned = _load()
    return scanned.get(f"skipped_{chain}", {})


def all_scanned(chain="ethereum"):
    scanned = _load()
    return scanned.get(chain, [])
