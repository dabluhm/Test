/* Shared UI pieces plus the Panorama, Regions and Region-detail views. */
window.App = window.App || {};

App.ui = (function () {
  const { el } = App.util;

  function card(opts, ...children) {
    const { title, sub, eyebrow, tools, className = "", col = "col-6" } = opts;
    const head = (title || eyebrow || tools)
      ? el("div", { class: "card__head" },
          el("div", null,
            eyebrow ? el("div", { class: "eyebrow" }, eyebrow) : null,
            title ? el("h3", { class: "card__title" }, title) : null,
            sub ? el("p", { class: "card__sub", style: "margin:4px 0 0" }, sub) : null),
          tools ? el("div", { class: "card__tools" }, tools) : null)
      : null;
    return el("section", { class: `card ${col} ${className}` }, head, ...children);
  }

  function stat(label, value, opts = {}) {
    return el("section", { class: `card stat ${opts.col || "col-3"}` },
      el("div", { class: "stat__label" }, label),
      el("div", { class: "stat__value" }, value, opts.unit ? el("small", null, " " + opts.unit) : null),
      el("div", { class: "stat__foot" },
        opts.delta !== undefined ? App.util.delta(opts.delta, { upIsGood: opts.upIsGood !== false }) : null,
        opts.foot ? el("span", null, opts.foot) : null,
        opts.spark ? el("span", { style: "margin-left:auto" }, opts.spark) : null));
  }

  const TENSIONED = {
    applied: { cls: "applied", text: "Rent cap in force" },
    study: { cls: "study", text: "Under study" },
    none: { cls: "none", text: "No rent cap" }
  };

  function tensionedPill(status) {
    const t = TENSIONED[status] || TENSIONED.none;
    return el("span", { class: "pill pill--" + t.cls }, el("i", { class: "pill__dot" }), t.text);
  }

  function pill(text, kind = "plain") {
    return el("span", { class: "pill pill--" + kind }, kind === "plain" ? null : el("i", { class: "pill__dot" }), text);
  }

  function flag(level, title, body) {
    return el("div", { class: "flag flag--" + level },
      el("div", { class: "flag__stripe" }),
      el("div", { class: "flag__body" }, el("b", null, title), body));
  }

  function kv(pairs) {
    const dl = el("dl", { class: "kv" });
    for (const [k, v] of pairs) {
      if (v === null || v === undefined) continue;
      dl.appendChild(el("dt", null, k));
      dl.appendChild(el("dd", null, v));
    }
    return dl;
  }

  function sectionHead(title, body) {
    return el("div", { class: "section-head col-12" }, el("h2", null, title), body ? el("p", null, body) : null);
  }

  function crumbs(items) {
    const nodes = [];
    items.forEach((it, i) => {
      if (i) nodes.push(el("span", null, "/"));
      nodes.push(it.go ? el("button", { type: "button", onClick: it.go }, it.label) : el("span", null, it.label));
    });
    return el("nav", { class: "crumbs", "aria-label": "Breadcrumb" }, nodes);
  }

  function tensionedLabel(status) { return (TENSIONED[status] || TENSIONED.none).text; }

  return { card, stat, tensionedPill, tensionedLabel, pill, flag, kv, sectionHead, crumbs };
})();

App.views = App.views || {};

