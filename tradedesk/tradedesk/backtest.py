"""Vectorised backtests plus out-of-sample and regime-conditional scoring ("back trend analysis")."""
from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np
import pandas as pd

from .strategies import Strategy

TRADING_DAYS = 252


def metrics(returns: pd.Series, held: pd.Series | None = None) -> dict:
    r = returns.dropna()
    n = len(r)
    if n < 2:
        return {"days": n, "total_return": 0.0, "cagr": 0.0, "vol": 0.0, "sharpe": 0.0, "sortino": 0.0,
                "max_drawdown": 0.0, "exposure": 0.0, "trades": 0, "win_rate": None, "avg_trade": None}
    eq = (1 + r).cumprod()
    years = n / TRADING_DAYS
    sd = r.std()
    down = r[r < 0].std()
    out = {
        "days": n,
        "total_return": float(eq.iloc[-1] - 1),
        "cagr": float(eq.iloc[-1] ** (1 / years) - 1) if eq.iloc[-1] > 0 else -1.0,
        "vol": float(sd * np.sqrt(TRADING_DAYS)),
        "sharpe": float(r.mean() / sd * np.sqrt(TRADING_DAYS)) if sd > 0 else 0.0,
        "sortino": float(r.mean() / down * np.sqrt(TRADING_DAYS)) if down and down > 0 else 0.0,
        "max_drawdown": float((eq / eq.cummax() - 1).min()),
    }
    if held is not None:
        h = held.reindex(r.index).fillna(0)
        out["exposure"] = float((h != 0).mean())
        trades = trade_returns(r, h)
        out["trades"] = len(trades)
        out["win_rate"] = float(np.mean([t > 0 for t in trades])) if trades else None
        out["avg_trade"] = float(np.mean(trades)) if trades else None
    return out


def trade_returns(returns: pd.Series, held: pd.Series) -> list[float]:
    """Compounded return of each contiguous same-direction holding period."""
    out, acc, cur = [], 1.0, 0.0
    for r, h in zip(returns.to_numpy(), held.to_numpy()):
        side = np.sign(h)
        if side != cur:
            if cur != 0:
                out.append(acc - 1)
            acc, cur = 1.0, side
        if side != 0:
            acc *= 1 + r
    if cur != 0:
        out.append(acc - 1)
    return out


@dataclass
class BacktestResult:
    strategy: str
    returns: pd.Series
    held: pd.Series
    equity: pd.Series
    benchmark_equity: pd.Series
    metrics: dict


def run_backtest(df: pd.DataFrame, positions: pd.Series, cost_bps: float = 5.0, allow_short: bool = False,
                 start: int = 0, name: str = "") -> BacktestResult:
    """Signal at bar t's close is filled at that close and earns bar t+1's return.

    This matches how the engine trades: it runs after the close and fills near it.
    """
    pos = positions.clip(-1, 1) if allow_short else positions.clip(0, 1)
    held = pos.shift(1).fillna(0.0).iloc[start:]
    ret = df["close"].pct_change().fillna(0.0).iloc[start:]
    turnover = held.diff().abs()
    turnover.iloc[0] = abs(held.iloc[0])
    strat = held * ret - turnover * cost_bps / 1e4
    return BacktestResult(
        strategy=name,
        returns=strat,
        held=held,
        equity=(1 + strat).cumprod(),
        benchmark_equity=(1 + ret).cumprod(),
        metrics={**metrics(strat, held), "buy_hold_return": float((1 + ret).prod() - 1)},
    )


@dataclass
class StrategyReport:
    """Everything the recommender needs to know about one strategy on one symbol."""

    strategy: Strategy
    current: float  # today's target exposure, -1..1 (before long-only clipping)
    bars_since_change: int
    full: dict
    in_sample: dict
    out_of_sample: dict
    by_regime: dict[str, dict] = field(default_factory=dict)
    explanation: str = ""

    @property
    def name(self) -> str:
        return self.strategy.name

    def regime_sharpe(self, regime: str | None) -> float | None:
        m = self.by_regime.get(regime or "")
        if not m or m["days"] < 60:  # too little history in this regime to trust
            return None
        return m["sharpe"]


def analyze(strategy: Strategy, df: pd.DataFrame, regimes: pd.Series | None = None, cost_bps: float = 5.0,
            allow_short: bool = False, oos_fraction: float = 0.3) -> StrategyReport:
    pos = strategy.positions(df)
    start = min(strategy.warmup, max(len(df) - 60, 0))
    bt = run_backtest(df, pos, cost_bps, allow_short, start=start, name=strategy.name)
    r, h = bt.returns, bt.held
    split = int(len(r) * (1 - oos_fraction))

    by_regime = {}
    if regimes is not None:
        # Regime known at the prior close is the one that applied while the position was held.
        lab = regimes.shift(1).reindex(r.index)
        for label in lab.dropna().unique():
            mask = lab == label
            by_regime[str(label)] = metrics(r[mask], h[mask])

    p = pos.to_numpy()
    changes = np.nonzero(p[1:] != p[:-1])[0]
    since = len(p) - 1 - (changes[-1] + 1) if len(changes) else len(p)
    return StrategyReport(
        strategy=strategy,
        current=float(p[-1]),
        bars_since_change=int(since),
        full=bt.metrics,
        in_sample=metrics(r.iloc[:split], h.iloc[:split]),
        out_of_sample=metrics(r.iloc[split:], h.iloc[split:]),
        by_regime=by_regime,
        explanation=strategy.explain(df),
    )
