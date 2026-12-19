"""Turns strategy signals, backtest evidence, market regime, trend and your profile into ranked trades.

How a symbol is scored
----------------------
1. Every strategy in the account votes its current target exposure (-1..1).
2. Each vote is weighted by
   - evidence: out-of-sample Sharpe and Sharpe in the *current* market regime,
   - fit: how well the strategy's style suits your objective and horizon.
3. The weighted vote is tilted by your market bias, sector tilts, favourites and the
   symbol's own trend, then damped for regime/volatility if your profile is defensive.
4. Confidence combines conviction, agreement between strategies and evidence quality.
5. Size comes from volatility targeting, capped by your max position size, scaled by conviction.
"""
from __future__ import annotations

import math
from dataclasses import asdict, dataclass, field

import numpy as np

from .analysis import MarketRegime, TrendSnapshot, market_regime, sector_of, trend_snapshot
from .backtest import StrategyReport, analyze
from .config import AccountConfig, Config, Profile
from .data import DataError, DataProvider
from .strategies import get_strategy

STYLE_FIT = {
    "objective": {
        "growth": {"trend": 1.2, "momentum": 1.3, "breakout": 1.2, "mean_reversion": 0.8},
        "income": {"trend": 0.9, "momentum": 0.8, "breakout": 0.7, "mean_reversion": 1.2},
        "preservation": {"trend": 1.25, "momentum": 0.9, "breakout": 0.8, "mean_reversion": 0.9},
        "balanced": {"trend": 1.0, "momentum": 1.0, "breakout": 1.0, "mean_reversion": 1.0},
    },
    "horizon": {
        "day": {"trend": 0.6, "momentum": 0.6, "breakout": 1.1, "mean_reversion": 1.4},
        "swing": {"trend": 0.9, "momentum": 1.0, "breakout": 1.2, "mean_reversion": 1.2},
        "position": {"trend": 1.2, "momentum": 1.2, "breakout": 1.0, "mean_reversion": 0.8},
        "long": {"trend": 1.3, "momentum": 1.1, "breakout": 0.8, "mean_reversion": 0.6},
    },
}

ACTIONS_THAT_TRADE = {"BUY", "ADD", "TRIM", "SELL", "SHORT", "COVER"}


@dataclass
class Vote:
    strategy: str
    style: str
    signal: float
    weight: float
    oos_sharpe: float
    regime_sharpe: float | None
    win_rate: float | None
    fresh: bool
    explanation: str


@dataclass
class Recommendation:
    symbol: str
    sector: str
    action: str  # BUY ADD TRIM SELL SHORT COVER HOLD WATCH AVOID
    score: float  # -1 (strong sell) .. 1 (strong buy)
    confidence: float  # 0..1
    price: float
    current_qty: float
    target_qty: float
    order_qty: float  # signed: + buy, - sell
    target_weight: float
    stop: float | None
    take_profit: float | None
    trend: dict
    votes: list[Vote]
    rationale: list[str] = field(default_factory=list)

    @property
    def trades(self) -> bool:
        return self.action in ACTIONS_THAT_TRADE and self.order_qty != 0

    def to_dict(self) -> dict:
        d = asdict(self)
        d["trades"] = self.trades
        return d


@dataclass
class RecommendationSet:
    account: str
    regime: MarketRegime
    equity: float
    cash: float
    recommendations: list[Recommendation]
    errors: dict[str, str]
    synthetic_data: bool

    def actionable(self) -> list[Recommendation]:
        return [r for r in self.recommendations if r.trades]

    def to_dict(self) -> dict:
        return {
            "account": self.account,
            "regime": self.regime.to_dict(),
            "equity": self.equity,
            "cash": self.cash,
            "synthetic_data": self.synthetic_data,
            "errors": self.errors,
            "recommendations": [r.to_dict() for r in self.recommendations],
        }


def _weight(rep: StrategyReport, profile: Profile, regime: str) -> float:
    style = rep.strategy.style
    fit = STYLE_FIT["objective"][profile.objective][style] * STYLE_FIT["horizon"][profile.horizon][style]
    oos = float(np.clip(rep.out_of_sample["sharpe"], -1, 2))
    rs = rep.regime_sharpe(regime)
    reg = float(np.clip(rs, -1, 2)) if rs is not None else 0.0
    evidence = max(0.05, 0.5 + 0.35 * oos + 0.25 * reg)
    return fit * evidence


