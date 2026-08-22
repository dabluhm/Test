/* Regulation, listings, listing detail and sources views. */
window.App = window.App || {};
App.views = App.views || {};

/* -------------------------------------------------------------- Regulation */
App.views.regulation = function (state) {
  const { el, eur, num, pct, cssVar } = App.util;
  const ui = App.ui, ch = App.charts, d = App.data, calc = App.calc;
  const reg = d.regulation;
  const grid = el("div", { class: "grid" });
  const S1 = cssVar("--s1");

  grid.appendChild(el("div", { class: "section-head col-12", style: "margin-top:24px" },
    el("h2", null, "The rules that price a Spanish home"),
    el("p", null, "One national framework, nineteen regional implementations and a municipal layer on top. This is what changed, what applies where, and what to verify before an offer.")));

  const inForce = reg.timeline.filter(t => t.status === "in-force").length;
  grid.appendChild(ui.stat("Instruments in force", num(inForce), { foot: "since 2019", col: "col-3" }));
  grid.appendChild(ui.stat("Regions applying rent caps", num(d.regions.filter(r => r.tensioned.status === "applied").length) + " of 19", { foot: "Catalonia, Basque Country, Navarre", col: "col-3" }));
  grid.appendChild(ui.stat("Transfer tax spread", "4–13%", { foot: "same home, different region", col: "col-3" }));
  grid.appendChild(ui.stat("Golden visa", "Closed", { foot: "property route ended 3 Apr 2025", col: "col-3" }));

  /* Cost of the same purchase across all 19 regions. */
  const costRows = d.regions.map(r => {
    const a = calc.acquisition(state.refPrice, r, { isNew: state.segment === "new", mortgage: true });
    return { id: r.id, label: r.short, value: Math.round(a.total), note: pct(a.pct) + " of price" };
  }).sort((a, b) => b.value - a.value);

  grid.appendChild(ui.card({
    col: "col-7", eyebrow: "Transaction taxes",
    title: `Cost of buying a ${eur(state.refPrice)} ${state.segment === "new" ? "new build" : "resale home"}, by region`,
    sub: "Tax plus notary, registry, gestoría and legal fees. Standard rates only."
  }, ch.bars({
    rows: costRows, color: S1, highlight: state.regionId, name: "Acquisition cost",
    fmtValue: v => eur(v), xLabel: "Region", labelWidth: 168,
    onSelect: r => App.go(`#/regions/${r.id}`), ariaLabel: "Acquisition cost by region",
    caption: "Adjust the reference price and the new-build switch in the filter row. On a resale, the gap between the cheapest and the dearest region is worth more than a year of rent."
  })));

  grid.appendChild(ui.card({
    col: "col-5", eyebrow: "Where caps apply", title: "Tensioned-zone status",
    sub: "Declarations are made by the region and last three years."
  }, el("div", { class: "flaglist" },
    ["applied", "study", "none"].map(status => {
      const list = d.regions.filter(r => r.tensioned.status === status);
      const level = status === "applied" ? "critical" : status === "study" ? "warning" : "good";
      const head = status === "applied" ? "Caps in force" : status === "study" ? "Under study" : "No declaration";
      return ui.flag(level, `${head} — ${list.length} region${list.length === 1 ? "" : "s"}`, list.map(r => r.short).join(", "));
    }))));

  grid.appendChild(ui.card({
    col: "col-12", eyebrow: "Timeline", title: "What changed, and what it does to a deal"
  }, el("div", { class: "timeline" }, reg.timeline.map(t => el("div", { class: "tl-item" },
    el("div", { class: "tl-date" }, t.date),
    el("div", { class: "tl-body" },
      el("div", { class: "tl-title" },
        el("h4", null, t.title),
        t.status === "proposed" ? ui.pill("Proposed — not law", "proposed") : ui.pill("In force", "force")),
      el("div", { class: "tl-ref" }, t.ref),
      el("p", { class: "prose", style: "font-size:13.5px" }, t.summary),
      el("div", { class: "tl-impact" }, t.impact)))))));

  grid.appendChild(ui.sectionHead("Six things to check on any Spanish purchase",
    "Each block is a rule area, what it says today, and the specific verification it implies."));

  for (const p of reg.pillars) {
    grid.appendChild(ui.card({ col: "col-6", eyebrow: p.id === "tensioned" ? "Rent regulation" : "Rule area", title: p.title },
      el("p", { class: "prose" }, p.lede),
      el("ul", { class: "bullets" }, p.points.map(x => el("li", null, x))),
      el("div", { class: "callout" }, el("b", null, "Verify: "), p.check),
      el("div", { class: "eyebrow" }, p.live)));
  }

  grid.appendChild(ui.card({ col: "col-12", eyebrow: "Reference", title: "Terms you will meet in the paperwork" },
    el("div", { class: "tablewrap" }, el("table", { class: "data" },
      el("thead", null, el("tr", null, [el("th", { scope: "col" }, "Term"), el("th", { scope: "col", style: "text-align:left" }, "Meaning")])),
      el("tbody", null, reg.glossary.map(g => el("tr", null,
        el("th", { scope: "row" }, el("span", { class: "name" }, g.term)),
        el("td", { style: "text-align:left;white-space:normal" }, g.def))))))));

  return grid;
};

