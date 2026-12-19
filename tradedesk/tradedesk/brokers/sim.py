"""Local paper-trading ledger persisted as JSON."""
from __future__ import annotations

import json
import os
import tempfile
from datetime import date, datetime, timezone
from pathlib import Path

from . import AccountSnapshot, Broker, BrokerError, Position


class SimBroker(Broker):
    def __init__(self, path: Path, starting_cash: float, slippage_bps: float = 5.0, commission: float = 0.0,
                 allow_short: bool = False) -> None:
        self.path = Path(path)
        self.slippage_bps, self.commission, self.allow_short = slippage_bps, commission, allow_short
        if self.path.exists():
            self.state = json.loads(self.path.read_text())
        else:
            self.state = {"starting_cash": starting_cash, "cash": starting_cash, "positions": {},
                          "orders": [], "equity_curve": []}

    def _save(self) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        fd, tmp = tempfile.mkstemp(dir=self.path.parent, suffix=".tmp")
        with os.fdopen(fd, "w") as f:
            json.dump(self.state, f, indent=1)
        os.replace(tmp, self.path)

    def snapshot(self, prices: dict[str, float]) -> AccountSnapshot:
        pos = {s: Position(s, p["qty"], p["avg_price"], prices.get(s)) for s, p in self.state["positions"].items()}
        equity = self.state["cash"] + sum(p.market_value for p in pos.values())
        today = date.today().isoformat()
        curve = self.state["equity_curve"]
        prior = [c for c in curve if c["date"] < today]
        sod = prior[-1]["equity"] if prior else (curve[0]["equity"] if curve else equity)
        if prices or not pos:
            if curve and curve[-1]["date"] == today:
                curve[-1]["equity"] = equity
            else:
                curve.append({"date": today, "equity": equity})
            self._save()
        return AccountSnapshot(self.state["cash"], equity, sod, pos)

    def submit(self, symbol: str, qty: float, ref_price: float, note: str = "") -> dict:
        if qty == 0:
            raise BrokerError("zero quantity")
        pos = self.state["positions"].get(symbol, {"qty": 0.0, "avg_price": 0.0})
        new_qty = pos["qty"] + qty
        if new_qty < 0 and not self.allow_short:
            raise BrokerError(f"{symbol}: would go short {new_qty:g} shares; shorting is disabled")
        fill = ref_price * (1 + (1 if qty > 0 else -1) * self.slippage_bps / 1e4)
        cost = qty * fill + self.commission
        if qty > 0 and cost > self.state["cash"] + 1e-9 and pos["qty"] >= 0:
            raise BrokerError(f"{symbol}: insufficient cash ({self.state['cash']:,.2f} < {cost:,.2f})")
        realized = 0.0
        if pos["qty"] and (pos["qty"] > 0) != (qty > 0):  # reducing / closing
            closed = min(abs(qty), abs(pos["qty"])) * (1 if pos["qty"] > 0 else -1)
            realized = closed * (fill - pos["avg_price"])
        if new_qty == 0:
            self.state["positions"].pop(symbol, None)
        else:
            same_dir = pos["qty"] == 0 or (pos["qty"] > 0) == (qty > 0)
            avg = (pos["qty"] * pos["avg_price"] + qty * fill) / new_qty if same_dir else (
                pos["avg_price"] if (pos["qty"] > 0) == (new_qty > 0) else fill)
            self.state["positions"][symbol] = {"qty": new_qty, "avg_price": avg}
        self.state["cash"] -= cost
        order = {"time": datetime.now(timezone.utc).isoformat(timespec="seconds"), "symbol": symbol,
                 "side": "buy" if qty > 0 else "sell", "qty": abs(qty), "fill_price": round(fill, 4),
                 "realized_pnl": round(realized, 2), "status": "filled", "note": note}
        self.state["orders"].append(order)
        self._save()
        return order

    def history(self, limit: int = 200) -> list[dict]:
        return self.state["orders"][-limit:][::-1]

    def equity_curve(self) -> list[dict]:
        return list(self.state["equity_curve"])

    def reset(self) -> None:
        start = self.state["starting_cash"]
        self.state = {"starting_cash": start, "cash": start, "positions": {}, "orders": [], "equity_curve": []}
        self._save()
