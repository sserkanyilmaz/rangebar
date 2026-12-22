# RangeBar

A macOS menu bar app for monitoring liquidity positions.

## Features

- Meteora/Solana position tracking through LPAgent
- Uniswap V3 and V4 position tracking for EVM wallets
- Multiple locally stored wallets
- Configurable Meteora links
- Direct links to Uniswap position pages
- Automatic refresh

## Supported platforms and protocols

### Solana

- **Meteora DLMM** positions
- **LPAgent** for position values, fees, PnL, and strategy data
- **Hawksight / HawkFi** for additional positions, real bin distributions, token metadata, claimed fees, invested capital, and economic PnL
- **Solana RPC** (public, no key) for the per-bin liquidity of Meteora DLMM positions when neither source has the distribution
- LPAgent and Hawksight results are merged and deduplicated by position address

### EVM

- **Uniswap V3** positions
- **Uniswap V4** positions
- **Krystal** as the primary source on the chains it indexes (Ethereum, Optimism, BNB Chain, Polygon, HyperEVM, Robinhood Chain, Base, Arbitrum, Avalanche); the Uniswap gateway covers the remaining chains
- Krystal and Uniswap results are merged and deduplicated by chain, protocol version, and token id
- Configured chain mappings: Ethereum, Unichain, Base, Arbitrum, Optimism, Polygon, BNB Chain, Avalanche, Celo, Linea, zkSync, World Chain, Zora, Blast, and Robinhood Chain
- **DexScreener** enrichment, when available for the chain and pool, for current market cap and estimated lower/current/upper market-cap ranges
- Direct links to position pages on the Uniswap app

## Local configuration

Wallets are stored locally in `UserDefaults`.

The LPAgent API key is entered in Settings and stored only in the app container's local `.env` file. Local `.env` files are excluded from Git. The key is optional: without it Solana positions still come from Hawksight, and EVM positions never need a key.

Uniswap positions use Uniswap's interface gateway. This is an internal endpoint and may change without notice.

Krystal positions use `api.krystal.app/all/v1/lp/userPositions`, which needs no key. Its index tracks the chain in real time, while the Uniswap gateway can run hours behind and both hide new positions and keep closed ones listed. Krystal reports a position's range as prices, which RangeBar converts back to ticks.

## Build

Open `RangeBar.xcodeproj` in Xcode and build the `RangeBar` scheme.

## License

MIT

## Layout check

`RangeBar.app/Contents/MacOS/RangeBar --snapshot` fetches live positions, renders the menu window to `~/Library/Containers/com.serkan.rangebar/Data/tmp/rangebar-snapshot.png` and quits. Leave about a minute between runs: LPAgent rate-limits, and a limited response shows up as "The data couldn't be read because it is missing."
