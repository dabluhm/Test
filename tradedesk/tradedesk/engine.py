"""Runs an account: recommend -> plan orders -> risk checks -> (optionally) execute -> journal."""
from __future__ import annotations

import json
import math
import os
from dataclasses import asdict, dataclass, field
from datetime import datetime, timezone

from .brokers import Broker, BrokerError, make_broker
from .config import AccountConfig, Config
from .data import DataError, DataProvider
from .recommender import Recommendation, RecommendationSet, Recommender

LIVE_ENV = "TRADEDESK_ALLOW_LIVE"


@dataclass
class PlannedOrder:
    symbol: str
    qty: float  # signed
    ref_price: float
    action: str
    confidence: float
    stop: float | None
    take_profit: float | None
    status: str = "planned"  # planned | submitted | filled | rejected | skipped
    reason: str = ""
    result: dict | None = None


@dataclass
class RunReport:
    account: str
    mode: str
    executed: bool
    recs: RecommendationSet
    orders: list[PlannedOrder] = field(default_factory=list)
    notes: list[str] = field(default_factory=list)

    def to_dict(self) -> dict:
        return {"account": self.account, "mode": self.mode, "executed": self.executed, "notes": self.notes,
                "orders": [asdict(o) for o in self.orders], **{"recommendations": self.recs.to_dict()}}