/* ------------------------------------------------------------ Listing card */
App.views.listingCard = function (l, state, col) {
  const { el, eur, num, pct } = App.util;
  const d = App.data, calc = App.calc;
  const muni = d.municipalities.find(m => m.name === l.municipality);
  const region = d.regions.find(r => r.id === l.region);
  const rent = Math.round(muni.rent * l.m2 * l.rentAdj);
  const y = calc.grossYield(l.price, rent);
  const rule = calc.rentRule(region, muni);

  return el("button", {
    class: "listing-card " + (col || "col-4"), type: "button",
    onClick: () => App.go(`#/listings/${l.ref}`)
  },
    el("div", null,
      el("div", { class: "listing-card__title" }, `${l.type}, ${l.municipality}`),
      el("div", { class: "listing-card__meta" }, `${l.m2} m² · ${l.rooms} bed · ${l.baths} bath · built ${l.year} · ${eur(Math.round(l.price / l.m2))}/m²`)),
    el("div", null,
      el("div", { class: "listing-card__price" }, App.util.eurCompact(l.price)),
      el("div", { class: "listing-card__yield" }, pct(y) + " gross")),
    el("div", { class: "tags" },
      App.ui.pill(l.condition === "new" ? "New build" : l.condition === "reform" ? "Needs work" : "Resale"),
      App.ui.pill("EPC " + l.energy),
      rule.level === "critical" ? App.ui.pill("Rent capped", "applied") : null,
      muni.tensioned ? null : null));
};

/* ---------------------------------------------------------------- Listings */
App.views.listings = function (state) {
  const { el, eur, num, pct } = App.util;
  const ui = App.ui, d = App.data, calc = App.calc;
  const grid = el("div", { class: "grid" });

  let items = d.listings.items;
  if (state.regionId) items = items.filter(l => l.region === state.regionId);
  if (state.segment === "new") items = items.filter(l => l.condition === "new");

  const withMetrics = items.map(l => {
    const muni = d.municipalities.find(m => m.name === l.municipality);
    const rent = Math.round(muni.rent * l.m2 * l.rentAdj);
    return { l, rent, y: calc.grossYield(l.price, rent), ppm: l.price / l.m2 };
  });

  const sorters = {
    yield: (a, b) => b.y - a.y,
    price: (a, b) => a.l.price - b.l.price,
    priceDesc: (a, b) => b.l.price - a.l.price,
    ppm: (a, b) => a.ppm - b.ppm
  };
  withMetrics.sort(sorters[state.sort] || sorters.yield);

  const scope = state.regionId ? d.regions.find(r => r.id === state.regionId).short : "Spain";
  grid.appendChild(el("div", { class: "section-head col-12", style: "margin-top:24px" },
    el("h2", null, "Stock, priced against the rules"),
    el("p", null,
      `${withMetrics.length} listing${withMetrics.length === 1 ? "" : "s"} in ${scope}`,
      state.segment === "new" ? ", new build only" : "",
      ". Every listing carries its own income model, acquisition cost and regulatory flags, computed from the region and municipality it sits in.")));

  grid.appendChild(el("div", { class: "callout col-12" },
    el("b", null, "Illustrative inventory. "), d.listings.disclaimer));

  if (!withMetrics.length) {
    grid.appendChild(el("div", { class: "empty col-12" }, "No sample stock matches this filter. Clear the region or the new-build switch."));
    return grid;
  }

  for (const { l } of withMetrics) grid.appendChild(App.views.listingCard(l, state, "col-4"));
  return grid;
};

