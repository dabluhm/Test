"""Market regime and per-symbol trend analysis."""
from __future__ import annotations

from dataclasses import asdict, dataclass

import numpy as np
import pandas as pd

from . import indicators as ind

SECTORS = {
    **dict.fromkeys(["AAPL", "MSFT", "NVDA", "AMD", "AVGO", "ORCL", "CRM", "ADBE", "INTC", "CSCO", "QCOM", "TXN",
                     "IBM", "NOW", "PLTR", "MU", "XLK", "SMH", "SOXX"], "Technology"),
    **dict.fromkeys(["GOOGL", "GOOG", "META", "NFLX", "DIS", "T", "VZ", "TMUS", "XLC"], "Communication"),
    **dict.fromkeys(["AMZN", "TSLA", "HD", "MCD", "NKE", "SBUX", "LOW", "BKNG", "XLY"], "Consumer Discretionary"),
    **dict.fromkeys(["PG", "KO", "PEP", "WMT", "COST", "PM", "MO", "CL", "XLP"], "Consumer Staples"),
    **dict.fromkeys(["JPM", "BAC", "WFC", "GS", "MS", "C", "BRK-B", "V", "MA", "AXP", "BLK", "XLF"], "Financials"),
    **dict.fromkeys(["UNH", "JNJ", "LLY", "PFE", "MRK", "ABBV", "TMO", "ABT", "XLV"], "Health Care"),
    **dict.fromkeys(["XOM", "CVX", "COP", "SLB", "EOG", "OXY", "XLE"], "Energy"),
    **dict.fromkeys(["CAT", "BA", "GE", "HON", "UPS", "RTX", "LMT", "DE", "XLI"], "Industrials"),
    **dict.fromkeys(["NEE", "DUK", "SO", "XLU"], "Utilities"),
    **dict.fromkeys(["LIN", "FCX", "NEM", "XLB"], "Materials"),
    **dict.fromkeys(["PLD", "AMT", "O", "XLRE", "VNQ"], "Real Estate"),
    **dict.fromkeys(["SPY", "VOO", "IVV", "VTI", "QQQ", "IWM", "DIA"], "Broad Market"),
    **dict.fromkeys(["TLT", "IEF", "SHY", "AGG", "BND", "LQD", "HYG"], "Bonds"),
    **dict.fromkeys(["GLD", "IAU", "SLV", "USO", "DBC"], "Commodities"),
}


def sector_of(symbol: str, overrides: dict[str, str] | None = None) -> str:
    return (overrides or {}).get(symbol.upper()) or SECTORS.get(symbol.upper(), "Other")


def regime_series(bench: pd.DataFrame) -> pd.Series:
    """Daily label: {bull|bear}-{calm|volatile}. Trend = close vs 200d avg; volatility = 20d vol vs its 1y range."""
    c = bench["close"]
    trend = np.where(c > ind.sma(c, 200), "bull", "bear")
    vol = ind.realized_vol(c, 20)
    pct = vol.rolling(252, min_periods=126).rank(pct=True)
    volat = np.where(pct > 0.7, "volatile", "calm")
    lab = pd.Series([f"{t}-{v}" for t, v in zip(trend, volat)], index=bench.index)
    return lab.where(ind.sma(c, 200).notna() & pct.notna())


@dataclass
class MarketRegime:
    benchmark: str
    label: str
    price: float
    vs_200d: float
    sma50_slope_20d: float
    vol_20d: float
    vol_percentile: float
    drawdown_52w: float
    breadth_above_200d: float | None = None

    @property
    def is_bull(self) -> bool:
        return self.label.startswith("bull")

    @property
    def is_volatile(self) -> bool:
        return self.label.endswith("volatile")

    def summary(self) -> str:
        b = f", {self.breadth_above_200d:.0%} of universe above 200d avg" if self.breadth_above_200d is not None else ""
        return (f"{self.benchmark} {self.label.replace('-', ', ')}: {self.vs_200d:+.1%} vs 200d avg, "
                f"20d vol {self.vol_20d:.0%} ({self.vol_percentile:.0%} pctile), "
                f"{self.drawdown_52w:.1%} from 52w high{b}")

    def to_dict(self) -> dict:
        return {**asdict(self), "summary": self.summary()}


def market_regime(symbol: str, bench: pd.DataFrame) -> tuple[MarketRegime, pd.Series]:
    labels = regime_series(bench)
    c = bench["close"]
    s200, s50 = ind.sma(c, 200), ind.sma(c, 50)
    vol = ind.realized_vol(c, 20)
    pct = vol.rolling(252, min_periods=126).rank(pct=True)
    last = labels.dropna()
    regime = MarketRegime(
        benchmark=symbol,
        label=str(last.iloc[-1]) if len(last) else "unknown",
        price=float(c.iloc[-1]),
        vs_200d=float(c.iloc[-1] / s200.iloc[-1] - 1) if s200.notna().iloc[-1] else 0.0,
        sma50_slope_20d=float(s50.iloc[-1] / s50.iloc[-21] - 1) if len(s50.dropna()) > 21 else 0.0,
        vol_20d=float(vol.iloc[-1]),
        vol_percentile=float(pct.iloc[-1]) if pct.notna().iloc[-1] else 0.5,
        drawdown_52w=float(c.iloc[-1] / c.iloc[-252:].max() - 1),
    )
    return regime, labels


@dataclass
class TrendSnapshot:
    symbol: str
    price: float
    ret_1m: float
    ret_3m: float
    ret_6m: float
    ret_12m: float
    above_50d: bool
    above_200d: bool
    slope_63d: float  # annualised log-price slope
    r2_63d: float  # how clean the trend is
    rel_strength_3m: float | None  # 3m return minus benchmark's
    vol_20d: float
    atr_14: float
    score: float  # -1..1
    label: str

    def to_dict(self) -> dict:
        return asdict(self)


def _ret(c: pd.Series, n: int) -> float:
    return float(c.iloc[-1] / c.iloc[-n - 1] - 1) if len(c) > n else float(c.iloc[-1] / c.iloc[0] - 1)


def trend_snapshot(symbol: str, df: pd.DataFrame, bench: pd.DataFrame | None = None) -> TrendSnapshot:
    c = df["close"]
    s50, s200 = ind.sma(c, 50).iloc[-1], ind.sma(c, 200).iloc[-1]
    above50 = bool(c.iloc[-1] > s50) if not np.isnan(s50) else c.iloc[-1] > c.mean()
    above200 = bool(c.iloc[-1] > s200) if not np.isnan(s200) else above50
    slope, r2 = ind.log_slope(c, 63)
    r1, r3, r6, r12 = _ret(c, 21), _ret(c, 63), _ret(c, 126), _ret(c, 252)
    rs = r3 - _ret(bench["close"], 63) if bench is not None else None
    parts = [
        1 if above50 else -1,
        1 if above200 else -1,
        np.tanh(4 * r3),
        np.tanh(2.5 * r6),
        np.sign(slope) * r2,
    ]
    score = float(np.clip(np.mean(parts), -1, 1))
    label = ("strong uptrend" if score > 0.6 else "uptrend" if score > 0.2 else
             "strong downtrend" if score < -0.6 else "downtrend" if score < -0.2 else "sideways")
    return TrendSnapshot(symbol, float(c.iloc[-1]), r1, r3, r6, r12, above50, above200, slope, r2, rs,
                         float(ind.realized_vol(c, 20).iloc[-1]), float(ind.atr(df, 14).iloc[-1]), score, label)
