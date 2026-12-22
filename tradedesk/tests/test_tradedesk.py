import json
from pathlib import Path

import numpy as np
import pandas as pd
import pytest

from tradedesk import indicators as ind
from tradedesk.backtest import analyze, run_backtest, trade_returns
from tradedesk.brokers import BrokerError
from tradedesk.brokers.sim import SimBroker
from tradedesk.config import AccountConfig, load_config
from tradedesk.data import SyntheticProvider
from tradedesk.engine import LIVE_ENV, Engine
from tradedesk.strategies import REGISTRY, get_strategy


def make_cfg(tmp_path: Path, extra_profile: str = "", accounts: str | None = None):
    accounts = accounts or """
[[accounts]]
name = "p"
mode = "paper"
broker = "sim"
starting_cash = 100000
strategies = ["sma_cross", "momentum", "donchian_breakout"]
universe = ["SPY", "AAA", "BBB", "CCC"]
max_positions = 3
"""
    path = tmp_path / "tradedesk.toml"
    path.write_text(f"""
state_dir = "state"
[data]
provider = "synthetic"
benchmark = "SPY"
lookback_years = 5
[profile]
risk_tolerance = "moderate"
objective = "growth"
horizon = "swing"
{extra_profile}
{accounts}
""")
    return load_config(path)


def trending(n=400, drift=0.001):
    idx = pd.bdate_range("2022-01-03", periods=n)
    c = 100 * np.exp(np.cumsum(np.full(n, drift)))
    return pd.DataFrame({"open": c, "high": c * 1.01, "low": c * 0.99, "close": c, "volume": 1e6}, index=idx)


# ---------------------------------------------------------------- indicators / strategies
def test_rsi_bounds_and_uptrend():
    r = ind.rsi(trending()["close"])
    assert r.dropna().between(0, 100).all()
    assert r.iloc[-1] == 100  # only up days


def test_strategies_are_causal():
    """A signal at bar t must not change when future bars are appended."""
    df = SyntheticProvider().history("XYZ", 5)
    for name in REGISTRY:
        s = get_strategy(name)
        full = s.positions(df)
        cut = s.positions(df.iloc[:-50])
        pd.testing.assert_series_equal(full.iloc[:-50], cut, check_names=False, obj=name)
        assert full.between(-1, 1).all()


def test_sma_cross_long_in_uptrend():
    pos = get_strategy("sma_cross").positions(trending())
    assert pos.iloc[-1] == 1 and pos.iloc[:199].eq(0).all()


def test_synthetic_prices_stable_across_days():
    """Running on a later day must not rewrite earlier prices (held positions would be revalued wrongly)."""
    from datetime import date
    a = SyntheticProvider(end=date(2026, 12, 19)).history("JPM", 5)
    b = SyntheticProvider(end=date(2026, 12, 22)).history("JPM", 5)
    common = a.index.intersection(b.index)
    assert len(common) > 1000
    pd.testing.assert_frame_equal(a.loc[common], b.loc[common])


def test_unknown_strategy_and_params():
    with pytest.raises(KeyError):
        get_strategy("nope")
    with pytest.raises(ValueError):
        get_strategy({"name": "sma_cross", "bogus": 1})


# ---------------------------------------------------------------- backtest
def test_backtest_no_lookahead_and_costs():
    df = trending(300, 0.002)
    always_long = pd.Series(1.0, index=df.index)
    bt = run_backtest(df, always_long, cost_bps=0)
    # First bar earns nothing (position taken at its close); then matches buy & hold.
    assert bt.returns.iloc[0] == 0
    assert bt.equity.iloc[-1] == pytest.approx(df.close.iloc[-1] / df.close.iloc[0])
    with_cost = run_backtest(df, always_long, cost_bps=10)
    assert with_cost.equity.iloc[-1] < bt.equity.iloc[-1]


def test_long_only_clips_shorts():
    df = trending(300, -0.002)
    short = pd.Series(-1.0, index=df.index)
    assert run_backtest(df, short, allow_short=False).metrics["exposure"] == 0
    assert run_backtest(df, short, allow_short=True, cost_bps=0).metrics["total_return"] > 0


def test_trade_returns():
    r = pd.Series([0.1, 0.1, 0.0, -0.1, 0.05])
    h = pd.Series([1, 1, 0, 1, -1])
    out = trade_returns(r, h)
    assert out == pytest.approx([0.21, -0.1, 0.05])


def test_analyze_reports_oos_and_regimes():
    p = SyntheticProvider()
    df = p.history("XYZ", 5)
    labels = pd.Series(np.where(np.arange(len(df)) % 2, "bull-calm", "bear-calm"), index=df.index)
    rep = analyze(get_strategy("momentum"), df, labels)
    assert set(rep.by_regime) == {"bull-calm", "bear-calm"}
    assert rep.in_sample["days"] > rep.out_of_sample["days"] > 0


# ---------------------------------------------------------------- config
def test_cash_account_requires_real_broker():
    with pytest.raises(ValueError, match="real broker"):
        AccountConfig(name="x", mode="cash", broker="sim")


def test_profile_defaults_follow_risk(tmp_path):
    cfg = make_cfg(tmp_path, "market_bias = 0.5")
    assert cfg.profile.max_position_pct == 0.10
    cfg.save_profile({"risk_tolerance": "aggressive"})
    assert cfg.profile.max_position_pct == 0.18
    again = load_config(cfg.path)
    assert again.profile.risk_tolerance == "aggressive" and again.profile.market_bias == 0.5