/* ---------------------------------------------------------- Listing detail */
App.views.listingDetail = function (state) {
  const { el, eur, num, pct, cssVar } = App.util;
  const ui = App.ui, ch = App.charts, d = App.data, calc = App.calc;
  const l = d.listings.items.find(x => x.ref === state.listingRef);
  if (!l) return el("div", { class: "empty" }, "Listing not found.");

  const muni = d.municipalities.find(m => m.name === l.municipality);
  const region = d.regions.find(r => r.id === l.region);
  const grid = el("div", { class: "grid" });
  const S1 = cssVar("--s1");

  const monthlyRent = Math.round(muni.rent * l.m2 * l.rentAdj);
  const acq = calc.acquisition(l.price, region, { isNew: l.condition === "new", mortgage: true });
  const op = calc.operating(l.price, monthlyRent, state.profile, { allIn: acq.allIn });
  const rule = calc.rentRule(region, muni);
  const ppm = Math.round(l.price / l.m2);
  const profileName = { resident: "Spanish tax resident", eu: "EU/EEA non-resident", noneu: "Non-EU non-resident" }[state.profile];

  grid.appendChild(el("div", { class: "col-12" },
    ui.crumbs([
      { label: "Listings", go: () => App.go("#/listings") },
      { label: region.short, go: () => App.go(`#/regions/${region.id}`) },
      { label: l.ref }
    ]),
    el("div", { class: "detail-head" },
      el("div", null,
        el("div", { class: "eyebrow" }, l.ref + " · illustrative sample"),
        el("h2", null, `${l.type} in ${l.municipality}`),
        el("p", { class: "prose", style: "margin-top:6px" }, l.note)),
      ui.pill(l.condition === "new" ? "New build" : l.condition === "reform" ? "Needs work" : "Resale"),
      rule.level === "critical" ? ui.tensionedPill("applied") : ui.tensionedPill(region.tensioned.status))));

  grid.appendChild(ui.stat("Asking price", App.util.eurCompact(l.price), { foot: `${l.m2} m² · ${eur(ppm)}/m²` }));
  grid.appendChild(ui.stat("Estimated rent", eur(monthlyRent), { unit: "/mo", foot: `${num(muni.rent, 1)} €/m² local asking rent` }));
  grid.appendChild(ui.stat("Gross yield", pct(op.grossYield), { foot: "rent over asking price" }));
  grid.appendChild(ui.stat("Net yield", pct(op.netYield), { foot: `after costs and tax, on cash invested` }));

  grid.appendChild(ui.card({
    col: "col-6", eyebrow: "Income model", title: "From asking rent to money kept",
    sub: `Modelled for a ${profileName}. Change the buyer profile in the filter row.`
  },
    ui.kv([
      ["Gross annual rent", eur(Math.round(op.grossAnnual))],
      [`Vacancy allowance (${pct(d.regulation.operatingModel.vacancyPct, 0)})`, "−" + eur(Math.round(op.vacancy))],
      ...op.costs.map(c => [c.label, "−" + eur(Math.round(c.amount))]),
      ["Net before tax", el("b", null, eur(Math.round(op.netBeforeTax)))],
      ["Income tax", "−" + eur(Math.round(op.tax))],
      ["Net after tax", el("b", null, eur(Math.round(op.netAfterTax)))],
      ["Cash invested", eur(Math.round(op.base))],
      ["Net yield on cash invested", el("b", null, pct(op.netYield))]
    ]),
    el("div", { class: "callout" }, el("b", null, "Tax basis: "), op.taxNote)));

  grid.appendChild(ui.card({
    col: "col-6", eyebrow: "Acquisition", title: "Cash needed to complete",
    sub: `${region.short} rates, ${l.condition === "new" ? "new build" : "resale"}.`
  },
    ui.kv([
      ["Asking price", eur(l.price)],
      ...acq.items.map(i => [i.label + (i.rate ? ` (${pct(i.rate, 2)})` : ""), eur(Math.round(i.amount))]),
      ["Costs as a share of price", el("b", null, pct(acq.pct))],
      ["Total cash at completion", el("b", null, eur(Math.round(acq.allIn)))]
    ]),
    el("div", { class: "callout" }, el("b", null, "Note: "), region.itpNote)));

  grid.appendChild(ui.card({
    col: "col-7", eyebrow: "Regulatory flags", title: "What constrains this address"
  }, el("div", { class: "flaglist" },
    ui.flag(rule.level === "critical" ? "critical" : rule.level === "warning" ? "warning" : "good", rule.label, rule.detail),
    ui.flag("warning", "Tourist letting in " + l.municipality, muni.tourist),
    ui.flag("warning", "Owners' community veto", "Since April 2025 a three-fifths majority of the community can prohibit tourist letting in the building and charge up to 20% higher fees to units that do let. Check the statutes and recent minutes before pricing short-let income."),
    state.profile === "noneu"
      ? ui.flag("critical", "Non-EU non-resident position", "Rental income is taxed at 24% of gross with no deductible expenses, and an empty home is taxed on imputed income. The property-based golden visa closed in April 2025, and a 100% purchase levy on this buyer group has been proposed but not enacted.")
      : state.profile === "eu"
        ? ui.flag("good", "EU/EEA non-resident position", "Rental income is taxed at 19% on net income after deductible expenses. On any onward sale the buyer must withhold 3% of the price against your capital-gains liability.")
        : ui.flag("good", "Resident landlord position", "A permanent residential letting attracts the 50% reduction on net income, rising to 60% after recent refurbishment, 70% for a young tenant, and 90% where the rent is cut by more than 5% in a tensioned zone."),
    ui.flag(l.condition === "new" ? "good" : "warning", l.condition === "new" ? "New build energy standard" : "Energy rating " + l.energy,
      l.condition === "new"
        ? "New stock is delivered at A or B, which lowers running costs and widens the tenant pool. The trade-off is VAT plus stamp duty in place of transfer tax."
        : `An ${l.energy} rating is normal for this vintage. Refurbishment lifts the landlord income reduction to 60% for residents and improves lettability, at a cost the yield model above does not carry.`))));

  const comps = [
    { label: `This ${l.type.toLowerCase()}`, value: ppm },
    { label: l.municipality + " average", value: muni.price },
    { label: region.short + " average", value: region.price },
    { label: "Spain average", value: d.national.headline.price_eur_m2 }
  ];
  grid.appendChild(ui.card({
    col: "col-5", eyebrow: "Comparables", title: "Price per square metre in context"
  }, ch.bars({
    rows: comps, color: S1, name: "€/m²", fmtValue: v => eur(v), xLabel: "Benchmark", labelWidth: 190, rowH: 30,
    ariaLabel: "Price per square metre against municipal, regional and national averages",
    caption: ppm > muni.price
      ? `Asking ${pct(((ppm / muni.price) - 1) * 100, 0)} above the municipal average, which the condition, floor and outlook have to justify.`
      : `Asking ${pct((1 - ppm / muni.price) * 100, 0)} below the municipal average — check condition, floor level and any occupancy before treating that as value.`
  })));

  grid.appendChild(ui.card({ col: "col-12", eyebrow: "Property", title: "Facts and features" },
    ui.kv([
      ["Reference", l.ref],
      ["Type", l.type],
      ["Built", String(l.year)],
      ["Floor area", num(l.m2) + " m²"],
      ["Bedrooms", num(l.rooms)],
      ["Bathrooms", num(l.baths)],
      ["Condition", l.condition === "new" ? "New build" : l.condition === "reform" ? "Requires refurbishment" : "Resale, habitable"],
      ["Energy rating", l.energy],
      ["Features", l.features.join(" · ")],
      ["Municipality", `${l.municipality}, ${muni.province}`]
    ])));

  return grid;
};

