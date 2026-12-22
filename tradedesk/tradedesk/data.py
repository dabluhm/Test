"""Market data providers. All return daily OHLCV with a DatetimeIndex and lowercase columns."""
from __future__ import annotations

import json
import os
import time
import urllib.parse
import urllib.request
import zlib
from datetime import date, timedelta
from pathlib import Path

import numpy as np
import pandas as pd

COLUMNS = ["open", "high", "low", "close", "volume"]


class DataError(RuntimeError):
    pass


class DataProvider:
    name = "base"
    is_synthetic = False

    def __init__(self, ttl_seconds: int = 900) -> None:
        self._cache: dict[tuple, tuple[float, pd.DataFrame]] = {}
        self.ttl = ttl_seconds

    def history(self, symbol: str, years: float = 6) -> pd.DataFrame:
        key = (symbol.upper(), years)
        hit = self._cache.get(key)
        if hit and time.time() - hit[0] < self.ttl:
            return hit[1]
        df = self._fetch(symbol.upper(), date.today() - timedelta(days=int(365.25 * years)), date.today())
        df = _normalise(df, symbol)
        self._cache[key] = (time.time(), df)
        return df

    def _fetch(self, symbol: str, start: date, end: date) -> pd.DataFrame:  # pragma: no cover
        raise NotImplementedError


def _normalise(df: pd.DataFrame, symbol: str) -> pd.DataFrame:
    if df is None or df.empty:
        raise DataError(f"no data for {symbol}")
    df = df.rename(columns=str.lower)
    missing = [c for c in COLUMNS if c not in df.columns]
    if missing:
        raise DataError(f"{symbol}: missing columns {missing}")
    df = df[COLUMNS].astype(float)
    df.index = pd.to_datetime(df.index).tz_localize(None) if getattr(df.index, "tz", None) else pd.to_datetime(df.index)
    df = df[~df.index.duplicated(keep="last")].sort_index().dropna(subset=["close"])
    if len(df) < 60:
        raise DataError(f"{symbol}: only {len(df)} bars, need at least 60")
    return df


class SyntheticProvider(DataProvider):
    """Deterministic regime-switching random walks, seeded by symbol. For demos and tests only."""

    name = "synthetic"
    is_synthetic = True

    def __init__(self, seed: int = 7, end: date | None = None, **kw) -> None:
        super().__init__(**kw)
        self.seed = seed
        self.end = end

    # Always generate the same fixed span, then slice: a given date's price never depends on when you ask.
    EPOCH, ANCHOR, HORIZON = date(2000, 1, 3), date(2023, 1, 3), date(2040, 12, 31)

    def _fetch(self, symbol: str, start: date, end: date) -> pd.DataFrame:
        end = self.end or end
        idx = pd.bdate_range(self.EPOCH, self.HORIZON)
        n = len(idx)
        rng = np.random.default_rng(zlib.crc32(symbol.encode()) ^ self.seed)
        base_vol = rng.uniform(0.14, 0.45) / np.sqrt(252)
        drift, vol_mult = np.empty(n), np.empty(n)
        i = 0
        while i < n:  # regimes of 2-12 months
            length = int(rng.integers(40, 250))
            drift[i : i + length] = rng.normal(0.10, 0.30) / 252
            vol_mult[i : i + length] = rng.choice([0.7, 1.0, 1.6], p=[0.35, 0.45, 0.20])
            i += length
        rets = drift + base_vol * vol_mult * rng.standard_t(5, n) / np.sqrt(5 / 3)
        path = np.exp(np.cumsum(rets))
        anchor = idx.searchsorted(pd.Timestamp(self.ANCHOR))  # scale so the price there is a plausible level
        close = float(rng.uniform(20, 400)) * path / path[anchor]
        spread = np.abs(rng.normal(0, base_vol, n)) * close
        open_ = close * np.exp(rng.normal(0, base_vol / 2, n))
        high = np.maximum(open_, close) + spread
        low = np.minimum(open_, close) - spread
        vol = rng.lognormal(15, 0.4, n)
        df = pd.DataFrame({"open": open_, "high": high, "low": low, "close": close, "volume": vol}, index=idx)
        return df[(df.index >= pd.Timestamp(start)) & (df.index <= pd.Timestamp(end))]


class CSVProvider(DataProvider):
    name = "csv"

    def __init__(self, directory: str | Path, **kw) -> None:
        super().__init__(**kw)
        self.dir = Path(directory)

    def _fetch(self, symbol: str, start: date, end: date) -> pd.DataFrame:
        path = self.dir / f"{symbol}.csv"
        if not path.exists():
            raise DataError(f"{path} not found")
        df = pd.read_csv(path)
        date_col = next((c for c in df.columns if c.lower() in ("date", "datetime", "timestamp")), df.columns[0])
        df = df.set_index(pd.to_datetime(df.pop(date_col)))
        return df[(df.index >= pd.Timestamp(start)) & (df.index <= pd.Timestamp(end))]


class YahooProvider(DataProvider):
    name = "yahoo"

    def _fetch(self, symbol: str, start: date, end: date) -> pd.DataFrame:
        try:
            import yfinance as yf
        except ImportError as e:
            raise DataError('yahoo provider needs yfinance: pip install "tradedesk[yahoo]"') from e
        df = yf.download(symbol, start=start, end=end + timedelta(days=1), auto_adjust=True, progress=False)
        if isinstance(df.columns, pd.MultiIndex):
            df.columns = df.columns.get_level_values(0)
        return df


class AlpacaDataProvider(DataProvider):
    name = "alpaca"
    URL = "https://data.alpaca.markets/v2/stocks/{symbol}/bars"

    def __init__(self, key_env: str = "ALPACA_KEY_ID", secret_env: str = "ALPACA_SECRET_KEY", feed: str = "iex", **kw):
        super().__init__(**kw)
        self.key, self.secret, self.feed = os.environ.get(key_env), os.environ.get(secret_env), feed
        if not (self.key and self.secret):
            raise DataError(f"alpaca data needs {key_env} and {secret_env} in the environment")

    def _fetch(self, symbol: str, start: date, end: date) -> pd.DataFrame:
        rows, token = [], None
        while True:
            q = {"timeframe": "1Day", "start": start.isoformat(), "adjustment": "all", "feed": self.feed, "limit": 10000}
            if token:
                q["page_token"] = token
            req = urllib.request.Request(
                self.URL.format(symbol=symbol) + "?" + urllib.parse.urlencode(q),
                headers={"APCA-API-KEY-ID": self.key, "APCA-API-SECRET-KEY": self.secret},
            )
            with urllib.request.urlopen(req, timeout=30) as r:
                payload = json.load(r)
            rows += payload.get("bars") or []
            token = payload.get("next_page_token")
            if not token:
                break
        df = pd.DataFrame(rows)
        if df.empty:
            return df
        df = df.rename(columns={"t": "date", "o": "open", "h": "high", "l": "low", "c": "close", "v": "volume"})
        return df.set_index(pd.to_datetime(df["date"]).dt.tz_localize(None).dt.normalize())


def make_provider(cfg) -> DataProvider:
    p = cfg.data.provider
    if p == "synthetic":
        return SyntheticProvider()
    if p == "csv":
        return CSVProvider(cfg.data.csv_dir)
    if p == "yahoo":
        return YahooProvider()
    if p == "alpaca":
        return AlpacaDataProvider()
    raise ValueError(f"unknown data provider {p!r}")