class Engine:
    def __init__(self, cfg: Config, provider: DataProvider) -> None:
        self.cfg = cfg
        self.provider = provider
        self.recommender = Recommender(cfg, provider)

    @property
    def kill_switch(self):
        return self.cfg.state_dir / "STOP"

    def broker(self, account: AccountConfig) -> Broker:
        return make_broker(account, self.cfg.state_dir, self.cfg.profile.allow_short)

    def _prices(self, symbols) -> dict[str, float]:
        out = {}
        for s in symbols:
            try:
                out[s] = float(self.provider.history(s, self.cfg.data.lookback_years)["close"].iloc[-1])
            except DataError:
                pass
        return out

    def status(self, account: AccountConfig) -> dict:
        broker = self.broker(account)
        held = broker.snapshot({}).positions
        snap = broker.snapshot(self._prices(held))
        return {
            "name": account.name, "mode": account.mode, "broker": account.broker,
            "strategies": account.strategies, "universe": account.universe,
            "cash": snap.cash, "equity": snap.equity, "start_of_day_equity": snap.start_of_day_equity,
            "positions": [asdict(p) | {"market_value": p.market_value, "unrealized_pnl": p.unrealized_pnl}
                          for p in snap.positions.values()],
            "equity_curve": broker.equity_curve(),
        }

    def run(self, account: AccountConfig, execute: bool = False, confirm: bool = False,
            symbols: list[str] | None = None) -> RunReport:
        broker = self.broker(account)
        held_syms = list(broker.snapshot({}).positions)
        snap = broker.snapshot(self._prices(set(held_syms) | set(account.universe)))
        positions = {s: p.qty for s, p in snap.positions.items()}
        recs = self.recommender.recommend(account, positions, snap.equity, snap.cash, symbols)
        report = RunReport(account.name, account.mode, False, recs)

        if recs.synthetic_data:
            report.notes.append("SYNTHETIC DATA: prices are generated, recommendations are for demonstration only")
        report.orders = self._plan(account, recs.actionable(), snap, report.notes)

        want_exec = execute or account.auto_execute
        if not want_exec:
            report.notes.append("dry run: nothing sent (pass --execute, or set auto_execute = true)")
        elif self.kill_switch.exists():
            report.notes.append(f"kill switch {self.kill_switch} present: nothing sent")
        elif account.is_live and recs.synthetic_data:
            report.notes.append("refusing to send live orders based on synthetic data")
        elif account.is_live and os.environ.get(LIVE_ENV) != "yes":
            report.notes.append(f"live account: set {LIVE_ENV}=yes to allow real-money orders")
        elif account.is_live and not confirm:
            report.notes.append("live account: review the orders above, then re-run with --confirm")
        else:
            report.executed = True
            for o in report.orders:
                if o.status != "planned":
                    continue
                try:
                    o.result = broker.submit(o.symbol, o.qty, o.ref_price, note=f"{o.action} conf {o.confidence:.0%}")
                    o.status = o.result.get("status") or "submitted"
                except BrokerError as e:
                    o.status, o.reason = "rejected", str(e)

        self._journal(report)
        return report

    def _plan(self, account: AccountConfig, recs: list[Recommendation], snap, notes: list[str]) -> list[PlannedOrder]:
        orders = [PlannedOrder(r.symbol, r.order_qty, r.price, r.action, r.confidence, r.stop, r.take_profit)
                  for r in recs]
        # Exits first (they free cash and slots), then entries by conviction.
        exits = [o for o in orders if o.action in ("SELL", "TRIM", "COVER")]
        entries = sorted((o for o in orders if o.action in ("BUY", "ADD", "SHORT")), key=lambda o: -o.confidence)

        cash = snap.cash + sum(-o.qty * o.ref_price for o in exits if o.qty < 0)
        open_after_exits = {s for s, p in snap.positions.items() if p.qty != 0} - {
            o.symbol for o in exits if o.action in ("SELL", "COVER")}
        loss_halt = False
        if account.max_daily_loss_pct and snap.start_of_day_equity > 0:
            dd = snap.equity / snap.start_of_day_equity - 1
            if dd <= -account.max_daily_loss_pct:
                loss_halt = True
                notes.append(f"daily loss {dd:.2%} breaches {account.max_daily_loss_pct:.0%} limit: new entries blocked")

        for o in entries:
            if loss_halt:
                o.status, o.reason = "skipped", "daily loss limit"
                continue
            if o.symbol not in open_after_exits and len(open_after_exits) >= account.max_positions:
                o.status, o.reason = "skipped", f"max_positions {account.max_positions} reached"
                continue
            if account.is_live and o.qty < 0:
                o.status, o.reason = "skipped", "cash accounts cannot short"
                continue
            if account.max_order_value and abs(o.qty) * o.ref_price > account.max_order_value:
                o.qty = math.copysign(math.floor(account.max_order_value / o.ref_price), o.qty)
                o.reason = f"cut to max_order_value ${account.max_order_value:,.0f}"
            if o.qty > 0 and o.qty * o.ref_price > cash * 0.995:
                o.qty = math.floor(cash * 0.995 / o.ref_price)
                o.reason = (o.reason + "; " if o.reason else "") + "cut to available cash"
            if o.qty == 0:
                o.status, o.reason = "skipped", o.reason or "size rounds to zero"
                continue
            if o.qty > 0:
                cash -= o.qty * o.ref_price
            open_after_exits.add(o.symbol)

        for o in exits:
            if account.max_order_value and abs(o.qty) * o.ref_price > account.max_order_value and account.is_live:
                # Exits are never blocked, but flag large ones for the human.
                o.reason = "exit larger than max_order_value (allowed: exits reduce risk)"
        return exits + entries

    def _journal(self, report: RunReport) -> None:
        self.cfg.state_dir.mkdir(parents=True, exist_ok=True)
        entry = {
            "time": datetime.now(timezone.utc).isoformat(timespec="seconds"),
            "account": report.account, "mode": report.mode, "executed": report.executed,
            "regime": report.recs.regime.label, "notes": report.notes,
            "orders": [{k: v for k, v in asdict(o).items() if k != "result"} for o in report.orders],
            "top": [{"symbol": r.symbol, "action": r.action, "score": r.score, "confidence": r.confidence}
                    for r in report.recs.recommendations[:15]],
        }
        with open(self.cfg.state_dir / "journal.jsonl", "a") as f:
            f.write(json.dumps(entry, default=str) + "\n")

    def journal(self, account: str | None = None, limit: int = 50) -> list[dict]:
        path = self.cfg.state_dir / "journal.jsonl"
        if not path.exists():
            return []
        rows = [json.loads(line) for line in path.read_text().splitlines() if line.strip()]
        if account:
            rows = [r for r in rows if r["account"] == account]
        return rows[-limit:][::-1]
