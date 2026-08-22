/* Shell: state, hash routing, the single filter row, theme, boot. */
window.App = window.App || {};

App.state = {
  view: "panorama",
  /* regionId is the global scope set in the filter row; routeRegion is the region
     the URL is drilled into. Keeping them apart is what lets "Regions" and the
     breadcrumb return to the list while the scope stays put. */
  regionId: null,
  routeRegion: null,
  listingRef: null,
  segment: "resale",
  profile: "resident",
  refPrice: 300000,
  sort: "yield",
  sortKey: "price",
  sortDir: -1
};

App.TABS = [
  { id: "panorama", label: "Panorama", hash: "#/panorama" },
  { id: "regions", label: "Regions", hash: "#/regions" },
  { id: "regulation", label: "Regulation", hash: "#/regulation" },
  { id: "listings", label: "Listings", hash: "#/listings" },
  { id: "sources", label: "Method", hash: "#/sources" }
];

App.go = function (hash) {
  if (location.hash === hash) App.render();
  else location.hash = hash;
};

App.parseHash = function () {
  const raw = (location.hash || "#/panorama").replace(/^#\/?/, "");
  const [view, param] = raw.split("/");
  const s = App.state;
  s.view = App.TABS.some(t => t.id === view) ? view : "panorama";
  s.routeRegion = s.view === "regions" && param ? param : null;
  if (s.routeRegion) s.regionId = s.routeRegion;
  s.listingRef = s.view === "listings" ? (param || null) : null;
};

/* ------------------------------------------------------------------ theme */
App.theme = (function () {
  const KEY = "mercado-theme";
  function read() { try { return localStorage.getItem(KEY); } catch (e) { return null; } }
  function write(v) { try { v ? localStorage.setItem(KEY, v) : localStorage.removeItem(KEY); } catch (e) { /* private mode */ } }
  function apply(v) {
    if (v === "light" || v === "dark") document.documentElement.setAttribute("data-theme", v);
    else document.documentElement.removeAttribute("data-theme");
  }
  function init() { apply(read()); }
  function cycle() {
    const order = [null, "light", "dark"];
    const cur = read();
    const next = order[(order.indexOf(cur) + 1) % order.length];
    write(next); apply(next);
    return next;
  }
  function label() { return read() === "light" ? "Light" : read() === "dark" ? "Dark" : "System"; }
  return { init, cycle, label };
})();

/* -------------------------------------------------------------- chrome ---- */
function topbar() {
  const { el } = App.util;
  const tabs = el("nav", { class: "tabs", "aria-label": "Views" },
    App.TABS.map(t => el("button", {
      class: "tab", type: "button",
      "aria-current": App.state.view === t.id ? "page" : null,
      onClick: () => App.go(t.hash)
    }, t.label)));

  const themeBtn = el("button", {
    class: "iconbtn", type: "button", title: "Theme: " + App.theme.label(),
    "aria-label": "Change theme, currently " + App.theme.label()
  }, "◐");
  themeBtn.addEventListener("click", () => { App.theme.cycle(); App.render(); });

  return el("header", { class: "topbar" },
    el("div", { class: "topbar__inner" },
      el("div", { class: "brand" },
        el("span", { class: "brand__mark" }, "Mercado", el("span", null, ".")),
        el("span", { class: "brand__sub" }, "Spanish housing market intelligence")),
      tabs, themeBtn));
}

function filterbar() {
  const { el, eur } = App.util;
  const s = App.state;
  const d = App.data;

  const regionSel = el("select", {
    "aria-label": "Region scope",
    onChange: e => {
      s.regionId = e.target.value || null;
      if (s.view === "regions" && s.regionId) App.go("#/regions/" + s.regionId);
      else if (s.view === "regions") App.go("#/regions");
      else App.render();
    }
  },
    el("option", { value: "" }, "All Spain"),
    [...d.regions].sort((a, b) => a.short.localeCompare(b.short))
      .map(r => el("option", { value: r.id, selected: s.regionId === r.id }, r.short)));

  const segSel = el("select", {
    "aria-label": "Property type",
    onChange: e => { s.segment = e.target.value; App.render(); }
  },
    el("option", { value: "resale", selected: s.segment === "resale" }, "Resale"),
    el("option", { value: "new", selected: s.segment === "new" }, "New build"));

  const profSel = el("select", {
    "aria-label": "Buyer profile",
    onChange: e => { s.profile = e.target.value; App.render(); }
  },
    el("option", { value: "resident", selected: s.profile === "resident" }, "Spanish tax resident"),
    el("option", { value: "eu", selected: s.profile === "eu" }, "EU/EEA non-resident"),
    el("option", { value: "noneu", selected: s.profile === "noneu" }, "Non-EU non-resident"));

  const priceInput = el("input", {
    type: "number", min: "50000", max: "3000000", step: "25000", value: String(s.refPrice),
    "aria-label": "Reference purchase price in euros", style: "width:130px",
    onChange: e => {
      const v = Number(e.target.value);
      s.refPrice = Number.isFinite(v) && v > 0 ? Math.round(v) : 300000;
      App.render();
    }
  });

  const sortSel = el("select", {
    "aria-label": "Sort listings",
    onChange: e => { s.sort = e.target.value; App.render(); }
  },
    el("option", { value: "yield", selected: s.sort === "yield" }, "Highest gross yield"),
    el("option", { value: "price", selected: s.sort === "price" }, "Lowest price"),
    el("option", { value: "priceDesc", selected: s.sort === "priceDesc" }, "Highest price"),
    el("option", { value: "ppm", selected: s.sort === "ppm" }, "Lowest €/m²"));

  const field = (label, node) => el("div", { class: "field" }, el("label", null, label), node);

  return el("div", { class: "filterbar" },
    el("div", { class: "filterbar__inner" },
      field("Region", regionSel),
      field("Property type", segSel),
      field("Buyer profile", profSel),
      field("Reference price", priceInput),
      App.state.view === "listings" && !App.state.listingRef ? field("Sort", sortSel) : null,
      el("div", { class: "filter-note" },
        "Snapshot " + App.data.national.meta.snapshot + " · curated dataset",
        el("br"),
        el("a", { href: "#/sources" }, "Method and sources"))));
}

function footer() {
  const { el } = App.util;
  return el("footer", { class: "foot" },
    el("p", null,
      "Mercado is an analysis tool built on a curated reference dataset with a stated vintage of ",
      App.data.national.meta.snapshot,
      ". Figures are indicative approximations of published statistics, listings are illustrative composites rather than real properties, and regulatory summaries are plain-language descriptions of published instruments. None of it is investment, tax or legal advice. Refresh against the primary sources before relying on any number here."),
    el("p", null, el("a", { href: "#/sources" }, "Method and sources"), " · Built to be re-pointed at live INE, Mitma, Registradores and portal feeds."));
}

/* ------------------------------------------------------------------ render */
App.render = function () {
  const { el, clear } = App.util;
  const root = document.getElementById("app");
  const scroll = window.scrollY;
  clear(root);

  root.appendChild(topbar());
  root.appendChild(filterbar());

  const shell = el("main", { class: "shell", id: "main" });
  const s = App.state;
  let view;
  if (s.view === "regions" && s.routeRegion) view = App.views.regionDetail(s);
  else if (s.view === "regions") view = App.views.regions(s);
  else if (s.view === "regulation") view = App.views.regulation(s);
  else if (s.view === "listings" && s.listingRef) view = App.views.listingDetail(s);
  else if (s.view === "listings") view = App.views.listings(s);
  else if (s.view === "sources") view = App.views.sources(s);
  else view = App.views.panorama(s);

  shell.appendChild(view);
  shell.appendChild(footer());
  root.appendChild(shell);
  App.charts.flush();
  window.scrollTo(0, Math.min(scroll, document.body.scrollHeight));
};

App.boot = function (data) {
  App.data = data;
  App.theme.init();
  App.parseHash();
  window.addEventListener("hashchange", () => { App.parseHash(); App.render(); window.scrollTo(0, 0); });
  if (window.matchMedia) {
    const mq = window.matchMedia("(prefers-color-scheme: dark)");
    const onChange = () => App.render();
    if (mq.addEventListener) mq.addEventListener("change", onChange);
  }
  let resizeTimer = null;
  let lastWidth = window.innerWidth;
  window.addEventListener("resize", () => {
    if (Math.abs(window.innerWidth - lastWidth) < 24) return;
    lastWidth = window.innerWidth;
    clearTimeout(resizeTimer);
    resizeTimer = setTimeout(() => App.render(), 160);
  });
  App.render();
};

App.load = function () {
  if (window.__DATA__) return Promise.resolve(window.__DATA__);
  const files = { national: "national", regions: "regions", municipalities: "municipalities", regulation: "regulation", listings: "listings", sources: "sources" };
  return Promise.all(Object.values(files).map(f => fetch("data/" + f + ".json").then(r => {
    if (!r.ok) throw new Error("Could not load data/" + f + ".json (" + r.status + ")");
    return r.json();
  }))).then(list => {
    const out = {};
    Object.keys(files).forEach((k, i) => { out[k] = list[i]; });
    return out;
  });
};

document.addEventListener("DOMContentLoaded", () => {
  App.load().then(App.boot).catch(err => {
    document.getElementById("app").innerHTML =
      '<div class="empty" style="padding:64px 24px">' +
      '<p><b>The dataset did not load.</b></p><p>' + String(err.message || err) + '</p>' +
      '<p>Opening index.html straight from the file system blocks the data fetch. Run <code>npm start</code> and open the printed address, ' +
      'or open <code>dist/index.html</code>, which has the data inlined.</p></div>';
  });
});