/* ----------------------------------------------------------------- Sources */
App.views.sources = function () {
  const { el } = App.util;
  const ui = App.ui, d = App.data;
  const grid = el("div", { class: "grid" });

  grid.appendChild(el("div", { class: "section-head col-12", style: "margin-top:24px" },
    el("h2", null, "Method and sources"),
    el("p", null, "What the numbers are, how the derived ones are built, and where to get the live versions.")));

  grid.appendChild(ui.card({ col: "col-7", eyebrow: "Read this first", title: "What this dataset is" },
    el("p", { class: "prose" },
      "This is a ", el("strong", null, "curated reference dataset with a stated vintage of " + d.national.meta.snapshot),
      ", not a live feed. Levels are indicative approximations compiled from the public sources below and rounded for legibility, so they will not tie out to any single publisher's latest print. ",
      "Refresh them against the primary sources before they inform a decision."),
    el("ul", { class: "bullets" },
      el("li", null, "Regional and municipal price and rent levels are asking-price measures. Deed prices from the notaries and the registrars run below asking, typically by a mid single-digit percentage."),
      el("li", null, "Ten-year regional price and rent paths are ", el("strong", null, "modelled"), ": the national index shape anchored on each region's own cumulative growth. Read them for shape, never as a reported series."),
      el("li", null, "Gross yield is asking rent over asking price. It is a market ratio, not an achieved return."),
      el("li", null, "Acquisition costs apply each region's standard rate. Reduced rates for under-35s, large families and disabled buyers are surfaced as notes and never applied automatically."),
      el("li", null, "Listings are representative composites built to exercise the analysis. No address, agency or vendor is real."),
      el("li", null, "Regulatory summaries are plain-language descriptions of published instruments, not legal advice. Verify against the BOE and the relevant regional gazette."))));

  grid.appendChild(ui.card({ col: "col-5", eyebrow: "Model assumptions", title: "Every constant the app uses" },
    ui.kv([
      ["Vacancy allowance", App.data.regulation.operatingModel.vacancyPct + "% of gross rent"],
      ["IBI", App.data.regulation.operatingModel.ibiPct + "% of an assumed cadastral value at 55% of price"],
      ["Community fees", App.data.regulation.operatingModel.communityPctOfRent + "% of gross rent"],
      ["Maintenance", App.data.regulation.operatingModel.maintenancePctOfRent + "% of gross rent"],
      ["Letting management", App.data.regulation.operatingModel.managementPctOfRent + "% of gross rent"],
      ["Insurance", "€" + App.data.regulation.operatingModel.insurance + " a year"],
      ["Legal advice", App.data.regulation.costModel.legalPct + "% of price"],
      ["Resident marginal rate", "30%, with the 50% letting reduction"],
      ["EU/EEA non-resident", "19% of net rental income"],
      ["Non-EU non-resident", "24% of gross rental income"]
    ])));

  grid.appendChild(ui.card({ col: "col-12", eyebrow: "Sources", title: "Where to refresh each figure" },
    el("div", { class: "tablewrap" }, el("table", { class: "data" },
      el("thead", null, el("tr", null, ["Source", "Used for", "Cadence", "Type"].map(h => el("th", { scope: "col", style: h === "Source" || h === "Used for" ? "text-align:left" : "" }, h)))),
      el("tbody", null, d.sources.map(s => el("tr", null,
        el("th", { scope: "row" }, el("a", { href: s.url, target: "_blank", rel: "noopener noreferrer" }, s.name)),
        el("td", { style: "text-align:left;white-space:normal" }, s.used),
        el("td", null, s.cadence),
        el("td", null, App.ui.pill(s.kind === "official" ? "Official" : "Private"))))))))); 

  return grid;
};
