"""Command line interface: `tradedesk --help`."""
from __future__ import annotations

import argparse
import json
import shutil
import sys
from pathlib import Path

from .backtest import analyze
from .brokers import BrokerError
from .config import load_config
from .data import make_provider
from .engine import LIVE_ENV, Engine
from .strategies import REGISTRY, get_strategy


def _table(rows: list[list], headers: list[str]) -> str:
    rows = [[("" if c is None else str(c)) for c in r] for r in rows]
    w = [max(len(h), *(len(r[i]) for r in rows)) if rows else len(h) for i, h in enumerate(headers)]
    line = lambda r: "  ".join(c.ljust(w[i]) if i == 0 or not c[:1].lstrip("+-$").replace(".", "").isdigit()
                               else c.rjust(w[i]) for i, c in enumerate(r))
    return "\n".join([line(headers), "  ".join("-" * x for x in w), *map(line, rows)])


def _pct(x):
    return "" if x is None else f"{x:+.1%}"


def _accounts(cfg, args):
    if getattr(args, "all", False) or not getattr(args, "account", None):
        return cfg.accounts
    return [cfg.account(args.account)]


def cmd_init(args):
    dst = Path(args.path)
    if dst.exists() and not args.force:
        sys.exit(f"{dst} exists (use --force to overwrite)")
    shutil.copy(Path(__file__).with_name("example.toml"), dst)
    print(f"wrote {dst}. Edit your [profile] and [[accounts]], then run: tradedesk recommend")


def cmd_strategies(args):
    print(_table([[c.name, c.style, json.dumps(c.defaults), c.description] for c in REGISTRY.values()],
                 ["strategy", "style", "defaults", "description"]))


def cmd_regime(args, cfg, engine):
    universe = sorted({s for a in cfg.accounts for s in a.universe})
    regime, _, _ = engine.recommender.regime(universe)
    print(regime.summary())


def print_recs(rs, verbose=False):
    if rs.synthetic_data:
        print("!! SYNTHETIC DATA - for demonstration only, not real prices !!")
    print(f"\n== {rs.account} ==  equity ${rs.equity:,.0f}  cash ${rs.cash:,.0f}")
    print(f"market: {rs.regime.summary()}\n")
    rows = [[r.symbol, r.action, f"{r.score:+.2f}", f"{r.confidence:.0%}", f"{r.price:,.2f}",
             f"{r.order_qty:+g}" if r.trades else "", f"{r.target_weight:.1%}" if r.target_weight else "",
             r.stop, r.take_profit, r.trend["label"]] for r in rs.recommendations]
    print(_table(rows, ["symbol", "action", "score", "conf", "price", "order", "weight", "stop", "target", "trend"]))
    for r in rs.recommendations:
        if verbose or r.trades:
            print(f"\n{r.symbol} {r.action}:")
            for line in r.rationale:
                print(f"  - {line}")
            if verbose:
                for v in r.votes:
                    print(f"    {v.strategy:<20} signal {v.signal:+.0f}  weight {v.weight:.2f}  "
                          f"OOS Sharpe {v.oos_sharpe:+.2f}  {v.explanation}")
    for s, e in rs.errors.items():
        print(f"  ! {s}: {e}")


def cmd_recommend(args, cfg, engine):
    for acct in _accounts(cfg, args):
        try:
            broker = engine.broker(acct)
        except BrokerError as e:
            print(f"\n== {acct.name} ==  skipped: {e}")
            continue
        held = broker.snapshot({}).positions
        snap = broker.snapshot(engine._prices(set(held) | set(acct.universe)))
        rs = engine.recommender.recommend(acct, {s: p.qty for s, p in snap.positions.items()},
                                          snap.equity, snap.cash, args.symbols)
        if args.json:
            print(json.dumps(rs.to_dict(), default=str, indent=1))
        else:
            print_recs(rs, args.verbose)


def cmd_backtest(args, cfg, engine):
    names = args.strategy or list(REGISTRY)
    df = engine.provider.history(args.symbol, args.years or cfg.data.lookback_years)
    _, labels, _ = engine.recommender.regime()
    rows = []
    for n in names:
        rep = analyze(get_strategy(n), df, labels, cfg.data.cost_bps, args.short or cfg.profile.allow_short,
                      cfg.data.oos_fraction)
        f, i, o = rep.full, rep.in_sample, rep.out_of_sample
        reg = ", ".join(f"{k} {v['sharpe']:+.2f}" for k, v in sorted(rep.by_regime.items()) if v["days"] >= 60)
        rows.append([n, _pct(f["cagr"]), f"{f['sharpe']:+.2f}", f"{i['sharpe']:+.2f}", f"{o['sharpe']:+.2f}",
                     _pct(f["max_drawdown"]), f["trades"], f"{f['win_rate']:.0%}" if f["win_rate"] is not None else "",
                     f"{f['exposure']:.0%}", f"{rep.current:+.0f}", reg])
    bh = df["close"].iloc[-1] / df["close"].iloc[0] - 1
    if engine.provider.is_synthetic:
        print("!! SYNTHETIC DATA !!")
    print(f"{args.symbol.upper()} {df.index[0].date()} -> {df.index[-1].date()}  buy & hold {bh:+.1%}  "
          f"costs {cfg.data.cost_bps}bps  out-of-sample = last {cfg.data.oos_fraction:.0%}\n")
    print(_table(rows, ["strategy", "CAGR", "Sharpe", "IS Sh", "OOS Sh", "maxDD", "trades", "win", "expo", "now",
                        "Sharpe by market regime"]))


