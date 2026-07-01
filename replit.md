# CryptoScanner v2

An AI-native smart contract vulnerability scanner for Ethereum-compatible blockchains (BSC, Ethereum, Base, Arbitrum). Discovers and validates exploitable vulnerabilities with zero false positives via on-chain fork simulation.

## Architecture

- **Pipeline entry**: `run.py` — orchestrates the full discovery → scan → exploit → report pipeline
- **Real-time monitor**: `src/monitor/realtime_monitor.py` — continuous DexScreener polling + multi-chain scanning
- **Static analysis**: `src/scanners/` — Slither, pattern scanner, bytecode scanner
- **Knowledge graph**: `src/knowledge_graph/` — 16 seeded exploit archetypes ($614M tracked)
- **AI exploit agent**: `src/agents/exploit_agent.py` — LLM-driven exploit generation (Claude/OpenAI/Ollama)
- **On-chain verifier**: `src/anvil_daemon.py` — persistent Anvil daemon, 9 check types via raw RPC
- **RPC layer**: `src/rpc.py` — parallel multi-chain RPC with 40+ concurrent workers
- **SQLite cache**: `src/db.py` — bytecode hash dedup, skips 95%+ of repeat work

## Usage

```bash
# Full pipeline (uses contracts/ directory if already downloaded)
python run.py --skip-fetch

# Discover + scan new contracts (requires ETHERSCAN_API_KEY)
python run.py --max-contracts 20

# Real-time monitor
python -m src.monitor.realtime_monitor
python -m src.monitor.realtime_monitor --watch
```

## Configuration

Edit `config/config.json` to set:
- `etherscan.api_key` — Etherscan API key for contract discovery
- `ai.api_key` — Claude/OpenAI API key for LLM exploit agent

API keys can also be set as environment variables: `ETHERSCAN_API_KEY`, `AI_API_KEY`.

## Output

- `reports/` — vulnerability audit reports per contract
- `exploits/` — generated exploit scripts (Foundry/Hardhat)
- `simulations/` — on-chain simulation results

## User Preferences