/* ---------------------------------------------------------------- Panorama */
App.views.panorama = function (state) {
  const { el, eur, num, pct, signedPct, numCompact, cssVar } = App.util;
  const ui = App.ui, ch = App.charts, d = App.data;
  const n = d.national, h = n.headline, s = n.series;
  const grid = el("div", { class: "grid" });
  const S1 = cssVar("--s1"), S2 = cssVar("--s2"), S3 = cssVar("--s3");

  grid.appendChild(el("section", { class: "hero col-12" },
    el("div", null,
      el("div", { class: "eyebrow" }, "National asking price, December 2025"),
      el("div", { class: "hero__figure" }, num(h.price_eur_m2), el("span", { class: "hero__unit" }, "€/m²")),
      el("div", { style: "margin-top:8px" }, App.util.delta(h.price_yoy_pct), " ", el("span", { class: "stat__foot", style: "display:inline" }, "year on year"))),
    el("p", { class: "hero__ctx" },
      "Spain closed 2025 with ", el("strong", null, numCompact(h.transactions) + " transactions"),
      ", the highest count since 2007, and prices up double digits for a second year. ",
      "Completions of ", el("strong", null, numCompact(h.completions)), " homes met household formation of ",
      el("strong", null, numCompact(h.household_formation)), ". Supply, not credit, is now the binding constraint.")));

  grid.appendChild(ui.stat("Transactions", numCompact(h.transactions), {
    delta: h.transactions_yoy_pct, foot: "2025", spark: ch.spark(s.transactions)
  }));
  grid.appendChild(ui.stat("Average asking rent", num(h.rent_eur_m2_month, 1), {
    unit: "€/m²/mo", delta: h.rent_yoy_pct, upIsGood: false, foot: "for tenants", spark: ch.spark(s.rent_index)
  }));
  grid.appendChild(ui.stat("Gross rental yield", pct(h.gross_yield_pct), {
    foot: "asking rent over asking price"
  }));
  grid.appendChild(ui.stat("12-month Euribor", pct(h.euribor_12m_pct, 2), {
    foot: "2025 average, down from 3.16%", spark: ch.spark(s.euribor_12m)
  }));

  grid.appendChild(ui.card({
    col: "col-7", eyebrow: "Affordability", title: "Prices, rents and incomes since 2015",
    sub: "Indexed to 2015 = 100 so all three sit on one scale."
  }, ch.line({
    labels: s.years, xLabel: "Year",
    series: [
      { name: "House prices", color: S1, values: s.price_index, area: true },
      { name: "Rents", color: S2, values: s.rent_index },
      { name: "Household income", color: S3, values: s.income_index }
    ],
    fmtValue: v => num(v, 1), fmtAxis: v => num(v, 0),
    ariaLabel: "Prices, rents and household income indexed to 2015",
    caption: "Prices have gained 76 points since 2015 against 33 for incomes. The gap is the affordability story of this cycle."
  })));

  grid.appendChild(ui.card({
    col: "col-5", eyebrow: "Supply", title: "Homes completed against households formed",
    sub: "Both series in homes per year."
  }, ch.line({
    labels: s.years, xLabel: "Year",
    series: [
      { name: "Completions", color: S1, values: s.completions, area: true },
      { name: "Household formation", color: S2, values: s.household_formation }
    ],
    fmtValue: v => numCompact(v), fmtAxis: v => numCompact(v), yZero: true, endLabels: false,
    ariaLabel: "Completions against household formation",
    caption: "The shortfall has compounded every year since 2021. Banco de España puts the cumulative gap at 450,000 to 700,000 homes."
  })));

  grid.appendChild(ui.card({
    col: "col-7", eyebrow: "Volume", title: "Home sales per year",
    sub: "Registered transfers of residential property."
  }, ch.column({
    labels: s.years, values: s.transactions, color: S1, xLabel: "Year", name: "Transactions",
    fmtValue: v => num(v), ariaLabel: "Home sales per year",
    caption: "2025 volume sits 12% above the 2007 peak year of the last cycle, on a housing stock that is barely larger."
  })));

  grid.appendChild(ui.card({
    col: "col-5", eyebrow: "Demand", title: "Who is buying",
    sub: "Share of 2025 transactions by buyer residence."
  },
    ch.stack({
      parts: n.buyer_mix, colors: [S1, S2, S3], fmtValue: v => pct(v),
      ariaLabel: "Buyer mix by residence",
      caption: "Foreign buyers took 15.1% of transactions nationally, and more than 30% in the Balearics and Canaries."
    }),
    el("hr", { class: "rule" }),
    ch.bars({
      rows: n.foreign_nationalities.filter(x => x.label !== "Other").map(x => ({ label: x.label, value: x.value })),
      color: S1, name: "Share of foreign purchases", fmtValue: v => pct(v), rowH: 22, labelWidth: 150,
      xLabel: "Nationality", ariaLabel: "Foreign buyers by nationality",
      caption: "British buyers remain the largest single group despite the post-Brexit tax change."
    })));

  const rankRows = [...d.regions].sort((a, b) => b.price - a.price)
    .map(r => ({ id: r.id, label: r.short, value: r.price, note: App.ui.tensionedLabel(r.tensioned.status) }));
  grid.appendChild(ui.card({
    col: "col-6", eyebrow: "Regions", title: "Asking price by region",
    sub: "Click a bar to open the region."
  }, ch.bars({
    rows: rankRows, color: S1, highlight: state.regionId, name: "Asking price",
    fmtValue: v => eur(v) + "/m²", xLabel: "Region", labelWidth: 168,
    onSelect: r => App.go(`#/regions/${r.id}`), ariaLabel: "Asking price by region",
    caption: "The Balearics sit 4.5 times above Extremadura, on the same national mortgage market."
  })));

  grid.appendChild(ui.card({
    col: "col-6", eyebrow: "Trade-off", title: "Price against gross yield",
    sub: "Each point is one region. Click to open it."
  }, ch.scatter({
    points: d.regions.map(r => ({
      id: r.id, label: r.short, x: r.price, y: App.calc.regionGrossYield(r), always: ["MD", "IB", "EX"].includes(r.id)
    })),
    color: S1, highlight: state.regionId, xLabel: "Asking price €/m²", yLabel: "Gross yield %",
    fmtX: v => eur(v), fmtY: v => pct(v), itemLabel: "Region",
    onSelect: p => App.go(`#/regions/${p.id}`), ariaLabel: "Regional price against gross yield",
    caption: "Yield falls as price rises, with the islands and the Basque Country giving up two points against the cheap interior."
  })));

  grid.appendChild(ui.sectionHead("What is driving this market", "Four forces explain most of what the numbers above are doing."));
  for (const item of n.structural) {
    grid.appendChild(ui.card({ col: "col-3", title: item.title }, el("p", { class: "prose", style: "font-size:13.5px" }, item.body)));
  }

  return grid;
};