def print_run(rep):
    print_recs(rep.recs)
    print(f"\n-- orders ({'EXECUTED' if rep.executed else 'not sent'}) --")
    if rep.orders:
        print(_table([[o.symbol, o.action, f"{o.qty:+g}", f"{o.ref_price:,.2f}", f"{o.confidence:.0%}", o.status,
                       (o.result or {}).get("fill_price"), o.reason] for o in rep.orders],
                     ["symbol", "action", "qty", "ref", "conf", "status", "fill", "note"]))
    else:
        print("no trades recommended")
    for n in rep.notes:
        print(f"* {n}")


def cmd_run(args, cfg, engine):
    for acct in _accounts(cfg, args):
        if acct.is_live and args.execute and not args.confirm:
            print(f"[{acct.name}] LIVE account: showing the plan only. Re-run with --confirm to send it.")
        try:
            rep = engine.run(acct, execute=args.execute, confirm=args.confirm, symbols=args.symbols)
        except BrokerError as e:
            print(f"\n== {acct.name} ==  skipped: {e}")
            continue
        print(json.dumps(rep.to_dict(), default=str, indent=1) if args.json else "")
        if not args.json:
            print_run(rep)


def cmd_status(args, cfg, engine):
    for acct in _accounts(cfg, args):
        try:
            st = engine.status(acct)
        except Exception as e:  # broker credentials missing, etc.
            print(f"\n== {acct.name} ({acct.mode}/{acct.broker}) ==  unavailable: {e}")
            continue
        chg = st["equity"] / st["start_of_day_equity"] - 1 if st["start_of_day_equity"] else 0
        print(f"\n== {acct.name} ({acct.mode}/{acct.broker}) ==  equity ${st['equity']:,.2f} ({chg:+.2%} today)  "
              f"cash ${st['cash']:,.2f}")
        print(f"   strategies: {', '.join(acct.strategies)}")
        if st["positions"]:
            print(_table([[p["symbol"], f"{p['qty']:g}", f"{p['avg_price']:,.2f}",
                           f"{p['market_price']:,.2f}" if p["market_price"] else "", f"{p['market_value']:,.2f}",
                           f"{p['unrealized_pnl']:+,.2f}"] for p in st["positions"]],
                         ["symbol", "qty", "avg", "last", "value", "unreal P&L"]))


def cmd_history(args, cfg, engine):
    acct = cfg.account(args.account)
    for o in engine.broker(acct).history(args.limit):
        print(f"{o.get('time')}  {o['side']:<4} {o['qty']:>8g} {o['symbol']:<6} @ {o.get('fill_price')}  "
              f"{o.get('status')}  {o.get('note', '')}")


def cmd_reset(args, cfg, engine):
    acct = cfg.account(args.account)
    if acct.broker != "sim":
        sys.exit("only sim paper accounts can be reset")
    engine.broker(acct).reset()
    print(f"{acct.name} reset to ${acct.starting_cash:,.0f}")


def cmd_serve(args, cfg, engine):
    from .web import serve

    serve(cfg, engine, args.host, args.port)


def main(argv=None):
    ap = argparse.ArgumentParser(prog="tradedesk", description=__doc__)
    ap.add_argument("--config", "-c", help="path to tradedesk.toml (default ./tradedesk.toml, else the example)")
    ap.add_argument("--provider", choices=["yahoo", "alpaca", "csv", "synthetic"], help="override data provider")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("init", help="write an editable tradedesk.toml")
    p.add_argument("path", nargs="?", default="tradedesk.toml")
    p.add_argument("--force", action="store_true")
    sub.add_parser("strategies", help="list available strategies")
    sub.add_parser("regime", help="current market regime")

    def acct_args(p):
        p.add_argument("--account", "-a")
        p.add_argument("--all", action="store_true")
        p.add_argument("--symbols", nargs="+", type=str.upper, help="limit to these symbols")
        p.add_argument("--json", action="store_true")

    p = sub.add_parser("recommend", help="ranked trade recommendations per account")
    acct_args(p)
    p.add_argument("--verbose", "-v", action="store_true", help="show every strategy vote")
    p = sub.add_parser("run", help="plan orders and (optionally) execute them")
    acct_args(p)
    p.add_argument("--execute", action="store_true", help="send orders (paper: fills; cash: needs --confirm too)")
    p.add_argument("--confirm", action="store_true", help=f"confirm real-money orders (also needs {LIVE_ENV}=yes)")
    p = sub.add_parser("backtest", help="backtest strategies on one symbol")
    p.add_argument("symbol")
    p.add_argument("--strategy", "-s", nargs="+", choices=sorted(REGISTRY))
    p.add_argument("--years", type=float)
    p.add_argument("--short", action="store_true", help="allow short side")
    p = sub.add_parser("status", help="balances and positions")
    p.add_argument("--account", "-a")
    p.add_argument("--all", action="store_true")
    p = sub.add_parser("history", help="order history")
    p.add_argument("account")
    p.add_argument("--limit", type=int, default=50)
    p = sub.add_parser("reset", help="reset a sim paper account")
    p.add_argument("account")
    p = sub.add_parser("serve", help="web dashboard")
    p.add_argument("--host", default="127.0.0.1")
    p.add_argument("--port", type=int, default=8765)

    args = ap.parse_args(argv)
    if args.cmd == "init":
        return cmd_init(args)
    if args.cmd == "strategies":
        return cmd_strategies(args)
    cfg = load_config(args.config, args.provider)
    engine = Engine(cfg, make_provider(cfg))
    globals()[f"cmd_{args.cmd}"](args, cfg, engine)


if __name__ == "__main__":
    main()
