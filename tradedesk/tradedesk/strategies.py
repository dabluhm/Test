"""Trading strategies. Each maps daily bars to a target exposure series in [-1, 1].

A value at bar t is decided with data up to and including bar t's close.
Negative values are short signals; long-only accounts treat them as "be flat".
"""
from __future__ import annotations

import numpy as np
import pandas as pd

from . import indicators as ind


class Strategy:
    name = ""
    style = ""  # trend | momentum | mean_reversion | breakout
    description = ""
    defaults: dict = {}

    def __init__(self, **params) -> None:
        unknown = set(params) - set(self.defaults)
        if unknown:
            raise ValueError(f"{self.name}: unknown params {sorted(unknown)}")
        self.params = {**self.defaults, **params}

    @property
    def warmup(self) -> int:
        """Bars needed before the first meaningful signal."""
        return 1

    def positions(self, df: pd.DataFrame) -> pd.Series:  # pragma: no cover
        raise NotImplementedError

    def explain(self, df: pd.DataFrame) -> str:  # pragma: no cover
        raise NotImplementedError

    def __repr__(self) -> str:
        return f"{self.name}({', '.join(f'{k}={v}' for k, v in self.params.items())})"


def _hold_state(enter_long, exit_long, enter_short, exit_short, max_hold: int | None) -> np.ndarray:
    """Run a simple long/short/flat state machine over boolean arrays."""
    n = len(enter_long)
    out = np.zeros(n)
    state, held = 0, 0
    for i in range(n):
        if state == 1 and (exit_long[i] or (max_hold and held >= max_hold)):
            state = 0
        elif state == -1 and (exit_short[i] or (max_hold and held >= max_hold)):
            state = 0
        if state == 0:
            if enter_long[i]:
                state, held = 1, 0
            elif enter_short[i]:
                state, held = -1, 0
        held += 1 if state else 0
        out[i] = state
    return out


class SMACross(Strategy):
    name, style = "sma_cross", "trend"
    description = "Long when the fast moving average is above the slow one, short/flat below."
    defaults = {"fast": 50, "slow": 200}

    @property
    def warmup(self):
        return self.params["slow"]

    def positions(self, df):
        f, s = ind.sma(df["close"], self.params["fast"]), ind.sma(df["close"], self.params["slow"])
        return pd.Series(np.where(s.isna(), 0.0, np.where(f > s, 1.0, -1.0)), index=df.index)

    def explain(self, df):
        p = self.params
        f, s = ind.sma(df["close"], p["fast"]).iloc[-1], ind.sma(df["close"], p["slow"]).iloc[-1]
        return f"{p['fast']}d avg {f:,.2f} is {'above' if f > s else 'below'} {p['slow']}d avg {s:,.2f}"


class MACDTrend(Strategy):
    name, style = "macd_trend", "trend"
    description = "MACD above its signal line while price is above the 100-day EMA (mirror for shorts)."
    defaults = {"fast": 12, "slow": 26, "signal": 9, "filter": 100}

    @property
    def warmup(self):
        return max(self.params["filter"], self.params["slow"] + self.params["signal"])

    def positions(self, df):
        p = self.params
        line, sig = ind.macd(df["close"], p["fast"], p["slow"], p["signal"])
        flt = ind.ema(df["close"], p["filter"])
        up = (line > sig) & (df["close"] > flt)
        dn = (line < sig) & (df["close"] < flt)
        return pd.Series(np.where(up, 1.0, np.where(dn, -1.0, 0.0)), index=df.index)

    def explain(self, df):
        p = self.params
        line, sig = ind.macd(df["close"], p["fast"], p["slow"], p["signal"])
        flt = ind.ema(df["close"], p["filter"]).iloc[-1]
        c = df["close"].iloc[-1]
        return (f"MACD {'above' if line.iloc[-1] > sig.iloc[-1] else 'below'} signal; "
                f"price {'above' if c > flt else 'below'} {p['filter']}d EMA")


class Momentum(Strategy):
    name, style = "momentum", "momentum"
    description = "Time-series momentum: follow the sign of the lookback return, skipping the most recent days."
    defaults = {"lookback": 126, "skip": 5, "min_abs_return": 0.02}

    @property
    def warmup(self):
        return self.params["lookback"]

    def _ret(self, close):
        p = self.params
        return close.shift(p["skip"]) / close.shift(p["lookback"]) - 1

    def positions(self, df):
        r = self._ret(df["close"])
        m = self.params["min_abs_return"]
        return pd.Series(np.where(r > m, 1.0, np.where(r < -m, -1.0, 0.0)), index=df.index)

    def explain(self, df):
        r = self._ret(df["close"]).iloc[-1]
        return f"{self.params['lookback']}d return (ex last {self.params['skip']}d) is {r:+.1%}"