/* ----------------------------------------------------------------- Regions */
App.views.regions = function (state) {
  const { el, eur, num, pct, numCompact, cssVar } = App.util;
  const ui = App.ui, ch = App.charts, d = App.data;
  const grid = el("div", { class: "grid" });
  const S1 = cssVar("--s1");

  grid.appendChild(el("div", { class: "section-head col-12", style: "margin-top:24px" },
    el("h2", null, "The 19 regional markets"),
    el("p", null, "Spain has one mortgage market and nineteen tax and housing-regulation regimes. Sort on any column, then open a region for its price path, rules and stock.")));

  const cols = [
    { key: "short", label: "Region", type: "text" },
    { key: "price", label: "€/m²", fmt: v => eur(v) },
    { key: "yoy", label: "YoY", fmt: v => App.util.signedPct(v) },
    { key: "rent", label: "Rent €/m²", fmt: v => num(v, 1) },
    { key: "yield", label: "Gross yield", fmt: v => pct(v) },
    { key: "tx", label: "Sales 2025", fmt: v => num(v) },
    { key: "foreign", label: "Foreign %", fmt: v => pct(v) },
    { key: "itp", label: "ITP", fmt: v => pct(v, 0) },
    { key: "pti", label: "Price/income", fmt: v => num(v, 1) + " yr" },
    { key: "tensioned", label: "Rent cap", type: "text" }
  ];

  const rows = d.regions.map(r => ({
    id: r.id, short: r.short, name: r.name, price: r.price, yoy: r.yoy, rent: r.rent,
    yield: App.calc.regionGrossYield(r), tx: r.tx, foreign: r.foreign, itp: r.itp,
    pti: r.ptiYears, tensioned: r.tensioned.status
  }));

  let sortKey = state.sortKey || "price";
  let sortDir = state.sortDir || -1;
  const tbody = el("tbody");

  function paint() {
    App.util.clear(tbody);
    const sorted = [...rows].sort((a, b) => {
      const x = a[sortKey], y = b[sortKey];
      return (typeof x === "string" ? x.localeCompare(y) : x - y) * sortDir;
    });
    const maxPrice = Math.max(...rows.map(r => r.price));
    for (const r of sorted) {
      const tr = el("tr", { class: "is-clickable", tabindex: "0", role: "link" },
        el("th", { scope: "row" },
          el("div", { class: "name" }, r.short),
          el("div", { class: "sub" }, r.name)),
        el("td", null, el("div", { class: "minibar" },
          el("span", null, eur(r.price)),
          el("span", { class: "minibar__track" }, el("span", { class: "minibar__fill", style: `width:${(r.price / maxPrice) * 100}%` })))),
        el("td", null, App.util.delta(r.yoy, { upIsGood: false })),
        el("td", null, num(r.rent, 1)),
        el("td", null, pct(r.yield)),
        el("td", null, num(r.tx)),
        el("td", null, pct(r.foreign)),
        el("td", null, pct(r.itp, 0)),
        el("td", null, num(r.pti, 1)),
        el("td", null, ui.tensionedPill(r.tensioned)));
      const open = () => App.go(`#/regions/${r.id}`);
      tr.addEventListener("click", open);
      tr.addEventListener("keydown", e => { if (e.key === "Enter") open(); });
      tbody.appendChild(tr);
    }
  }

  const thead = el("thead", null, el("tr", null, cols.map(c => {
    const th = el("th", { scope: "col" }, c.label, el("span", { class: "arrow" }, sortKey === c.key ? (sortDir === 1 ? "▲" : "▼") : ""));
    th.addEventListener("click", () => {
      if (sortKey === c.key) sortDir = -sortDir;
      else { sortKey = c.key; sortDir = c.type === "text" ? 1 : -1; }
      state.sortKey = sortKey; state.sortDir = sortDir;
      thead.querySelectorAll("th").forEach((n, i) => {
        n.removeAttribute("aria-sort");
        n.querySelector(".arrow").textContent = cols[i].key === sortKey ? (sortDir === 1 ? "▲" : "▼") : "";
      });
      th.setAttribute("aria-sort", sortDir === 1 ? "ascending" : "descending");
      paint();
    });
    if (sortKey === c.key) th.setAttribute("aria-sort", sortDir === 1 ? "ascending" : "descending");
    return th;
  })));

  paint();
  grid.appendChild(ui.card({ col: "col-12", className: "card--flush" },
    el("div", { class: "tablewrap" }, el("table", { class: "data" }, thead, tbody))));

  grid.appendChild(ui.card({
    col: "col-12", eyebrow: "Regulatory split", title: "Where rent caps actually apply",
    sub: "The 2023 housing law devolved the decision. Three regions have used it."
  }, el("div", { class: "grid", style: "gap:16px" },
    ["applied", "study", "none"].map(status => {
      const list = d.regions.filter(r => r.tensioned.status === status);
      const heads = { applied: "Applying caps", study: "Under study", none: "Declined or inactive" };
      return el("div", { class: "col-4", style: "display:flex;flex-direction:column;gap:8px" },
        el("div", { class: "eyebrow" }, heads[status] + " · " + list.length),
        el("div", { style: "display:flex;gap:6px;flex-wrap:wrap" },
          list.map(r => el("button", {
            class: "pill pill--" + (status === "applied" ? "applied" : status === "study" ? "study" : "none"),
            type: "button", style: "cursor:pointer", onClick: () => App.go(`#/regions/${r.id}`)
          }, el("i", { class: "pill__dot" }), r.short))));
    }))));

  return grid;
};

