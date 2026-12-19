"""Alpaca Trading API (paper or live) over plain HTTPS."""
from __future__ import annotations

import json
import os
import urllib.error
import urllib.request

from . import AccountSnapshot, Broker, BrokerError, Position

PAPER_URL = "https://paper-api.alpaca.markets"
LIVE_URL = "https://api.alpaca.markets"


class AlpacaBroker(Broker):
    def __init__(self, live: bool, key_env: str, secret_env: str) -> None:
        self.live = live
        self.base = LIVE_URL if live else PAPER_URL
        self.key, self.secret = os.environ.get(key_env), os.environ.get(secret_env)
        if not (self.key and self.secret):
            raise BrokerError(f"set {key_env} and {secret_env} to use Alpaca ({'LIVE' if live else 'paper'})")

    def _req(self, method: str, path: str, body: dict | None = None):
        req = urllib.request.Request(
            self.base + path, method=method,
            data=json.dumps(body).encode() if body is not None else None,
            headers={"APCA-API-KEY-ID": self.key, "APCA-API-SECRET-KEY": self.secret,
                     "Content-Type": "application/json"},
        )
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                return json.load(r)
        except urllib.error.HTTPError as e:
            raise BrokerError(f"Alpaca {method} {path}: {e.code} {e.read().decode(errors='replace')}") from e

    def snapshot(self, prices: dict[str, float]) -> AccountSnapshot:
        acct = self._req("GET", "/v2/account")
        pos = {
            p["symbol"]: Position(p["symbol"], float(p["qty"]), float(p["avg_entry_price"]),
                                  float(p["current_price"]) if p.get("current_price") else prices.get(p["symbol"]))
            for p in self._req("GET", "/v2/positions")
        }
        # Cash accounts: never spend unsettled funds or margin.
        cash = float(acct.get("cash", 0))
        if self.live:
            cash = min(cash, float(acct.get("non_marginable_buying_power", cash)))
        return AccountSnapshot(cash, float(acct["equity"]), float(acct.get("last_equity", acct["equity"])), pos)

    def submit(self, symbol: str, qty: float, ref_price: float, note: str = "") -> dict:
        if qty == 0:
            raise BrokerError("zero quantity")
        o = self._req("POST", "/v2/orders", {
            "symbol": symbol, "qty": str(abs(int(qty))), "side": "buy" if qty > 0 else "sell",
            "type": "market", "time_in_force": "day",
        })
        return {"time": o.get("submitted_at"), "symbol": symbol, "side": o.get("side"), "qty": abs(qty),
                "fill_price": float(o["filled_avg_price"]) if o.get("filled_avg_price") else None,
                "status": o.get("status"), "id": o.get("id"), "note": note}

    def history(self, limit: int = 200) -> list[dict]:
        return [{"time": o.get("submitted_at"), "symbol": o["symbol"], "side": o["side"], "qty": float(o["qty"] or 0),
                 "fill_price": float(o["filled_avg_price"]) if o.get("filled_avg_price") else None,
                 "status": o["status"], "id": o["id"]}
                for o in self._req("GET", f"/v2/orders?status=all&limit={min(limit, 500)}&direction=desc")]
