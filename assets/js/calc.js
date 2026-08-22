/* Derived metrics: price paths, yields, acquisition costs and the rent-cap test.
   Every assumption used here is surfaced in the UI next to the number it produces. */
window.App = window.App || {};

App.calc = (function () {
  /* Regional price path, anchored on the national index shape and the region's own
     2015-2025 cumulative growth. Documented as a modelled path, not a reported series. */
  function priceSeries(region, national) {
    const idx = national.series.price_index;
    const base = idx[0], end = idx[idx.length - 1];
    const g = 1 + region.growth15 / 100;
    const k = Math.log(g) / Math.log(end / base);
    return idx.map(v => Math.round((region.price * Math.pow(v / end, k)) / 10) * 10);
  }

  /* Rents have grown more slowly than prices over the decade in most regions;
     the path uses the national rent index shape scaled to the region's own level. */
  function rentSeries(region, national) {
    const idx = national.series.rent_index;
    const end = idx[idx.length - 1];
    const g = 1 + (region.growth15 * 0.75) / 100;
    const k = Math.log(g) / Math.log(end / idx[0]);
    return idx.map(v => Math.round(region.rent * Math.pow(v / end, k) * 10) / 10);
  }

  function grossYield(price, monthlyRent) {
    return (monthlyRent * 12 * 100) / price;
  }

  function regionGrossYield(region) {
    return grossYield(region.price, region.rent);
  }

  function bandFee(schedule, price) {
    for (const b of schedule) if (price <= b.upTo) return b.fee;
    return schedule[schedule.length - 1].fee;
  }

  /* Acquisition cost stack. Uses the region's standard rate: reduced rates for
     under-35s, large families and disabled buyers are flagged, not applied. */
  function acquisition(price, region, opts = {}) {
    const cm = App.data.regulation.costModel;
    const isNew = !!opts.isNew;
    const items = [];

    if (isNew) {
      const vatRate = region.id === "CN" ? cm.vatNewCanaries : cm.vatNew;
      items.push({ label: region.id === "CN" ? "IGIC (new build)" : "VAT (new build)", rate: vatRate, amount: (price * vatRate) / 100, kind: "tax" });
      items.push({ label: "Stamp duty (AJD)", rate: region.ajd, amount: (price * region.ajd) / 100, kind: "tax" });
    } else {
      items.push({ label: "Transfer tax (ITP)", rate: region.itp, amount: (price * region.itp) / 100, kind: "tax" });
    }

    items.push({ label: "Notary", amount: bandFee(cm.notary, price), kind: "fee" });
    items.push({ label: "Land registry", amount: bandFee(cm.registry, price), kind: "fee" });
    items.push({ label: "Gestoría", amount: cm.gestoria, kind: "fee" });
    items.push({ label: "Legal advice", rate: cm.legalPct, amount: (price * cm.legalPct) / 100, kind: "fee" });
    if (opts.mortgage) items.push({ label: "Survey and mortgage set-up", amount: cm.surveyMortgage, kind: "fee" });

    const tax = items.filter(i => i.kind === "tax").reduce((a, i) => a + i.amount, 0);
    const fees = items.filter(i => i.kind === "fee").reduce((a, i) => a + i.amount, 0);
    const total = tax + fees;
    return { items, tax, fees, total, pct: (total * 100) / price, allIn: price + total };
  }

  /* Operating model for a let property. profile: resident | eu | noneu. */
  function operating(price, monthlyRent, profile, opts = {}) {
    const om = App.data.regulation.operatingModel;
    const grossAnnual = monthlyRent * 12;
    const vacancy = (grossAnnual * om.vacancyPct) / 100;
    const effective = grossAnnual - vacancy;

    const cadastral = price * 0.55;
    const costs = [
      { label: "IBI (municipal property tax)", amount: (cadastral * om.ibiPct) / 100 },
      { label: "Community fees", amount: (grossAnnual * om.communityPctOfRent) / 100 },
      { label: "Insurance", amount: om.insurance },
      { label: "Maintenance and repairs", amount: (grossAnnual * om.maintenancePctOfRent) / 100 },
      { label: "Letting management", amount: (grossAnnual * om.managementPctOfRent) / 100 }
    ];
    const costTotal = costs.reduce((a, c) => a + c.amount, 0);
    const netBeforeTax = effective - costTotal;

    let tax, taxNote;
    if (profile === "noneu") {
      tax = (effective * 24) / 100;
      taxNote = "24% IRNR on gross rent. Non-EU landlords may not deduct any expenses.";
    } else if (profile === "eu") {
      tax = Math.max(0, netBeforeTax) * 0.19;
      taxNote = "19% IRNR on net rent after deductible expenses (EU/EEA residents).";
    } else {
      tax = Math.max(0, netBeforeTax) * 0.5 * 0.30;
      taxNote = "IRPF at an assumed 30% marginal rate on half the net income, applying the 50% reduction for permanent residential letting.";
    }

    const netAfterTax = netBeforeTax - tax;
    const base = opts.allIn || price;
    return {
      grossAnnual, vacancy, effective, costs, costTotal, netBeforeTax, tax, taxNote, netAfterTax,
      grossYield: (grossAnnual * 100) / price,
      netYield: (netAfterTax * 100) / base,
      base
    };
  }

  /* Which rent rule applies at this address, and what it means for the buyer. */
  function rentRule(region, municipality) {
    const status = region.tensioned.status;
    const muniTensioned = municipality ? !!municipality.tensioned : null;
    if (status === "applied" && muniTensioned !== false) {
      return {
        level: "critical",
        label: "Rent cap applies",
        detail: "The municipality sits inside a declared tensioned area. A new contract on a home let in the past five years is capped at the outgoing rent updated by the reference index. Where the landlord is a large holder, or the home has not been let for five years, the state reference index sets the ceiling."
      };
    }
    if (status === "applied") {
      return {
        level: "warning",
        label: "Region applies caps; this municipality is not declared",
        detail: "The region operates the tensioned-zone regime but this municipality is outside the current declaration. Declarations are renewed on a three-year cycle and the list has been extended before, so treat the position as reviewable rather than settled."
      };
    }
    if (status === "study") {
      return {
        level: "warning",
        label: "Declaration under study",
        detail: "The region has examined declaring tensioned zones without enacting them. Rents are free today; a declaration during the hold period would cap re-letting."
      };
    }
    return {
      level: "good",
      label: "No rent cap",
      detail: "The region has not declared tensioned zones, so new contracts are freely negotiated. Annual updates of a running contract still follow the IRAV index rather than CPI."
    };
  }

  /* Simple affordability: years of median regional household income per 90 m2 home. */
  function affordability(region) {
    return region.ptiYears;
  }

  function medianIncome(region) {
    return Math.round((region.price * 90) / region.ptiYears);
  }

  return { priceSeries, rentSeries, grossYield, regionGrossYield, acquisition, operating, rentRule, affordability, medianIncome, bandFee };
})();