class Recommender:
    def __init__(self, cfg: Config, provider: DataProvider) -> None:
        self.cfg = cfg
        self.provider = provider

    def regime(self, universe: list[str] | None = None):
        bench_sym = self.cfg.data.benchmark
        bench = self.provider.history(bench_sym, self.cfg.data.lookback_years)
        regime, labels = market_regime(bench_sym, bench)
        if universe:
            above = []
            for s in universe:
                try:
                    tr = trend_snapshot(s, self.provider.history(s, self.cfg.data.lookback_years))
                    above.append(tr.above_200d)
                except DataError:
                    pass
            regime.breadth_above_200d = float(np.mean(above)) if above else None
        return regime, labels, bench

    def recommend(self, account: AccountConfig, positions: dict[str, float], equity: float, cash: float,
                  symbols: list[str] | None = None) -> RecommendationSet:
        p = self.cfg.profile
        allow_short = p.allow_short and not account.is_live
        universe = [s.upper() for s in (symbols or account.universe)]
        # Held symbols outside the universe still get an exit/hold opinion.
        universe += [s for s in positions if s not in universe and positions[s] != 0]
        strategies = [get_strategy(s) for s in account.strategies]
        regime, labels, bench = self.regime(universe)

        recs, errors = [], {}
        for sym in universe:
            try:
                df = self.provider.history(sym, self.cfg.data.lookback_years)
                recs.append(self._score(sym, df, bench, strategies, regime, labels, p, allow_short, account,
                                        positions.get(sym, 0.0), equity))
            except (DataError, ValueError) as e:
                errors[sym] = str(e)

        order = {"SELL": 0, "COVER": 0, "TRIM": 1, "BUY": 2, "SHORT": 2, "ADD": 3, "HOLD": 4, "WATCH": 5, "AVOID": 6}
        recs.sort(key=lambda r: (order.get(r.action, 9), -r.confidence * abs(r.score)))
        return RecommendationSet(account.name, regime, equity, cash, recs, errors, self.provider.is_synthetic)

    # ------------------------------------------------------------------
    def _score(self, sym, df, bench, strategies, regime: MarketRegime, labels, p: Profile, allow_short,
               account: AccountConfig, held: float, equity: float) -> Recommendation:
        trend: TrendSnapshot = trend_snapshot(sym, df, bench)
        sector = sector_of(sym, self.cfg.sectors)
        reports = [analyze(s, df, labels, self.cfg.data.cost_bps, allow_short, self.cfg.data.oos_fraction)
                   for s in strategies]
        votes = []
        for rep in reports:
            w = _weight(rep, p, regime.label)
            votes.append(Vote(rep.name, rep.strategy.style, rep.current, round(w, 3),
                              round(rep.out_of_sample["sharpe"], 2),
                              None if rep.regime_sharpe(regime.label) is None else round(rep.regime_sharpe(regime.label), 2),
                              rep.full.get("win_rate"), rep.bars_since_change <= 3, rep.explanation))
        tot_w = sum(v.weight for v in votes) or 1.0
        raw = sum(v.weight * v.signal for v in votes) / tot_w

        why = []
        score = raw
        if p.market_bias:
            score += 0.20 * p.market_bias
            why.append(f"your market bias {p.market_bias:+.1f} shifts score {0.20 * p.market_bias:+.2f}")
        tilt = p.sector_tilts.get(sector, 0.0)
        if tilt:
            score += 0.20 * tilt
            why.append(f"your {sector} tilt {tilt:+.1f} shifts score {0.20 * tilt:+.2f}")
        if sym in p.favorite_symbols:
            score += 0.10
            why.append("on your favourites list (+0.10)")
        score += 0.10 * trend.score

        defensive = p.risk_tolerance == "conservative" or p.objective == "preservation"
        if score > 0 and defensive and regime.label == "bear-volatile":
            score *= 0.6
            why.append("market is bear-volatile and your profile is defensive: long conviction cut 40%")
        if score > 0 and p.objective in ("preservation", "income") and trend.vol_20d > 0.30:
            pen = 0.15 * min(1.0, (trend.vol_20d - 0.30) / 0.30)
            score -= pen
            why.append(f"{trend.vol_20d:.0%} volatility is high for a {p.objective} objective (-{pen:.2f})")
        score = float(np.clip(score, -1, 1))

        sign = np.sign(score) or 1.0
        agree = sum(v.weight for v in votes if np.sign(v.signal) == sign) / tot_w
        evid = sum(v.weight * max(0.0, v.oos_sharpe) for v in votes) / tot_w
        confidence = float(np.clip(0.35 * abs(score) + 0.40 * agree + 0.25 * min(1.0, evid / 1.0), 0, 1))

        # Sizing: volatility target per slot, capped, scaled by conviction.
        price, atr = trend.price, trend.atr_14
        slots = max(1, account.max_positions)
        vol = max(trend.vol_20d, 0.05)
        weight = min(p.max_position_pct, p.target_portfolio_vol / math.sqrt(slots) / vol)
        weight *= 0.5 + 0.5 * min(1.0, abs(score))
        target_qty_long = math.floor(equity * weight / price) if price > 0 else 0

        thr = p.entry_threshold
        actionable = confidence >= p.min_confidence
        target = held
        if sym in p.avoid_symbols:
            action = "SELL" if held > 0 else "COVER" if held < 0 else "AVOID"
            target = 0
            why.insert(0, "on your avoid list")
        elif score >= thr and actionable:
            if held < 0:
                action, target = "COVER", 0
            elif held == 0:
                action, target = "BUY", target_qty_long
            elif held < 0.75 * target_qty_long:
                action, target = "ADD", target_qty_long
            elif held > 1.5 * target_qty_long:
                action, target = "TRIM", target_qty_long
            else:
                action = "HOLD"
        elif score <= -thr:
            if held > 0:
                action, target = "SELL", 0
            elif held == 0 and allow_short and actionable:
                action, target = "SHORT", -target_qty_long
            elif held < 0:
                action = "HOLD"
            else:
                action = "AVOID"
        elif held > 0 and score < 0:
            action = "HOLD"
            why.append("signals have turned negative but not decisively: tighten stop or reduce")
        elif held != 0:
            action = "HOLD"
        else:
            action = "WATCH" if score > 0 else "AVOID"
            if score >= thr and not actionable:
                why.append(f"bullish but confidence {confidence:.0%} is below your {p.min_confidence:.0%} minimum")

        order_qty = target - held if action in ACTIONS_THAT_TRADE else 0.0
        if action in ("BUY", "ADD", "TRIM", "SHORT") and target == 0:
            action, order_qty = "WATCH", 0.0  # position too small for one share

        side = 1 if (target if order_qty else held) >= 0 else -1
        stop = tp = None
        if atr and not np.isnan(atr) and action not in ("SELL", "COVER", "AVOID", "WATCH"):
            stop = round(price - side * p.stop_atr_mult * atr, 2)
            tp = round(price + side * p.stop_atr_mult * p.reward_risk * atr, 2)

        bulls = [v for v in votes if v.signal > 0]
        bears = [v for v in votes if v.signal < 0]
        flat = len(votes) - len(bulls) - len(bears)
        lead = [f"{len(votes)} strategies: {len(bulls)} long, {flat} flat, {len(bears)} short; "
                f"weighted vote {raw:+.2f} -> score {score:+.2f}",
                f"trend: {trend.label} (3m {trend.ret_3m:+.1%}, 12m {trend.ret_12m:+.1%}"
                + (f", {trend.rel_strength_3m:+.1%} vs {self.cfg.data.benchmark}" if trend.rel_strength_3m is not None else "")
                + ")"]
        best = max(votes, key=lambda v: v.weight)
        lead.append(f"most trusted here: {best.strategy} (out-of-sample Sharpe {best.oos_sharpe:+.2f}"
                    + (f", {best.regime_sharpe:+.2f} in {regime.label} markets" if best.regime_sharpe is not None else "")
                    + f") - {best.explanation}")
        fresh = [v.strategy for v in votes if v.fresh and v.signal != 0]
        if fresh:
            lead.append(f"fresh signal in the last 3 bars from: {', '.join(fresh)}")

        return Recommendation(
            symbol=sym, sector=sector, action=action, score=round(score, 3), confidence=round(confidence, 3),
            price=round(price, 4), current_qty=held, target_qty=target, order_qty=order_qty,
            target_weight=round(weight if target else 0.0, 4), stop=stop, take_profit=tp,
            trend=trend.to_dict(), votes=votes, rationale=lead + why,
        )
