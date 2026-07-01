import requests
import time

CG_MARKETS = "https://api.coingecko.com/api/v3/coins/markets"
CG_LIST = "https://api.coingecko.com/api/v3/coins/list"

class CoinGeckoFetcher:
    PLATFORM_KEY = "ethereum"

    def fetch_top_tokens(self, limit=50, min_mcap=50000, max_mcap=50_000_000, chain=None):
        """Fetch tokens in the sweet-spot market cap range for any chain.
        
        chain can be: 'ethereum', 'binance-smart-chain', 'polygon-pos', 'arbitrum-one', 'base'
        Skips blue chips (>$100M) that are professionally audited.
        """
        platform = chain or self.PLATFORM_KEY
        label = {"binance-smart-chain": "BSC", "polygon-pos": "Polygon", "arbitrum-one": "Arbitrum", "base": "Base", "ethereum": "Ethereum"}.get(platform, platform)
        print(f"[coingecko] Fetching {label} tokens (mc=${min_mcap:,} - ${max_mcap:,})...")

        # Step 1: Get coins list with contract addresses
        all_coins = None
        for attempt in range(3):
            try:
                time.sleep(1)
                resp = requests.get(f"{CG_LIST}?include_platform=true", timeout=20)
                all_coins = resp.json()
                if isinstance(all_coins, list):
                    break
            except:
                pass

        if not isinstance(all_coins, list):
            print("[coingecko] Could not fetch coin list (rate limited). Using fallback addresses.")
            return self._fallback_tokens()

        # Build lookup: coin_id -> contract address on target platform
        id_to_addr = {}
        for coin in all_coins:
            if not isinstance(coin, dict):
                continue
            platforms = coin.get("platforms", {})
            if not isinstance(platforms, dict):
                continue
            addr = platforms.get(platform, "")
            if addr and addr != "":
                id_to_addr[coin["id"]] = addr.lower()

        if not id_to_addr:
            print(f"[coingecko] No {label} addresses found in coin list")
            return self._fallback_tokens(platform)

        # Step 2: Fetch markets in pages to find tokens in the sweet spot
        top_coins = []
        pages_fetched = 0
        max_pages = 8  # up to ~2000 coins to reach smaller caps
        for page in range(1, max_pages + 1):
            time.sleep(2.0 if page <= 3 else 1.5)  # slower on first pages
            try:
                params = {
                    "vs_currency": "usd",
                    "order": "market_cap_desc",
                    "per_page": 250,
                    "page": page,
                    "sparkline": "false",
                }
                resp = requests.get(CG_MARKETS, params=params, timeout=15)
                coins = resp.json()
                if not isinstance(coins, list) or len(coins) == 0:
                    break
                top_coins.extend(coins)
                pages_fetched += 1
                if len(coins) < 250:
                    break  # last page
            except Exception as e:
                break

        print(f"[coingecko] Fetched {len(top_coins)} coins from {pages_fetched} pages")

        # Step 3: Cross-reference top coins with Ethereum addresses
        tokens = []
        seen = set()
        skipped_blue_chips = 0
        for coin in top_coins:
            cid = coin.get("id", "")
            addr = id_to_addr.get(cid, "")
            if not addr or addr in seen:
                continue
            seen.add(addr)
            mc = coin.get("market_cap", 0) or 0
            
            # Skip blue chips (>$100M) — professionally audited, waste of time
            if mc > max_mcap:
                skipped_blue_chips += 1
                continue
            # Skip micro-caps (<$1K) — not worth the scan time
            if mc < min_mcap:
                continue
                
            chain_map = {"binance-smart-chain":"bsc","polygon-pos":"polygon","arbitrum-one":"arbitrum","base":"base","ethereum":"ethereum"}
            chain_id = chain_map.get(platform, "ethereum")
            tokens.append({
                "address": addr,
                "symbol": coin.get("symbol", "?").upper(),
                "name": coin.get("name", "?"),
                "chain": chain_id,
                "market_cap_usd": mc,
                "price_usd": coin.get("current_price", 0) or 0,
                "volume_24h": coin.get("total_volume", 0) or 0,
                "liquidity_usd": mc,
            })
            if len(tokens) >= limit:
                break

        if len(tokens) == 0 and skipped_blue_chips == 0:
            print(f"[coingecko] No matching tokens found. {len(top_coins)} market coins checked against {len(id_to_addr)} known Ethereum addresses.")
            # Fallback if nothing found
            return self._fallback_tokens()

        print(f"[coingecko] Found {len(tokens)} {label} tokens (skipped {skipped_blue_chips} >${max_mcap:,})")
        for t in tokens[:5]:
            mc_str = f"${t['market_cap_usd']:,.0f}" if t['market_cap_usd'] else "?"
            print(f"  {t['symbol']:12s} mc={mc_str:>15s}  {t['address']}")
        if len(tokens) > 5:
            print(f"  ... and {len(tokens)-5} more")
        return tokens

    def _fallback_tokens(self, platform="ethereum"):
        """Hardcoded list of interesting medium-cap tokens as fallback."""
        tokens = [
            {"address":"0x4e3fbd56cd56c3e72c1403e103b45db9da5b9d2b","symbol":"CVX","market_cap_usd":99000000},
            {"address":"0x7dd9c5cba05e151c895fde1cf355c9a1d5da6429","symbol":"GLM","market_cap_usd":96000000},
            {"address":"0x111111111117dc0aa78b770fa6a738034120c302","symbol":"1INCH","market_cap_usd":95000000},
            {"address":"0xdef1ca1fb7fbcdc777520aa7f396b4e015f497ab","symbol":"COW","market_cap_usd":84000000},
            {"address":"0x58b6a8a3302369daec383334672404ee733ab239","symbol":"LPT","market_cap_usd":77000000},
            {"address":"0xd7c49cee7e9188cca6ad8ff264c1da2e69d4cf3b","symbol":"NXM","market_cap_usd":74000000},
            {"address":"0xc011a73ee8576fb46f5e1c5751ca3b9fe0af2a6f","symbol":"SNX","market_cap_usd":75000000},
            {"address":"0xbaac2b4491727d79d2bff63fd49687216db314b9","symbol":"MLN","market_cap_usd":40000000},
            {"address":"0x50025b80ea1672858c3bc7aac4fd7534a46a4302","symbol":"SWISE","market_cap_usd":12000000},
        ]
        for t in tokens:
            t["name"] = t["symbol"]
            t["chain"] = "ethereum"
            t["price_usd"] = 0
            t["volume_24h"] = 0
            t["liquidity_usd"] = t["market_cap_usd"]
        print(f"[coingecko] Fallback: {len(tokens)} tokens")
        return tokens

    def run(self, limit=50, min_mcap=50000, max_mcap=50_000_000, chain=None):
        return self.fetch_top_tokens(limit, min_mcap, max_mcap, chain)