class RSIReversion(Strategy):
    name, style = "rsi_reversion", "mean_reversion"
    description = "Buy oversold dips (RSI) inside an uptrend, exit on recovery; mirror for shorts in downtrends."
    defaults = {"period": 14, "entry": 30, "exit": 55, "trend": 200, "max_hold": 20}

    @property
    def warmup(self):
        return self.params["trend"]

    def positions(self, df):
        p = self.params
        r = ind.rsi(df["close"], p["period"]).to_numpy()
        t = ind.sma(df["close"], p["trend"]).to_numpy()
        c = df["close"].to_numpy()
        with np.errstate(invalid="ignore"):
            out = _hold_state(
                (r < p["entry"]) & (c > t), r > p["exit"],
                (r > 100 - p["entry"]) & (c < t), r < 100 - p["exit"], p["max_hold"],
            )
        return pd.Series(out, index=df.index)

    def explain(self, df):
        p = self.params
        r = ind.rsi(df["close"], p["period"]).iloc[-1]
        t = ind.sma(df["close"], p["trend"]).iloc[-1]
        return f"RSI({p['period']}) {r:.0f}; price {'above' if df['close'].iloc[-1] > t else 'below'} {p['trend']}d avg"


class BollingerReversion(Strategy):
    name, style = "bollinger_reversion", "mean_reversion"
    description = "Fade closes outside the Bollinger bands, exit at the middle band."
    defaults = {"period": 20, "k": 2.0, "max_hold": 15}

    @property
    def warmup(self):
        return self.params["period"]

    def positions(self, df):
        p = self.params
        mid, up, lo = ind.bollinger(df["close"], p["period"], p["k"])
        c = df["close"]
        with np.errstate(invalid="ignore"):
            out = _hold_state(
                (c < lo).to_numpy(), (c >= mid).to_numpy(),
                (c > up).to_numpy(), (c <= mid).to_numpy(), p["max_hold"],
            )
        return pd.Series(out, index=df.index)

    def explain(self, df):
        mid, up, lo = ind.bollinger(df["close"], self.params["period"], self.params["k"])
        c = df["close"].iloc[-1]
        z = (c - mid.iloc[-1]) / ((up.iloc[-1] - mid.iloc[-1]) / self.params["k"])
        return f"close is {z:+.1f} std devs from its {self.params['period']}d mean"


class DonchianBreakout(Strategy):
    name, style = "donchian_breakout", "breakout"
    description = "Enter on a close beyond the N-day high/low channel, exit on the shorter opposite channel."
    defaults = {"entry": 55, "exit": 20}

    @property
    def warmup(self):
        return self.params["entry"] + 1

    def positions(self, df):
        p = self.params
        hi_e, lo_e = ind.donchian(df, p["entry"])
        hi_x, lo_x = ind.donchian(df, p["exit"])
        c = df["close"]
        with np.errstate(invalid="ignore"):
            out = _hold_state(
                (c > hi_e).to_numpy(), (c < lo_x).to_numpy(),
                (c < lo_e).to_numpy(), (c > hi_x).to_numpy(), None,
            )
        return pd.Series(out, index=df.index)

    def explain(self, df):
        hi, lo = ind.donchian(df, self.params["entry"])
        c = df["close"].iloc[-1]
        return f"close {c:,.2f} vs {self.params['entry']}d channel {lo.iloc[-1]:,.2f}-{hi.iloc[-1]:,.2f}"


REGISTRY: dict[str, type[Strategy]] = {
    cls.name: cls for cls in (SMACross, MACDTrend, Momentum, RSIReversion, BollingerReversion, DonchianBreakout)
}


def get_strategy(spec: str | dict) -> Strategy:
    """'sma_cross' or {'name': 'sma_cross', 'fast': 20, 'slow': 100}."""
    if isinstance(spec, str):
        name, params = spec, {}
    else:
        params = dict(spec)
        name = params.pop("name")
    if name not in REGISTRY:
        raise KeyError(f"unknown strategy {name!r}; available: {sorted(REGISTRY)}")
    return REGISTRY[name](**params)
