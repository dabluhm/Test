# Tradedesk

Runs several trading accounts side by side, each with its own strategies and symbol list. Accounts can be **paper** (simulated money) or **cash** (real money). For every symbol it recommends a trade, sized for the account, with a stop and a target. Each recommendation is built from:

- **Markets**: the current market regime (bull or bear, calm or volatile, plus breadth), measured on a benchmark.
- **Trends**: each symbol's trend over several horizons, how clean that trend is, and how it compares with the benchmark.
- **Back-trend analysis**: every strategy is backtested on every symbol. It is scored on data it was not tuned on (the last 30% of history) and on how it did in past markets like today's.
- **Your bias and objectives**: risk tolerance, objective, horizon, market bias, sector tilts, favourite symbols and symbols to avoid.

> **Not financial advice.** This is a decision-support tool. Backtests overstate real results. Use paper accounts until you trust it. Cash accounts have several safety checks (below), but every order is still your responsibility.

## Quick start

```bash
cd tradedesk
pip install -e ".[yahoo]"        # numpy + pandas, plus yfinance for free daily data
tradedesk init                   # writes ./tradedesk.toml: edit your profile and accounts
tradedesk regime                 # what the market is doing
tradedesk recommend -v           # ranked trades for every account, with the reasoning
tradedesk run -a paper-trend --execute   # fill the paper trades
tradedesk serve                  # dashboard on http://127.0.0.1:8765
```

No internet, or just trying it out? Add `--provider synthetic` to any command. It uses generated prices, and every screen labels them as synthetic.

## Commands

| Command | What it does |
|---|---|
| `recommend [-a ACCOUNT] [-v] [--symbols ...] [--json]` | Ranked BUY / ADD / TRIM / SELL / SHORT / HOLD / WATCH / AVOID calls, with score, confidence, size, stop, target and the reasoning. `-v` adds each strategy's vote. |
| `run [-a ACCOUNT] [--execute] [--confirm]` | Turns the calls into orders, runs the risk checks, and sends the orders if allowed. Every run is logged to `state/journal.jsonl`. |
| `backtest SYMBOL [-s STRATEGY ...]` | Each strategy's CAGR, Sharpe, in-sample vs out-of-sample Sharpe, max drawdown, win rate, exposure, and Sharpe in each market regime. |
| `regime` | Benchmark trend, volatility percentile, drawdown, and how many symbols are above their 200-day average. |
| `status`, `history ACCOUNT`, `reset ACCOUNT` | Balances and positions, order history, and resetting a simulated paper account. |
| `strategies` | Lists the available strategies and their default parameters. |
| `serve` | Opens the dashboard. |

## The dashboard

The dashboard has five areas:

- **Profile editor**: edit your bias and objectives. Saving re-scores the recommendations straight away. Changes are saved to `state/profile.json`, on top of the `[profile]` section of your config file.
- **Accounts**: one tab per account, showing equity, today's change, cash, positions and an equity curve.
- **Recommendations**: click a row to see the reasoning and each strategy's vote.
- **Back-trend lab**: the strategy's equity against buy and hold, with the out-of-sample period shaded, and a metrics table.
- **Journal**: a log of every run.

It works in light and dark mode. It listens on `127.0.0.1` only and refuses requests from other sites, because it can place orders and has no login.

## How a recommendation is scored

1. **Votes.** Each strategy in the account votes its current position, from -1 to +1.

   | Strategy | Style |
   |---|---|
   | `sma_cross` | trend |
   | `macd_trend` | trend |
   | `momentum` | momentum |
   | `rsi_reversion` | mean reversion |
   | `bollinger_reversion` | mean reversion |
   | `donchian_breakout` | breakout |

2. **Weights.** Each vote is weighted by two things:
   - **Evidence**: the strategy's out-of-sample Sharpe on this symbol, and its Sharpe on this symbol in the current market regime.
   - **Fit**: how well its style suits your objective and horizon. For example, growth plus a long horizon favours trend and momentum. Income plus a swing horizon favours mean reversion.

3. **Your profile tilts the score.**
   - Market bias moves it by up to ±0.20.
   - Sector tilts move it by up to ±0.20.
   - Favourite symbols get +0.10.
   - The symbol's own trend moves it by up to ±0.10.
   - Symbols on your avoid list are sold, never bought.
   - If you are conservative or your objective is preservation, long scores are cut 40% in bear-volatile markets.
   - Income and preservation objectives also penalise symbols with high volatility.

4. **Confidence** combines how strong the score is, how much the strategies agree, and how good their out-of-sample evidence is. A trade is only made above your minimum confidence.

5. **Size** comes from volatility targeting: your portfolio volatility target is split across the account's position slots, capped at your maximum position size, and scaled by conviction. The stop is placed a multiple of ATR (average true range) away from the price; the multiple depends on your risk tolerance. The target is the stop distance times a reward:risk ratio that depends on your horizon.

Backtests fill orders at the close of the bar that produced the signal and charge `cost_bps` on turnover. The engine works the same way: run it after the close.

## Accounts: paper and cash

All settings go in `tradedesk.toml`. See `tradedesk/example.toml` for every option.

| | `mode = "paper"` | `mode = "cash"` |
|---|---|---|
| Money | Simulated | **Real** |
| Broker | `sim` (local ledger) or `alpaca` (Alpaca paper account) | `alpaca` only |
| Shorting | If `allow_short = true` | Never: cash-account rules, no margin, no shorting |
| Sending orders | `--execute`, or `auto_execute = true` | `--execute --confirm` **and** `TRADEDESK_ALLOW_LIVE=yes` |

Safety checks for every account:

- Optional per-account limits:
  - `max_positions`: the most positions the account can hold.
  - `max_order_value`: orders bigger than this are cut down to it.
  - `max_daily_loss_pct`: after a down day this large, new buys are blocked. Sells are still allowed.
- Buys are cut to fit the available cash. Sells run first.
- A `state/STOP` file is a kill switch: while it exists, nothing is sent.
- Cash accounts refuse to trade on synthetic data.

Alpaca keys are read from environment variables. The variable names are set per account with `key_env` and `secret_env`, so keys never go in the config file. The `alpaca` data provider reads `ALPACA_KEY_ID` and `ALPACA_SECRET_KEY`.

## Data providers

| Provider | Source |
|---|---|
| `yahoo` | yfinance (default) |
| `alpaca` | Alpaca market data |
| `csv` | `data/<SYMBOL>.csv` with columns Date, Open, High, Low, Close, Volume |
| `synthetic` | Generated prices, for demos only |

All providers use daily bars, so the `day` horizon means favouring short-term strategies, not intraday trading.

## Tests

```bash
pip install -e ".[dev]" && pytest -q
```

The tests cover:

- Strategies never use future data.
- Backtest accounting and costs.
- Sizing caps, bias and avoid-list behaviour.
- The paper ledger.
- The live-trading gates: the environment variable, `--confirm`, no shorting, order caps, and refusing synthetic data.
