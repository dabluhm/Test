"""Brokers. `sim` is a local paper ledger; `alpaca` talks to Alpaca's paper or live API."""
from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path


class BrokerError(RuntimeError):
    pass


@dataclass
class Position:
    symbol: str
    qty: float
    avg_price: float
    market_price: float | None = None

    @property
    def market_value(self) -> float:
        return self.qty * (self.market_price if self.market_price is not None else self.avg_price)

    @property
    def unrealized_pnl(self) -> float:
        return 0.0 if self.market_price is None else self.qty * (self.market_price - self.avg_price)


@dataclass
class AccountSnapshot:
    cash: float
    equity: float
    start_of_day_equity: float
    positions: dict[str, Position]


class Broker:
    live = False

    def snapshot(self, prices: dict[str, float]) -> AccountSnapshot:  # pragma: no cover
        raise NotImplementedError

    def submit(self, symbol: str, qty: float, ref_price: float, note: str = "") -> dict:  # pragma: no cover
        """qty > 0 buys, qty < 0 sells. Returns an order record."""
        raise NotImplementedError

    def history(self, limit: int = 200) -> list[dict]:  # pragma: no cover
        raise NotImplementedError

    def equity_curve(self) -> list[dict]:
        return []


def make_broker(account, state_dir: Path, allow_short: bool) -> Broker:
    if account.broker == "sim":
        from .sim import SimBroker

        return SimBroker(state_dir / "accounts" / f"{account.name}.json", account.starting_cash,
                         allow_short=allow_short and not account.is_live)
    from .alpaca import AlpacaBroker

    return AlpacaBroker(live=account.is_live, key_env=account.key_env, secret_env=account.secret_env)
