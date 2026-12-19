"""Configuration: data settings, the trader's profile (bias/objectives) and accounts."""
from __future__ import annotations

import json
import tomllib
from dataclasses import asdict, dataclass, field, fields
from pathlib import Path

RISK_DEFAULTS = {
    #               max_pos  port_vol  min_conf  entry_thr  stop_atr
    "conservative": (0.06, 0.10, 0.62, 0.30, 2.0),
    "moderate": (0.10, 0.15, 0.55, 0.20, 2.5),
    "aggressive": (0.18, 0.25, 0.48, 0.12, 3.0),
}
OBJECTIVES = ("growth", "income", "preservation", "balanced")
HORIZONS = ("day", "swing", "position", "long")


@dataclass
class DataConfig:
    provider: str = "yahoo"
    benchmark: str = "SPY"
    lookback_years: float = 6
    csv_dir: str = "data"
    cost_bps: float = 5.0
    oos_fraction: float = 0.3


@dataclass
class Profile:
    risk_tolerance: str = "moderate"
    objective: str = "growth"
    horizon: str = "swing"
    market_bias: float = 0.0
    allow_short: bool = False
    favorite_symbols: list[str] = field(default_factory=list)
    avoid_symbols: list[str] = field(default_factory=list)
    sector_tilts: dict[str, float] = field(default_factory=dict)
    max_position_pct: float | None = None
    target_portfolio_vol: float | None = None
    min_confidence: float | None = None

    def __post_init__(self) -> None:
        if self.risk_tolerance not in RISK_DEFAULTS:
            raise ValueError(f"risk_tolerance must be one of {list(RISK_DEFAULTS)}")
        if self.objective not in OBJECTIVES:
            raise ValueError(f"objective must be one of {OBJECTIVES}")
        if self.horizon not in HORIZONS:
            raise ValueError(f"horizon must be one of {HORIZONS}")
        self.market_bias = max(-1.0, min(1.0, float(self.market_bias)))
        self.favorite_symbols = [s.upper() for s in self.favorite_symbols]
        self.avoid_symbols = [s.upper() for s in self.avoid_symbols]
        self.sector_tilts = {k: max(-1.0, min(1.0, float(v))) for k, v in self.sector_tilts.items()}
        d = RISK_DEFAULTS[self.risk_tolerance]
        if self.max_position_pct is None:
            self.max_position_pct = d[0]
        if self.target_portfolio_vol is None:
            self.target_portfolio_vol = d[1]
        if self.min_confidence is None:
            self.min_confidence = d[2]

    @property
    def entry_threshold(self) -> float:
        return RISK_DEFAULTS[self.risk_tolerance][3]

    @property
    def stop_atr_mult(self) -> float:
        return RISK_DEFAULTS[self.risk_tolerance][4]

    @property
    def reward_risk(self) -> float:
        return {"day": 1.5, "swing": 2.0, "position": 2.5, "long": 3.0}[self.horizon]

    def to_dict(self) -> dict:
        return asdict(self)


@dataclass
class AccountConfig:
    name: str
    mode: str = "paper"  # paper | cash
    broker: str = "sim"  # sim | alpaca
    starting_cash: float = 100_000.0
    strategies: list[str] = field(default_factory=lambda: ["sma_cross", "momentum"])
    universe: list[str] = field(default_factory=lambda: ["SPY"])
    auto_execute: bool = False
    max_positions: int = 8
    max_order_value: float | None = None
    max_daily_loss_pct: float | None = None
    key_env: str = "ALPACA_KEY_ID"
    secret_env: str = "ALPACA_SECRET_KEY"

    def __post_init__(self) -> None:
        if self.mode not in ("paper", "cash"):
            raise ValueError(f"account {self.name}: mode must be 'paper' or 'cash'")
        if self.broker not in ("sim", "alpaca"):
            raise ValueError(f"account {self.name}: broker must be 'sim' or 'alpaca'")
        if self.mode == "cash" and self.broker == "sim":
            raise ValueError(
                f"account {self.name}: a cash account trades real money and needs a real broker "
                "(broker = \"alpaca\"). Use mode = \"paper\" for simulation."
            )
        self.universe = [s.upper() for s in self.universe]

    @property
    def is_live(self) -> bool:
        return self.mode == "cash"


@dataclass
class Config:
    data: DataConfig
    profile: Profile
    accounts: list[AccountConfig]
    sectors: dict[str, str]
    state_dir: Path
    path: Path | None = None

    def account(self, name: str) -> AccountConfig:
        for a in self.accounts:
            if a.name == name:
                return a
        raise KeyError(f"no account named {name!r}; have {[a.name for a in self.accounts]}")

    # Profile overrides saved from the dashboard -------------------------------
    @property
    def profile_override_path(self) -> Path:
        return self.state_dir / "profile.json"

    def save_profile(self, updates: dict) -> Profile:
        merged = {**self.profile.to_dict(), **updates}
        # Re-derive risk-based defaults when risk tolerance changes, unless set explicitly.
        if "risk_tolerance" in updates:
            for k in ("max_position_pct", "target_portfolio_vol", "min_confidence"):
                if k not in updates:
                    merged[k] = None
        self.profile = _build(Profile, merged)
        self.state_dir.mkdir(parents=True, exist_ok=True)
        overrides = {}
        if self.profile_override_path.exists():
            overrides = json.loads(self.profile_override_path.read_text())
        overrides.update(updates)
        self.profile_override_path.write_text(json.dumps(overrides, indent=2))
        return self.profile


def _build(cls, raw: dict):
    names = {f.name for f in fields(cls)}
    unknown = set(raw) - names
    if unknown:
        raise ValueError(f"unknown {cls.__name__} keys: {sorted(unknown)}")
    return cls(**raw)


def load_config(path: str | Path | None = None, provider: str | None = None) -> Config:
    """Load a TOML config. Falls back to the bundled example when no file exists."""
    candidates = [Path(path)] if path else [Path("tradedesk.toml")]
    cfg_path = next((p for p in candidates if p.exists()), None)
    if path and cfg_path is None:
        raise FileNotFoundError(path)
    if cfg_path is None:
        cfg_path = Path(__file__).with_name("example.toml")
    raw = tomllib.loads(cfg_path.read_text())

    base = cfg_path.parent if cfg_path.name != "example.toml" else Path.cwd()
    state_dir = Path(raw.get("state_dir", "state"))
    if not state_dir.is_absolute():
        state_dir = base / state_dir

    data = _build(DataConfig, raw.get("data", {}))
    if provider:
        data.provider = provider
    if not Path(data.csv_dir).is_absolute():
        data.csv_dir = str(base / data.csv_dir)

    profile_raw = dict(raw.get("profile", {}))
    override = state_dir / "profile.json"
    if override.exists():
        profile_raw.update(json.loads(override.read_text()))
    profile = _build(Profile, profile_raw)

    accounts = [_build(AccountConfig, a) for a in raw.get("accounts", [])]
    names = [a.name for a in accounts]
    if len(set(names)) != len(names):
        raise ValueError("account names must be unique")
    sectors = {k.upper(): v for k, v in raw.get("sectors", {}).items()}
    return Config(data, profile, accounts, sectors, state_dir, cfg_path)
