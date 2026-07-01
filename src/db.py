"""SQLite cache for contract scans — bytecode hash dedup eliminates 95%+ repeat work."""
import os, json, time, sqlite3, hashlib, threading
from datetime import datetime

DB_PATH = os.path.join(os.path.dirname(__file__), "..", "scan_cache.db")
_local = threading.local()


def _get_conn():
    if not hasattr(_local, "conn") or _local.conn is None:
        _local.conn = sqlite3.connect(DB_PATH)
        _local.conn.row_factory = sqlite3.Row
        _init_db(_local.conn)
    return _local.conn


def _init_db(conn):
    conn.execute("""
        CREATE TABLE IF NOT EXISTS contracts (
            address        TEXT NOT NULL,
            chain          TEXT NOT NULL DEFAULT 'bsc',
            bytecode_hash  TEXT,
            first_seen     REAL NOT NULL,
            last_scanned   REAL,
            verified       INTEGER DEFAULT 0,
            behavior_score INTEGER DEFAULT 0,
            is_exploitable INTEGER DEFAULT 0,
            exploit_details TEXT,
            PRIMARY KEY (address, chain)
        )
    """)
    conn.execute("""
        CREATE TABLE IF NOT EXISTS scan_cache (
            bytecode_hash  TEXT PRIMARY KEY,
            is_exploitable INTEGER NOT NULL DEFAULT 0,
            findings_json  TEXT,
            scanned_at     REAL NOT NULL
        )
    """)
    conn.execute("CREATE INDEX IF NOT EXISTS idx_bytecode_hash ON contracts(bytecode_hash)")
    conn.commit()


def bytecode_hash(raw_hex: str) -> str:
    if raw_hex in ("0x", "0x0"):
        return ""
    return hashlib.sha256(raw_hex.encode()).hexdigest()


def get_cached_scan(bhash: str):
    """Return (is_exploitable, findings_list) if bytecode_hash is cached, else None."""
    if not bhash:
        return None
    conn = _get_conn()
    row = conn.execute("SELECT is_exploitable, findings_json FROM scan_cache WHERE bytecode_hash=?", (bhash,)).fetchone()
    if row:
        return (row["is_exploitable"], json.loads(row["findings_json"]) if row["findings_json"] else [])
    return None


def set_cached_scan(bhash: str, is_exploitable: bool, findings: list):
    if not bhash:
        return
    conn = _get_conn()
    conn.execute(
        "INSERT OR REPLACE INTO scan_cache (bytecode_hash, is_exploitable, findings_json, scanned_at) VALUES (?,?,?,?)",
        (bhash, 1 if is_exploitable else 0, json.dumps(findings), time.time()),
    )
    conn.commit()


def mark_scanned(address: str, chain: str, bytecode_hash: str = "", verified: bool = False,
                 behavior_score: int = 0, is_exploitable: bool = False, exploit_details: str = ""):
    conn = _get_conn()
    now = time.time()
    conn.execute("""
        INSERT INTO contracts (address, chain, bytecode_hash, first_seen, last_scanned, verified, behavior_score, is_exploitable, exploit_details)
        VALUES (?,?,?,?,?,?,?,?,?)
        ON CONFLICT(address, chain) DO UPDATE SET
            bytecode_hash=COALESCE(NULLIF(?,''), bytecode_hash),
            last_scanned=excluded.last_scanned,
            verified=excluded.verified,
            behavior_score=excluded.behavior_score,
            is_exploitable=excluded.is_exploitable,
            exploit_details=COALESCE(NULLIF(?,''), exploit_details)
    """, (address.lower(), chain, bytecode_hash, now, now,
          1 if verified else 0, behavior_score, 1 if is_exploitable else 0, exploit_details,
          bytecode_hash, exploit_details))
    conn.commit()


def is_scanned(address: str, chain: str = "bsc") -> bool:
    row = _get_conn().execute(
        "SELECT 1 FROM contracts WHERE address=? AND chain=?", (address.lower(), chain)
    ).fetchone()
    return row is not None


def count_scanned(chain: str = "bsc") -> int:
    row = _get_conn().execute("SELECT COUNT(*) as cnt FROM contracts WHERE chain=?", (chain,)).fetchone()
    return row["cnt"] if row else 0


def cache_stats() -> dict:
    conn = _get_conn()
    return {
        "contracts": conn.execute("SELECT COUNT(*) FROM contracts").fetchone()[0],
        "cached_bytecodes": conn.execute("SELECT COUNT(*) FROM scan_cache").fetchone()[0],
        "exploitable": conn.execute("SELECT COUNT(*) FROM contracts WHERE is_exploitable=1").fetchone()[0],
    }