# ---------------------------------------------------------------- recommender
def test_bias_and_avoid_list_shift_recommendations(tmp_path):
    cfg = make_cfg(tmp_path)
    eng = Engine(cfg, SyntheticProvider())
    acct = cfg.account("p")
    base = {r.symbol: r for r in eng.recommender.recommend(acct, {}, 100000, 100000).recommendations}

    cfg.save_profile({"market_bias": 1.0, "avoid_symbols": ["AAA"]})
    bull = {r.symbol: r for r in eng.recommender.recommend(acct, {"AAA": 10}, 100000, 100000).recommendations}
    for s in ("SPY", "BBB", "CCC"):
        assert bull[s].score >= base[s].score
    assert bull["AAA"].action == "SELL" and bull["AAA"].order_qty == -10


def test_recommendation_sizing_respects_caps(tmp_path):
    cfg = make_cfg(tmp_path, "market_bias = 1.0\nmax_position_pct = 0.05")
    eng = Engine(cfg, SyntheticProvider())
    for r in eng.recommender.recommend(cfg.account("p"), {}, 100000, 100000).recommendations:
        assert r.target_weight <= 0.05 + 1e-9
        if r.action == "BUY":
            assert r.order_qty * r.price <= 100000 * 0.05 + r.price
            assert r.stop < r.price < r.take_profit
            assert r.rationale


# ---------------------------------------------------------------- brokers / engine
def test_sim_broker_ledger(tmp_path):
    b = SimBroker(tmp_path / "a.json", 1000, slippage_bps=0)
    b.submit("X", 5, 100)
    b.submit("X", -2, 110)
    snap = b.snapshot({"X": 120})
    assert snap.cash == pytest.approx(1000 - 500 + 220)
    assert snap.positions["X"].qty == 3 and snap.equity == pytest.approx(720 + 360)
    assert b.history()[0]["realized_pnl"] == pytest.approx(20)
    with pytest.raises(BrokerError):
        b.submit("X", -10, 100)  # no shorting
    with pytest.raises(BrokerError):
        b.submit("Y", 100, 100)  # insufficient cash
    assert SimBroker(tmp_path / "a.json", 0).snapshot({}).positions["X"].qty == 3  # persisted


def test_paper_run_executes_and_journals(tmp_path):
    cfg = make_cfg(tmp_path, "market_bias = 1.0")
    eng = Engine(cfg, SyntheticProvider())
    rep = eng.run(cfg.account("p"), execute=True)
    assert rep.executed
    filled = [o for o in rep.orders if o.status == "filled"]
    held = eng.broker(cfg.account("p")).snapshot({}).positions
    assert {o.symbol for o in filled if o.qty > 0} <= set(held)
    assert len(held) <= 3
    j = eng.journal("p")
    assert j and j[0]["executed"]


def test_kill_switch_blocks_orders(tmp_path):
    cfg = make_cfg(tmp_path, "market_bias = 1.0")
    eng = Engine(cfg, SyntheticProvider())
    cfg.state_dir.mkdir(parents=True, exist_ok=True)
    (cfg.state_dir / "STOP").touch()
    rep = eng.run(cfg.account("p"), execute=True)
    assert not rep.executed and any("kill switch" in n for n in rep.notes)


class FakeLive:
    live = True

    def __init__(self):
        self.sent = []

    def snapshot(self, prices):
        from tradedesk.brokers import AccountSnapshot
        return AccountSnapshot(5000, 5000, 5000, {})

    def submit(self, symbol, qty, ref_price, note=""):
        self.sent.append((symbol, qty))
        return {"status": "accepted"}


def _live_engine(tmp_path, monkeypatch, provider):
    cfg = make_cfg(tmp_path, "market_bias = 1.0\nallow_short = true", accounts="""
[[accounts]]
name = "live"
mode = "cash"
broker = "alpaca"
strategies = ["sma_cross", "momentum"]
universe = ["SPY", "AAA", "BBB", "CCC"]
max_order_value = 1000
""")
    eng = Engine(cfg, provider)
    fake = FakeLive()
    monkeypatch.setattr(eng, "broker", lambda a: fake)
    return cfg, eng, fake


class RealLookingProvider(SyntheticProvider):
    is_synthetic = False


def test_live_needs_env_and_confirm(tmp_path, monkeypatch):
    cfg, eng, fake = _live_engine(tmp_path, monkeypatch, RealLookingProvider())
    acct = cfg.account("live")
    monkeypatch.delenv(LIVE_ENV, raising=False)
    assert not eng.run(acct, execute=True, confirm=True).executed
    monkeypatch.setenv(LIVE_ENV, "yes")
    assert not eng.run(acct, execute=True, confirm=False).executed
    assert fake.sent == []
    rep = eng.run(acct, execute=True, confirm=True)
    assert rep.executed
    for sym, qty in fake.sent:
        o = next(o for o in rep.orders if o.symbol == sym)
        assert qty > 0, "cash accounts never short"
        assert qty * o.ref_price <= 1000 + 1e-6


def test_live_refuses_synthetic_data(tmp_path, monkeypatch):
    cfg, eng, fake = _live_engine(tmp_path, monkeypatch, SyntheticProvider())
    monkeypatch.setenv(LIVE_ENV, "yes")
    rep = eng.run(cfg.account("live"), execute=True, confirm=True)
    assert not rep.executed and fake.sent == []


def test_cli_smoke(tmp_path, capsys, monkeypatch):
    from tradedesk.cli import main
    cfg = make_cfg(tmp_path)
    monkeypatch.chdir(tmp_path)
    main(["--config", str(cfg.path), "recommend", "--json"])
    out = json.loads(capsys.readouterr().out)
    assert out["synthetic_data"] and out["recommendations"]
    main(["--config", str(cfg.path), "backtest", "AAA", "-s", "sma_cross"])
    assert "sma_cross" in capsys.readouterr().out