/* ----------------------------------------------------------- Region detail */
App.views.regionDetail = function (state) {
  const { el, eur, num, pct, numCompact, cssVar } = App.util;
  const ui = App.ui, ch = App.charts, d = App.data, calc = App.calc;
  const r = d.regions.find(x => x.id === (state.routeRegion || state.regionId));
  if (!r) return el("div", { class: "empty" }, "Region not found.");

  const grid = el("div", { class: "grid" });
  const S1 = cssVar("--s1"), S2 = cssVar("--s2");
  const munis = d.municipalities.filter(m => m.region === r.id).sort((a, b) => b.price - a.price);
  const listings = d.listings.items.filter(l => l.region === r.id);
  const rule = calc.rentRule(r, null);
  const yieldPct = calc.regionGrossYield(r);

  grid.appendChild(el("div", { class: "col-12" },
    ui.crumbs([
      { label: "Regions", go: () => App.go("#/regions") },
      { label: r.short }
    ]),
    el("div", { class: "detail-head" },
      el("div", null,
        el("div", { class: "eyebrow" }, "Autonomous community"),
        el("h2", null, r.name)),
      ui.tensionedPill(r.tensioned.status),
      ui.pill("ITP " + pct(r.itp, 0)),
      ui.pill(numCompact(r.population) + " residents"))));

  grid.appendChild(ui.stat("Asking price", eur(r.price), { unit: "€/m²", delta: r.yoy, upIsGood: false, foot: "vs 2024" }));
  grid.appendChild(ui.stat("Asking rent", num(r.rent, 1), { unit: "€/m²/mo", foot: "long-let, whole unit" }));
  grid.appendChild(ui.stat("Gross yield", pct(yieldPct), { foot: "before costs and tax" }));
  grid.appendChild(ui.stat("Affordability", num(r.ptiYears, 1), { unit: "years", foot: "price to household income" }));

  const priceIdx = calc.priceSeries(r, d.national);
  const rentIdx = calc.rentSeries(r, d.national);
  const base = priceIdx[0], rbase = rentIdx[0];
  grid.appendChild(ui.card({
    col: "col-7", eyebrow: "Ten-year path", title: "Prices and rents in " + r.short,
    sub: "Indexed to 2015 = 100. Sale and rent levels use different units, so both are indexed onto one scale."
  }, ch.line({
    labels: d.national.series.years, xLabel: "Year",
    series: [
      { name: "Asking price", color: S1, values: priceIdx.map(v => Math.round((v / base) * 1000) / 10), area: true },
      { name: "Asking rent", color: S2, values: rentIdx.map(v => Math.round((v / rbase) * 1000) / 10) }
    ],
    fmtValue: v => num(v, 1), ariaLabel: "Regional price and rent index",
    caption: `Modelled path: the national index shape anchored on ${r.short}'s own ${num(r.growth15)}% cumulative price growth since 2015. Use it for shape, not for a point-in-time valuation.`
  })));

  grid.appendChild(ui.card({
    col: "col-5", eyebrow: "Regulatory position", title: "What applies here"
  },
    el("div", { class: "flaglist" },
      ui.flag(rule.level === "critical" ? "critical" : rule.level === "warning" ? "warning" : "good", rule.label, r.tensioned.note),
      ui.flag("warning", "Transfer tax " + pct(r.itp, 0) + " on resale", r.itpNote),
      ui.flag("warning", "Tourist letting", r.tourist),
      ui.flag("good", "New build", `10% VAT${r.id === "CN" ? " — 7% IGIC in the Canaries" : ""} plus ${pct(r.ajd, 2)} stamp duty, in place of transfer tax.`))));

  if (munis.length) {
    grid.appendChild(ui.card({
      col: "col-6", eyebrow: "Municipalities", title: "Asking price by municipality",
      sub: "Sample of the region's larger and most-traded markets."
    }, ch.bars({
      rows: munis.map(m => ({ id: m.name, label: m.name, value: m.price })),
      color: S1, name: "Asking price", fmtValue: v => eur(v) + "/m²", xLabel: "Municipality", labelWidth: 190,
      ariaLabel: "Asking price by municipality",
      caption: munis.some(m => m.tensioned)
        ? "Municipalities marked as declared sit inside the tensioned-zone regime; the rest of the region does not."
        : "No municipality in this region sits inside a declared tensioned zone."
    })));

    grid.appendChild(ui.card({
      col: "col-6", eyebrow: "Municipal detail", title: "Rules and rents by municipality"
    }, el("div", { class: "tablewrap" },
      el("table", { class: "data" },
        el("thead", null, el("tr", null, ["Municipality", "€/m²", "YoY", "Rent", "Yield", "Cap"].map(h => el("th", { scope: "col" }, h)))),
        el("tbody", null, munis.map(m => el("tr", null,
          el("th", { scope: "row" }, el("div", { class: "name" }, m.name), el("div", { class: "sub" }, m.province)),
          el("td", null, eur(m.price)),
          el("td", null, App.util.delta(m.yoy, { upIsGood: false })),
          el("td", null, num(m.rent, 1)),
          el("td", null, pct(calc.grossYield(m.price, m.rent))),
          el("td", null, m.tensioned ? ui.pill("Declared", "applied") : ui.pill("Free", "none")))))))));
  }

  const acq = calc.acquisition(state.refPrice, r, { isNew: state.segment === "new", mortgage: true });
  grid.appendChild(ui.card({
    col: "col-6", eyebrow: "Acquisition cost", title: `Buying a ${eur(state.refPrice)} ${state.segment === "new" ? "new build" : "resale home"} here`,
    sub: "Standard rates. Reduced rates for under-35s, large families and disabled buyers are noted above, not applied."
  },
    ui.kv([
      ...acq.items.map(i => [i.label + (i.rate ? ` (${pct(i.rate, 2)})` : ""), eur(Math.round(i.amount))]),
      ["Total costs", el("b", null, eur(Math.round(acq.total)) + " · " + pct(acq.pct))],
      ["Cash needed at completion", el("b", null, eur(Math.round(acq.allIn)))]
    ]),
    el("p", { class: "callout" }, "Change the reference price and the new-build switch in the filter row above. The same purchase in Madrid costs ",
      el("b", null, pct(calc.acquisition(state.refPrice, d.regions.find(x => x.id === "MD"), { isNew: state.segment === "new", mortgage: true }).pct)),
      " and in Catalonia ",
      el("b", null, pct(calc.acquisition(state.refPrice, d.regions.find(x => x.id === "CT"), { isNew: state.segment === "new", mortgage: true }).pct)), ".")));

  grid.appendChild(ui.card({ col: "col-6", eyebrow: "Market drivers", title: "What moves this market" },
    el("ul", { class: "bullets" }, r.drivers.map(x => el("li", null, x)))));

  if (listings.length) {
    grid.appendChild(ui.sectionHead("Sample stock in " + r.short,
      `${listings.length} illustrative listings. Open one for its income model, acquisition cost and regulatory flags.`));
    for (const l of listings.slice(0, 6)) grid.appendChild(App.views.listingCard(l, state, "col-4"));
  }

  return grid;
};
