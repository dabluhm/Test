/* Shared helpers: formatting and DOM construction. */
window.App = window.App || {};

App.util = (function () {
  const LOCALE = "en-GB";

  function num(n, dp = 0) {
    if (n === null || n === undefined || Number.isNaN(n)) return "—";
    return n.toLocaleString(LOCALE, { minimumFractionDigits: dp, maximumFractionDigits: dp });
  }

  function eur(n, dp = 0) {
    if (n === null || n === undefined || Number.isNaN(n)) return "—";
    return "€" + num(n, dp);
  }

  /* Compact form for hero and stat-tile values: €1.25M, €545k. */
  function eurCompact(n) {
    if (n === null || n === undefined || Number.isNaN(n)) return "—";
    const a = Math.abs(n);
    if (a >= 1e6) return "€" + (n / 1e6).toLocaleString(LOCALE, { maximumFractionDigits: 2 }) + "m";
    if (a >= 1e4) return "€" + Math.round(n / 1e3).toLocaleString(LOCALE) + "k";
    return eur(n);
  }

  function numCompact(n) {
    const a = Math.abs(n);
    if (a >= 1e6) return (n / 1e6).toLocaleString(LOCALE, { maximumFractionDigits: 2 }) + "m";
    if (a >= 1e4) return Math.round(n / 1e3).toLocaleString(LOCALE) + "k";
    return num(n);
  }

  function pct(n, dp = 1) {
    if (n === null || n === undefined || Number.isNaN(n)) return "—";
    return num(n, dp) + "%";
  }

  function signedPct(n, dp = 1) {
    if (n === null || n === undefined || Number.isNaN(n)) return "—";
    return (n > 0 ? "+" : "") + num(n, dp) + "%";
  }

  /* Delta element. upIsGood=false flips the colour, for costs and prices-to-buyers. */
  function delta(value, opts = {}) {
    const { upIsGood = true, suffix = "", dp = 1 } = opts;
    const cls = Math.abs(value) < 0.05 ? "flat" : (value > 0) === upIsGood ? "up" : "down";
    const arrow = Math.abs(value) < 0.05 ? "→" : value > 0 ? "↑" : "↓";
    return el("span", { class: "delta delta--" + cls }, arrow + " " + signedPct(Math.abs(value) < 0.05 ? 0 : value, dp) + suffix);
  }

  /* el("div", {class:"x"}, child, child) — children may be nodes, strings, arrays, null. */
  function el(tag, attrs, ...children) {
    const node = document.createElement(tag);
    if (attrs) {
      for (const [k, v] of Object.entries(attrs)) {
        if (v === null || v === undefined || v === false) continue;
        if (k === "onClick") node.addEventListener("click", v);
        else if (k === "onInput") node.addEventListener("input", v);
        else if (k === "onChange") node.addEventListener("change", v);
        else if (k === "html") node.innerHTML = v;
        else if (k === "dataset") Object.assign(node.dataset, v);
        else node.setAttribute(k, v === true ? "" : String(v));
      }
    }
    append(node, children);
    return node;
  }

  function svg(tag, attrs) {
    const node = document.createElementNS("http://www.w3.org/2000/svg", tag);
    for (const [k, v] of Object.entries(attrs || {})) {
      if (v === null || v === undefined || v === false) continue;
      node.setAttribute(k, String(v));
    }
    return node;
  }

  function append(node, children) {
    for (const c of children.flat(4)) {
      if (c === null || c === undefined || c === false) continue;
      node.appendChild(c instanceof Node ? c : document.createTextNode(String(c)));
    }
  }

  function clear(node) { while (node.firstChild) node.removeChild(node.firstChild); return node; }

  function cssVar(name) {
    return getComputedStyle(document.documentElement).getPropertyValue(name).trim();
  }

  function slug(s) {
    return String(s).toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/(^-|-$)/g, "");
  }

  /* Nice round axis ticks covering [0, max] or [min, max]. */
  function ticks(min, max, count = 5) {
    if (min === max) { min = 0; max = max || 1; }
    const span = max - min;
    const raw = span / count;
    const mag = Math.pow(10, Math.floor(Math.log10(raw)));
    const norm = raw / mag;
    const step = (norm >= 7.5 ? 10 : norm >= 3.5 ? 5 : norm >= 1.5 ? 2 : 1) * mag;
    const start = Math.floor(min / step) * step;
    const out = [];
    /* Always run past max: a top tick below the maximum lets bars and dots
       render outside the plot. */
    for (let v = start; ; v += step) {
      out.push(Number(v.toFixed(10)));
      if (v >= max - step * 1e-9) break;
      if (out.length > 40) break;
    }
    return out;
  }

  return { num, eur, eurCompact, numCompact, pct, signedPct, delta, el, svg, append, clear, cssVar, slug, ticks, LOCALE };
})();
