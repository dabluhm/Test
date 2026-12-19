"""Local web dashboard (stdlib only). Binds to 127.0.0.1 by default: it can place orders, never expose it."""
from __future__ import annotations

import json
import traceback
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

from .backtest import analyze, run_backtest
from .brokers import BrokerError
from .config import Config
from .engine import LIVE_ENV, Engine
from .strategies import REGISTRY, get_strategy

STATIC = Path(__file__).with_name("static")


def _thin(series, n=400):
    step = max(1, len(series) // n)
    idx = sorted(set(range(0, len(series), step)) | {len(series) - 1})
    s = series.iloc[idx]
    return [{"date": d.strftime("%Y-%m-%d"), "value": round(float(v), 5)} for d, v in s.items()]


def make_handler(cfg: Config, engine: Engine):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, fmt, *args):
            pass

        def _send(self, code, body, ctype="application/json"):
            data = body if isinstance(body, bytes) else json.dumps(body, default=str).encode()
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(data)

        def _guard(self, fn):
            try:
                self._send(200, fn())
            except (KeyError, ValueError, BrokerError) as e:
                self._send(400, {"error": str(e)})
            except Exception as e:  # pragma: no cover
                traceback.print_exc()
                self._send(500, {"error": f"{type(e).__name__}: {e}"})

        def do_GET(self):
            u = urlparse(self.path)
            q = {k: v[0] for k, v in parse_qs(u.query).items()}
            if u.path in ("/", "/index.html"):
                return self._send(200, (STATIC / "dashboard.html").read_bytes(), "text/html; charset=utf-8")
            routes = {
                "/api/overview": self.overview,
                "/api/recommendations": lambda: self.recommendations(q["account"]),
                "/api/backtest": lambda: self.backtest(q["symbol"], q.get("strategy")),
                "/api/journal": lambda: engine.journal(q.get("account")),
                "/api/history": lambda: engine.broker(cfg.account(q["account"])).history(),
            }
            if u.path not in routes:
                return self._send(404, {"error": "not found"})
            self._guard(routes[u.path])

        def do_POST(self):
            # Same-origin only: reject cross-site form posts to the order endpoint.
            origin = self.headers.get("Origin")
            if origin and urlparse(origin).netloc != self.headers.get("Host"):
                return self._send(403, {"error": "cross-origin request refused"})
            if self.headers.get("Content-Type", "").split(";")[0] != "application/json":
                return self._send(415, {"error": "send application/json"})
            body = json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)) or b"{}")
            u = urlparse(self.path)
            if u.path == "/api/profile":
                return self._guard(lambda: cfg.save_profile(body).to_dict())
            if u.path == "/api/run":
                return self._guard(lambda: engine.run(cfg.account(body["account"]), execute=bool(body.get("execute")),
                                                      confirm=bool(body.get("confirm"))).to_dict())
            self._send(404, {"error": "not found"})

        # ------------------------------------------------------------
        def overview(self):
            universe = sorted({s for a in cfg.accounts for s in a.universe})
            regime, _, _ = engine.recommender.regime(universe)
            accounts = []
            for a in cfg.accounts:
                try:
                    accounts.append(engine.status(a))
                except BrokerError as e:
                    accounts.append({"name": a.name, "mode": a.mode, "broker": a.broker, "error": str(e),
                                     "strategies": a.strategies, "universe": a.universe})
            return {"regime": regime.to_dict(), "profile": cfg.profile.to_dict(), "accounts": accounts,
                    "synthetic_data": engine.provider.is_synthetic, "provider": engine.provider.name,
                    "strategies": {k: {"style": c.style, "description": c.description} for k, c in REGISTRY.items()},
                    "live_env": LIVE_ENV}

        def recommendations(self, name):
            acct = cfg.account(name)
            broker = engine.broker(acct)
            held = broker.snapshot({}).positions
            snap = broker.snapshot(engine._prices(set(held) | set(acct.universe)))
            return engine.recommender.recommend(acct, {s: p.qty for s, p in snap.positions.items()},
                                                snap.equity, snap.cash).to_dict()

        def backtest(self, symbol, strategy):
            df = engine.provider.history(symbol, cfg.data.lookback_years)
            _, labels, _ = engine.recommender.regime()
            names = [strategy] if strategy else list(REGISTRY)
            out = []
            for n in names:
                strat = get_strategy(n)
                rep = analyze(strat, df, labels, cfg.data.cost_bps, cfg.profile.allow_short, cfg.data.oos_fraction)
                bt = run_backtest(df, strat.positions(df), cfg.data.cost_bps, cfg.profile.allow_short,
                                  start=strat.warmup, name=n)
                out.append({"strategy": n, "style": strat.style, "full": rep.full, "in_sample": rep.in_sample,
                            "out_of_sample": rep.out_of_sample, "by_regime": rep.by_regime, "current": rep.current,
                            "explanation": rep.explanation, "equity": _thin(bt.equity),
                            "benchmark": _thin(bt.benchmark_equity),
                            "oos_start": bt.equity.index[int(len(bt.equity) * (1 - cfg.data.oos_fraction))].strftime("%Y-%m-%d")})
            return {"symbol": symbol.upper(), "results": out, "synthetic_data": engine.provider.is_synthetic}

    return Handler


def serve(cfg: Config, engine: Engine, host: str = "127.0.0.1", port: int = 8765) -> None:
    if host not in ("127.0.0.1", "localhost", "::1"):
        print(f"WARNING: binding to {host}. The dashboard can place orders and has no login.")
    srv = ThreadingHTTPServer((host, port), make_handler(cfg, engine))
    print(f"Tradedesk dashboard on http://{host}:{port}  (data: {engine.provider.name}; Ctrl+C to stop)")
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
