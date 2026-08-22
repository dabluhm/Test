/* SVG chart primitives.
   Charts are measured before they are drawn, so every chart is laid out at 1:1 in
   CSS pixels and text is the same size in a narrow card as in a wide one.
   Specs: 2px lines, <=22px bars with a 4px rounded data-end square at the baseline,
   2px surface gaps between touching fills, 2px surface rings on markers, hairline
   solid gridlines, selective direct labels, a legend for two or more series, and a
   table twin behind a toggle on every chart. */
window.App = window.App || {};

App.charts = (function () {
  const { el, svg, num, clear, cssVar } = App.util;

  /* Charts built into a detached tree cannot measure themselves. They queue their
     draw function; App.render flushes the queue once the tree is in the document. */
  const queue = [];

  function mount(host, draw) {
    queue.push({ host, draw });
  }

  function flush() {
    while (queue.length) {
      const { host, draw } = queue.shift();
      const w = Math.max(260, Math.round(host.clientWidth || host.parentNode.clientWidth || 600));
      clear(host);
      host.appendChild(draw(w));
      host.dataset.width = w;
    }
  }

  function shell(opts) {
    const { legend = [], tableNode, caption } = opts;
    const host = el("div", { class: "chart-host" });
    const plot = el("div", { class: "chart-plot", dataset: { show: "1" } }, host);
    const tableWrap = el("div", { class: "chart-table", dataset: { show: "0" } }, tableNode || null);
    const toggle = el("button", {
      class: "toggle", type: "button", "aria-pressed": "false", title: "Show the values as a table"
    }, "Table");
    toggle.addEventListener("click", () => {
      const on = toggle.getAttribute("aria-pressed") === "true";
      toggle.setAttribute("aria-pressed", String(!on));
      plot.dataset.show = on ? "1" : "0";
      tableWrap.dataset.show = on ? "0" : "1";
    });

    const bar = el("div", { class: "chart__bar" },
      legend.length > 1
        ? el("div", { class: "chart__legend" }, legend.map(s =>
            el("span", null,
              el("i", { class: "chart__key" + (s.shape === "dot" ? " chart__key--dot" : ""), style: "background:" + s.color }),
              s.name)))
        : null,
      el("div", { class: "chart__tools" }, tableNode ? toggle : null));

    const root = el("div", { class: "chart" }, bar, plot, tableWrap,
      caption ? el("p", { class: "chart__caption" }, caption) : null);
    return { root, plot, host };
  }

  function table(headers, rows) {
    return el("div", { class: "tablewrap" },
      el("table", { class: "data" },
        el("thead", null, el("tr", null, headers.map(h => el("th", { scope: "col" }, h)))),
        el("tbody", null, rows.map(r => el("tr", null, r.map((c, i) =>
          el(i === 0 ? "th" : "td", i === 0 ? { scope: "row" } : null, c)))))));
  }

  function tip(plot) {
    const node = el("div", { class: "tooltip", role: "status" });
    plot.appendChild(node);
    return {
      show(x, y, html) {
        node.innerHTML = html;
        node.dataset.show = "1";
        const w = plot.clientWidth;
        let left = x + 14;
        if (left + node.offsetWidth > w - 4) left = x - node.offsetWidth - 14;
        node.style.left = Math.max(2, left) + "px";
        node.style.top = Math.max(2, y - node.offsetHeight - 10) + "px";
      },
      hide() { node.dataset.show = "0"; }
    };
  }

  /* Drops leading ticks that leave a wide empty margin below the data. */
  function trimTicks(list, min) {
    const out = list.slice();
    while (out.length > 3 && out[1] <= min) out.shift();
    return out;
  }

  function gridAndAxis(g, { x0, x1, y1, tickVals, scaleY, fmtY }) {
    const line = cssVar("--line"), muted = cssVar("--muted");
    for (const t of tickVals) {
      const y = scaleY(t);
      g.appendChild(svg("line", { x1: x0, x2: x1, y1: y, y2: y, stroke: line, "stroke-width": 1 }));
      const lbl = svg("text", { x: x0 - 8, y: y + 3.5, "text-anchor": "end", fill: muted, "font-size": 10.5, "font-family": "var(--font-mono)" });
      lbl.textContent = fmtY(t);
      g.appendChild(lbl);
    }
    g.appendChild(svg("line", { x1: x0, x2: x1, y1, y2: y1, stroke: cssVar("--line-strong"), "stroke-width": 1 }));
  }

  function axisText(g, x, y, text, opts = {}) {
    const t = svg("text", {
      x, y, fill: opts.fill || cssVar("--muted"), "font-size": opts.size || 10.5,
      "font-family": opts.mono === false ? "var(--font-body)" : "var(--font-mono)",
      "text-anchor": opts.anchor || "middle", "font-weight": opts.weight || 400,
      transform: opts.transform || null, "letter-spacing": opts.tracking || null
    });
    t.textContent = text;
    g.appendChild(t);
    return t;
  }

  /* ---------------------------------------------------- line: crosshair chart */
  function line(opts) {
    const {
      labels, series, height = 250, fmtValue = v => num(v, 0), fmtAxis = v => num(v, 0),
      yZero = false, caption, endLabels = true
    } = opts;

    const { root, plot, host } = shell({
      legend: series.map(s => ({ name: s.name, color: s.color })),
      tableNode: table([opts.xLabel || "Period", ...series.map(s => s.name)],
        labels.map((l, i) => [String(l), ...series.map(s => fmtValue(s.values[i]))])),
      caption
    });

    mount(host, function draw(W) {
      const padL = 48, padR = endLabels && series.length <= 4 ? 58 : 14, padT = 14, padB = 26;
      const x0 = padL, x1 = W - padR, y0 = padT, y1 = height - padB;
      const all = series.flatMap(s => s.values).filter(v => typeof v === "number");
      let lo = Math.min(...all), hi = Math.max(...all);
      const pad = (hi - lo) * 0.12 || 1;
      lo = yZero ? 0 : lo - pad;
      hi = hi + pad;
      let tickVals = App.util.ticks(lo, hi, 4);
      if (yZero) tickVals = tickVals.filter(t => t >= 0);
      else tickVals = trimTicks(tickVals, Math.min(...all));
      lo = Math.min(lo, tickVals[0]); hi = Math.max(hi, tickVals[tickVals.length - 1]);

      const sx = i => x0 + (labels.length === 1 ? 0 : (i * (x1 - x0)) / (labels.length - 1));
      const sy = v => y1 - ((v - lo) / (hi - lo)) * (y1 - y0);

      const node = svg("svg", { viewBox: `0 0 ${W} ${height}`, width: W, height, role: "img", "aria-label": opts.ariaLabel || "Line chart" });
      const g = svg("g", {});
      node.appendChild(g);
      gridAndAxis(g, { x0, x1, y1, tickVals, scaleY: sy, fmtY: fmtAxis });

      const step = Math.ceil(labels.length / Math.max(3, Math.floor((x1 - x0) / 70)));
      labels.forEach((l, i) => {
        if (i % step !== 0 && i !== labels.length - 1) return;
        axisText(g, sx(i), height - 8, String(l));
      });

      series.forEach(s => {
        if (s.area) {
          const d = s.values.map((v, i) => `${i ? "L" : "M"}${sx(i)},${sy(v)}`).join("") +
            `L${sx(s.values.length - 1)},${y1}L${sx(0)},${y1}Z`;
          g.appendChild(svg("path", { d, fill: s.color, "fill-opacity": 0.10, stroke: "none" }));
        }
        g.appendChild(svg("path", {
          d: s.values.map((v, i) => `${i ? "L" : "M"}${sx(i)},${sy(v)}`).join(""),
          fill: "none", stroke: s.color, "stroke-width": 2, "stroke-linejoin": "round", "stroke-linecap": "round"
        }));
      });

      const surface = cssVar("--surface");
      series.forEach(s => {
        const i = s.values.length - 1;
        g.appendChild(svg("circle", { cx: sx(i), cy: sy(s.values[i]), r: 4.5, fill: s.color, stroke: surface, "stroke-width": 2 }));
      });

      /* Direct end labels only where they will not collide — never stacked. */
      if (endLabels && series.length <= 4) {
        const ys = series.map(s => sy(s.values[s.values.length - 1])).sort((a, b) => a - b);
        if (!ys.some((y, i) => i > 0 && Math.abs(y - ys[i - 1]) < 14)) {
          series.forEach(s => {
            const i = s.values.length - 1;
            axisText(g, sx(i) + 9, sy(s.values[i]) + 4, fmtValue(s.values[i]),
              { anchor: "start", fill: cssVar("--ink-2"), size: 11.5, weight: 600, mono: false });
          });
        }
      }

      const cross = svg("line", { x1: 0, x2: 0, y1: y0, y2: y1, stroke: cssVar("--line-strong"), "stroke-width": 1, opacity: 0 });
      g.appendChild(cross);
      const dots = series.map(s => {
        const c = svg("circle", { r: 4.5, fill: s.color, stroke: surface, "stroke-width": 2, opacity: 0 });
        g.appendChild(c);
        return c;
      });
      g.appendChild(svg("rect", { x: x0, y: y0, width: Math.max(1, x1 - x0), height: Math.max(1, y1 - y0), fill: "transparent" }));

      const tt = tip(plot);
      node.addEventListener("mousemove", evt => {
        const r = node.getBoundingClientRect();
        const ux = evt.clientX - r.left;
        let idx = Math.round(((ux - x0) / (x1 - x0)) * (labels.length - 1));
        idx = Math.max(0, Math.min(labels.length - 1, idx));
        cross.setAttribute("x1", sx(idx)); cross.setAttribute("x2", sx(idx)); cross.setAttribute("opacity", 1);
        series.forEach((s, k) => {
          dots[k].setAttribute("cx", sx(idx));
          dots[k].setAttribute("cy", sy(s.values[idx]));
          dots[k].setAttribute("opacity", 1);
        });
        tt.show(sx(idx), sy(series[0].values[idx]),
          `<div class="tooltip__title">${labels[idx]}</div>` + series.map(s =>
            `<div class="tooltip__row"><span><i class="chart__key" style="display:inline-block;background:${s.color}"></i> ${s.name}</span><b>${fmtValue(s.values[idx])}</b></div>`).join(""));
      });
      node.addEventListener("mouseleave", () => {
        tt.hide(); cross.setAttribute("opacity", 0); dots.forEach(d => d.setAttribute("opacity", 0));
      });
      return node;
    });

    return root;
  }

  /* ------------------------------------------------------------ column chart */
  function column(opts) {
    const {
      labels, values, color, height = 240, fmtValue = v => num(v, 0),
      fmtAxis = v => App.util.numCompact(v), caption, name = "Value", labelLast = true
    } = opts;

    const { root, plot, host } = shell({
      legend: [],
      tableNode: table([opts.xLabel || "Period", name], labels.map((l, i) => [String(l), fmtValue(values[i])])),
      caption
    });

    mount(host, function draw(W) {
      const padL = 48, padR = 12, padT = 28, padB = 26;
      const x0 = padL, x1 = W - padR, y0 = padT, y1 = height - padB;
      const tickVals = App.util.ticks(0, Math.max(...values), 4);
      const top = tickVals[tickVals.length - 1];
      const sy = v => y1 - (v / top) * (y1 - y0);

      const node = svg("svg", { viewBox: `0 0 ${W} ${height}`, width: W, height, role: "img", "aria-label": opts.ariaLabel || "Column chart" });
      const g = svg("g", {});
      node.appendChild(g);
      gridAndAxis(g, { x0, x1, y1, tickVals, scaleY: sy, fmtY: fmtAxis });

      const band = (x1 - x0) / values.length;
      const w = Math.min(22, Math.max(3, band - 2));
      const every = Math.ceil(values.length / Math.max(3, Math.floor((x1 - x0) / 70)));

      values.forEach((v, i) => {
        const cx = x0 + band * i + band / 2;
        const x = cx - w / 2, y = sy(v), h = Math.max(1, y1 - y);
        const r = Math.min(4, w / 2, h);
        g.appendChild(svg("path", {
          d: `M${x},${y1}L${x},${y + r}Q${x},${y} ${x + r},${y}L${x + w - r},${y}Q${x + w},${y} ${x + w},${y + r}L${x + w},${y1}Z`,
          fill: color
        }));
        if (i % every === 0 || i === values.length - 1) axisText(g, cx, height - 8, String(labels[i]));
      });

      if (labelLast) {
        const i = values.length - 1;
        axisText(g, x0 + band * i + band / 2, sy(values[i]) - 8, fmtValue(values[i]),
          { fill: cssVar("--ink-2"), size: 11.5, weight: 600, mono: false });
      }

      const tt = tip(plot);
      values.forEach((v, i) => {
        const cx = x0 + band * i + band / 2;
        const hit = svg("rect", { x: cx - band / 2, y: y0, width: band, height: Math.max(1, y1 - y0), fill: "transparent" });
        hit.addEventListener("mousemove", () => tt.show(cx, sy(v),
          `<div class="tooltip__title">${labels[i]}</div><div class="tooltip__row"><span>${name}</span><b>${fmtValue(v)}</b></div>`));
        hit.addEventListener("mouseleave", () => tt.hide());
        g.appendChild(hit);
      });
      return node;
    });

    return root;
  }

  /* --------------------------------------------------- horizontal rank bars */
  function bars(opts) {
    const {
      rows, color, highlight, fmtValue = v => num(v, 0), rowH = 28, caption,
      onSelect, name = "Value", labelWidth = 150
    } = opts;

    const { root, plot, host } = shell({
      legend: [],
      tableNode: table([opts.xLabel || "Item", name], rows.map(r => [r.label, fmtValue(r.value)])),
      caption
    });

    mount(host, function draw(W) {
      const padT = 4, padB = 4;
      const height = padT + padB + rows.length * rowH;
      const valueRoom = 78;
      const x0 = Math.min(labelWidth, Math.round(W * 0.42));
      const x1 = Math.max(x0 + 40, W - valueRoom);
      const hi = Math.max(...rows.map(r => r.value));

      const node = svg("svg", { viewBox: `0 0 ${W} ${height}`, width: W, height, role: "img", "aria-label": opts.ariaLabel || "Ranking bar chart" });
      const g = svg("g", {});
      node.appendChild(g);
      const tt = tip(plot);
      const emph = cssVar("--seq-550");

      rows.forEach((r, i) => {
        const isSel = highlight && r.id === highlight;
        const y = padT + i * rowH;
        const barH = Math.min(14, rowH - 10);
        const by = y + (rowH - barH) / 2;
        const w = Math.max(2, (r.value / hi) * (x1 - x0));
        const rad = Math.min(4, barH / 2, w);
        g.appendChild(svg("path", {
          d: `M${x0},${by}L${x0 + w - rad},${by}Q${x0 + w},${by} ${x0 + w},${by + rad}L${x0 + w},${by + barH - rad}Q${x0 + w},${by + barH} ${x0 + w - rad},${by + barH}L${x0},${by + barH}Z`,
          fill: isSel ? emph : color
        }));
        axisText(g, x0 - 10, y + rowH / 2 + 4, r.label,
          { anchor: "end", fill: isSel ? cssVar("--ink") : cssVar("--ink-2"), size: 12.5, weight: isSel ? 700 : 400, mono: false });
        axisText(g, x0 + w + 8, y + rowH / 2 + 4, fmtValue(r.value),
          { anchor: "start", fill: cssVar("--ink-2"), size: 12, weight: 600, mono: false });

        const hit = svg("rect", { x: 0, y, width: W, height: rowH, fill: "transparent", style: onSelect ? "cursor:pointer" : "" });
        hit.addEventListener("mousemove", () => tt.show(x0 + w, y + rowH / 2,
          `<div class="tooltip__title">${r.label}</div><div class="tooltip__row"><span>${name}</span><b>${fmtValue(r.value)}</b></div>` +
          (r.note ? `<div class="tooltip__row"><span>${r.note}</span></div>` : "")));
        hit.addEventListener("mouseleave", () => tt.hide());
        if (onSelect) hit.addEventListener("click", () => onSelect(r));
        g.appendChild(hit);
      });
      return node;
    });

    return root;
  }

  /* ------------------------------------------ single stacked part-to-whole bar */
  function stack(opts) {
    const { parts, colors, fmtValue = v => num(v, 1) + "%", caption } = opts;
    const { root, plot, host } = shell({
      legend: parts.map((p, i) => ({ name: p.label, color: colors[i] })),
      tableNode: table(["Segment", "Share"], parts.map(p => [p.label, fmtValue(p.value)])),
      caption
    });

    mount(host, function draw(W) {
      const total = parts.reduce((a, p) => a + p.value, 0);
      const gap = 2, barH = 28, y = 6, height = barH + 14;
      const node = svg("svg", { viewBox: `0 0 ${W} ${height}`, width: W, height, role: "img", "aria-label": opts.ariaLabel || "Composition bar" });
      const g = svg("g", {});
      node.appendChild(g);
      const tt = tip(plot);

      let x = 0;
      parts.forEach((p, i) => {
        const w = (p.value / total) * (W - gap * (parts.length - 1));
        g.appendChild(svg("rect", { x, y, width: w, height: barH, fill: colors[i] }));
        const text = fmtValue(p.value);
        /* Inside only when it fits with padding; otherwise the legend carries it. */
        if (w > text.length * 7.5 + 18) {
          axisText(g, x + 9, y + barH / 2 + 4.5, text, { anchor: "start", fill: "#ffffff", size: 12.5, weight: 600, mono: false });
        }
        const cx = x + w / 2;
        const hit = svg("rect", { x, y: 0, width: w, height, fill: "transparent" });
        hit.addEventListener("mousemove", () => tt.show(cx, y + barH,
          `<div class="tooltip__title">${p.label}</div><div class="tooltip__row"><span>Share</span><b>${fmtValue(p.value)}</b></div>`));
        hit.addEventListener("mouseleave", () => tt.hide());
        g.appendChild(hit);
        x += w + gap;
      });
      return node;
    });

    return root;
  }

  /* ------------------------------------------------------------- scatter plot */
  function scatter(opts) {
    const {
      points, color, highlight, height = 300, xLabel, yLabel,
      fmtX = v => num(v), fmtY = v => num(v, 1), caption, onSelect
    } = opts;

    const { root, plot, host } = shell({
      legend: [],
      tableNode: table([opts.itemLabel || "Item", xLabel, yLabel], points.map(p => [p.label, fmtX(p.x), fmtY(p.y)])),
      caption
    });

    mount(host, function draw(W) {
      const padL = 52, padR = 34, padT = 16, padB = 42;
      const x0 = padL, x1 = W - padR, y0 = padT, y1 = height - padB;
      const xs = points.map(p => p.x), ys = points.map(p => p.y);
      const xMin = Math.min(...xs), yMin = Math.min(...ys);
      const xTicks = trimTicks(App.util.ticks(xMin * 0.9, Math.max(...xs) * 1.05, 5), xMin);
      const yTicks = trimTicks(App.util.ticks(yMin * 0.92, Math.max(...ys) * 1.05, 4), yMin);
      const xLo = xTicks[0], xHi = xTicks[xTicks.length - 1];
      const yLo = yTicks[0], yHi = yTicks[yTicks.length - 1];
      const sx = v => x0 + ((v - xLo) / (xHi - xLo)) * (x1 - x0);
      const sy = v => y1 - ((v - yLo) / (yHi - yLo)) * (y1 - y0);

      const node = svg("svg", { viewBox: `0 0 ${W} ${height}`, width: W, height, role: "img", "aria-label": opts.ariaLabel || "Scatter plot" });
      const g = svg("g", {});
      node.appendChild(g);
      gridAndAxis(g, { x0, x1, y1, tickVals: yTicks, scaleY: sy, fmtY });

      const every = xTicks.length > Math.floor((x1 - x0) / 70) ? 2 : 1;
      xTicks.forEach((t, i) => { if (i % every === 0) axisText(g, sx(t), height - 24, fmtX(t)); });
      axisText(g, (x0 + x1) / 2, height - 6, xLabel.toUpperCase(), { tracking: "0.08em" });
      axisText(g, 13, (y0 + y1) / 2, yLabel.toUpperCase(), { tracking: "0.08em", transform: `rotate(-90 13 ${(y0 + y1) / 2})` });

      const tt = tip(plot);
      const surface = cssVar("--surface"), emph = cssVar("--seq-700");

      points.forEach(p => {
        const isSel = highlight && p.id === highlight;
        const cx = sx(p.x), cy = sy(p.y);
        g.appendChild(svg("circle", { cx, cy, r: isSel ? 6.5 : 5, fill: isSel ? emph : color, stroke: surface, "stroke-width": 2 }));
        if (isSel || p.always) {
          const right = cx > x0 + (x1 - x0) * 0.72;
          axisText(g, cx + (right ? -10 : 10), cy + 4, p.label,
            { anchor: right ? "end" : "start", fill: cssVar("--ink-2"), size: 11.5, weight: 600, mono: false });
        }
        const hit = svg("circle", { cx, cy, r: 13, fill: "transparent", style: onSelect ? "cursor:pointer" : "" });
        hit.addEventListener("mousemove", () => tt.show(cx, cy,
          `<div class="tooltip__title">${p.label}</div>` +
          `<div class="tooltip__row"><span>${xLabel}</span><b>${fmtX(p.x)}</b></div>` +
          `<div class="tooltip__row"><span>${yLabel}</span><b>${fmtY(p.y)}</b></div>`));
        hit.addEventListener("mouseleave", () => tt.hide());
        if (onSelect) hit.addEventListener("click", () => onSelect(p));
        g.appendChild(hit);
      });
      return node;
    });

    return root;
  }

  /* ------------------------------------------------ sparkline for stat tiles */
  function spark(values, opts = {}) {
    const w = 110, h = 26, pad = 3;
    const lo = Math.min(...values), hi = Math.max(...values);
    const sx = i => pad + (i * (w - pad * 2)) / (values.length - 1);
    const sy = v => h - pad - ((v - lo) / (hi - lo || 1)) * (h - pad * 2);
    const node = svg("svg", { viewBox: `0 0 ${w} ${h}`, width: w, height: h, "aria-hidden": "true", style: "display:block" });
    node.appendChild(svg("path", {
      d: values.map((v, i) => `${i ? "L" : "M"}${sx(i)},${sy(v)}`).join(""),
      fill: "none", stroke: opts.color || cssVar("--line-strong"), "stroke-width": 2, "stroke-linecap": "round", "stroke-linejoin": "round"
    }));
    node.appendChild(svg("circle", {
      cx: sx(values.length - 1), cy: sy(values[values.length - 1]), r: 3,
      fill: opts.accent || cssVar("--s1"), stroke: cssVar("--surface"), "stroke-width": 2
    }));
    return node;
  }

  return { line, column, bars, stack, scatter, spark, table, shell, flush, mount };
})();
