# Mercado

Spanish real estate market intelligence, with drill-down from the national picture to
a single address: **market** (prices, rents, volume, yields, affordability),
**regulatory** (the 2023 housing law, tensioned zones, regional tax, tourist letting,
foreign-buyer rules) and **listings** (per-property income model, acquisition cost and
the rules that bind that address).

No build step, no dependencies, no framework. Plain HTML, CSS and ES5-compatible
browser JavaScript over JSON data files.

```bash
npm start     # dev server on http://localhost:5173
npm run build # bundle everything into dist/index.html (opens from the file system)
npm run check # headless browser pass: renders + interactions, light/dark/mobile
```

## What it does

| View | Question it answers |
|---|---|
| **Panorama** | What is the national market doing, and why? Prices, rents and incomes indexed since 2015, the supply gap, transaction volume, buyer mix, and the price/yield trade-off across regions. |
| **Regions** | How do the 19 regional markets compare? Sortable on every column, then drill into one for its ten-year path, municipalities, rules and stock. |
| **Regulation** | What rules price a Spanish home? A timeline of every instrument since 2019, six rule areas with the verification each implies, the cost of the same purchase in all 19 regions, and a glossary. |
| **Listings** | What does a specific property actually return? Gross-to-net income model by buyer profile, acquisition cost stack, regulatory flags and price-per-m² comparables. |
| **Method** | Where every number comes from, every modelling assumption, and where to refresh it. |

Three controls in the filter row scope everything below them: **region**, **property
type** (resale or new build, which switches transfer tax for VAT plus stamp duty), and
**buyer profile** (Spanish tax resident, EU/EEA non-resident, non-EU non-resident,
which switches the rental-income tax basis between 19% of net and 24% of gross). A
reference purchase price drives the acquisition-cost comparisons.

## Read this before using any number

The dataset is a **curated reference snapshot with a stated vintage of full-year 2025**,
not a live feed. Levels are indicative approximations compiled from the public sources
in `data/sources.json` and rounded for legibility, so they will not tie out to any one
publisher's latest print.

- Price and rent levels are **asking-price** measures. Deed prices from the notaries and
  registrars run below asking.
- Ten-year regional price and rent paths are **modelled**: the national index shape
  anchored on each region's own cumulative growth (`App.calc.priceSeries`). Read them
  for shape, not as a reported series.
- Listings are **illustrative composites**. No address, agency or vendor is real. The
  schema is the point — wire a portal or MLS feed into it to run the same analysis
  against real stock.
- Regulatory summaries are plain-language descriptions of published instruments, not
  legal advice. Verify against the BOE and the relevant regional gazette. Anything
  marked *Proposed — not law* has not been enacted.

## Layout

```
index.html            dev entry: loads assets + fetches data/
assets/css/app.css    design tokens, components, light and dark themes
assets/js/util.js     formatting, DOM construction, axis ticks
assets/js/charts.js   SVG chart primitives (line, column, bars, stack, scatter, spark)
assets/js/calc.js     price paths, yields, acquisition cost, the rent-cap test
assets/js/views-*.js  the five views plus the two detail pages
assets/js/app.js      state, hash routing, filter row, theme, boot
data/*.json           the dataset (see below)
scripts/serve.mjs     zero-dependency dev server
scripts/build.mjs     inlines everything into dist/index.html
scripts/check.mjs     headless render + interaction check
```

### Data files

| File | Shape |
|---|---|
| `national.json` | headline KPIs, 2015–2025 series, buyer mix, structural notes |
| `regions.json` | 19 autonomous communities: price, rent, volume, foreign share, ITP/AJD rates, tensioned-zone status, tourist regime, drivers |
| `municipalities.json` | 32 municipalities: price, rent, tensioned flag, local tourist rules |
| `regulation.json` | timeline, six rule pillars, cost and operating model constants, glossary |
| `listings.json` | illustrative stock with the fields the analysis needs |
| `sources.json` | every source, what it feeds, its cadence |

### Pointing it at live data

Replace the JSON files, keeping the shapes above. The realistic wiring is INE for the
price index, transactions and mortgages; Ministerio de Vivienda for appraised values and
the state reference rent index; Registradores for foreign-buyer shares; a portal feed for
asking prices, rents and listings; and the regional gazettes for tensioned-zone
declarations. `data/sources.json` carries the link and cadence for each. Nothing in the
app assumes the data is static — `App.load()` is the only fetch point.

## Charts

Charts are hand-rolled SVG, measured before they are drawn so a chart in a narrow card
has the same text size as one in a wide card. Every chart ships a table twin behind a
**Table** toggle, a legend whenever there are two or more series, hover tooltips, and no
dual axes anywhere: where two measures have different units they are indexed to a common
base instead. The categorical palette is validated for colour-vision deficiency against
both the light and dark surfaces.

## Accessibility and themes

Light and dark are both designed, following the viewer's system setting unless the theme
button overrides it. Choice persists in `localStorage` where available. Charts never
carry meaning in colour alone: legend, direct labels and the table twin all repeat it.
Keyboard focus is visible, tables use row and column scopes, and motion respects
`prefers-reduced-motion`.

## Not included

Not investment, tax or legal advice.
