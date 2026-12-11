  // ---------- Charts ----------

  // ---------- Spa (frontend telemetry) ----------

  // The monitor learns a spa from its page views; the panel lists a spa it serves before any view arrives.
  function isSpa(service) {
    return service.kind === "spa" || (subtabs[service.name] || []).indexOf(SPA_DEFAULT_SUB) !== -1;
  }

  function kindBadge(service) {
    return isSpa(service) ? el("span", { className: "badge badge--spa" }, "spa") : null;
  }

  // The number and its unit, as the stat cards show a time: "1,9 s" or "140 ms".
  function timeParts(milliseconds) {
    return milliseconds >= MS_PER_SECOND ? [fmt(milliseconds / MS_PER_SECOND, 1), "s"] : [fmt(milliseconds, 0), "ms"];
  }

  // CLS has no unit; the other vitals are times. Missing data is "—".
  function vitalParts(name, metric) {
    if (!metric || metric.p75 == null) return ["—", null];
    return name === "CLS" ? [fmt(metric.p75, 2), null] : timeParts(metric.p75);
  }

  function vitalText(name, metric) {
    return vitalParts(name, metric).filter(Boolean).join(" ");
  }

  function vitalBadge(name, metric) {
    if (!metric || metric.p75 == null) return el("span", { className: "muted" }, "—");
    return el("span", { className: "vital " + (VITAL_CLASSES[metric.rating] || "") }, vitalText(name, metric));
  }

  // The rating says where the p75 stands; the good limit is the one the tip gives.
  function vitalDelta(name, metric) {
    var rating = RATING_TEXT[metric && metric.rating];
    return rating ? rating + " · limite " + VITAL_GOOD[name] : "sem dados";
  }

  // The ⓘ button and its tooltip. CSS shows the tip on hover and on focus; aria-describedby links them.
  function info(key) {
    var entry = INFO[key];
    var id = "tip-" + key.toLowerCase();
    return el("span", { className: "info" }, [
      el("button", { type: "button", className: "info__btn", "aria-label": "O que é " + entry.label, "aria-describedby": id }, "i"),
      el("span", { className: "info__tip", role: "tooltip", id: id }, [
        el("strong", null, entry.title), ": " + entry.text,
        entry.limits ? el("span", { className: "limits" }, entry.limits) : null
      ])
    ]);
  }

  function labelWithInfo(key) { return [INFO[key].label, " ", info(key)]; }

  function vitalStat(name, metric) {
    var parts = vitalParts(name, metric);
    return stat(labelWithInfo(name), parts[0], parts[1], vitalDelta(name, metric), metric && VITAL_TONES[metric.rating]);
  }

  function pagesSummary(summary) {
    var rate = summary.error_rate;
    return el("section", { className: "summary", "aria-label": "Resumo das páginas" }, [
      stat(labelWithInfo("views"), fmt(summary.views_per_second, 1), "/s", fmt(summary.views, 0) + " no período"),
      vitalStat("LCP", summary.vitals.LCP),
      vitalStat("INP", summary.vitals.INP),
      vitalStat("CLS", summary.vitals.CLS),
      stat(labelWithInfo("errors"), percent(rate), null, "das visualizações", rate > 0 ? "failing" : null)
    ]);
  }

  function pagesPane() {
    return load(servicePath() + "/pages.json").then(function (data) {
      return [pagesSummary(data.summary), pagesCharts(data.charts), vitalsLegend(),
        data.routes.length ? grid(PAGE_HEADERS, data.routes.map(pageRow), null) : note(MESSAGES.noRequests)];
    });
  }

  function pageRow(route) {
    return row([cell(route.route, "route-path"), cell(fmt(route.views, 0), "num")].concat(
      PAGE_VITALS.map(function (name) { return cell(vitalBadge(name, route.vitals[name]), "num"); })));
  }

  function pagesCharts(charts) {
    return chartsRow([viewsChart(charts), vitalChart("LCP", charts.lcp, charts.step), vitalChart("INP", charts.inp, charts.step)]);
  }

  function viewsChart(charts) {
    return chartConfig({
      title: "Visualizações", step: charts.step, times: column(charts.views, "at"),
      series: [line("visualizações", COLORS.total, column(charts.views, "per_second"), { fill: "#fdf2f1" })],
      format: function (value) { return fmt(value, 1) + " /s"; },
      tick: function (value) { return fmt(value, 1); }
    });
  }

  // The p75 of a vital over time, with its good limit drawn as the dashed line.
  function vitalChart(name, rows, step) {
    return chartConfig({
      title: name + " p75", step: step, times: column(rows, "at"),
      series: [line("p75", COLORS.p95, column(rows, "p75"))],
      limit: VITAL_LIMITS[name],
      format: function (value) { return timeParts(value).join(" "); },
      tick: function (value) { return fmt(value, 0); }
    });
  }

  function vitalsLegend() {
    return el("div", { className: "legend", "aria-label": "Legenda dos selos" }, [
      el("span", null, "Selos pelos limites oficiais dos Web Vitals:"),
      Object.keys(RATING_TEXT).map(function (rating) {
        return el("span", null, el("span", { className: "vital " + VITAL_CLASSES[rating] }, RATING_TEXT[rating]));
      })
    ]);
  }

  function jsErrorsPane() {
    return load(servicePath() + "/browser_errors.json").then(function (data) {
      return data.errors.length ? [data.errors.map(browserErrorRow), note(MESSAGES.jsErrors)] : note(MESSAGES.noJsErrors);
    });
  }

  function browserErrorRow(error) {
    return el("div", { className: "error-row" }, [
      el("div", null, [
        el("span", { className: "error-class" }, error.class),
        el("div", { className: "error-msg" }, error.message),
        el("div", { className: "error-meta" }, [
          error.location || "—", " · página ", el("span", { className: "route-path" }, error.route || "—"),
          " · primeira vez ", ago(error.first_at), " · última ", ago(error.last_at)
        ]),
        browsersChips(error.browsers)
      ]),
      occurrences(error.count),
      error.backtrace.length ? el("pre", { className: "backtrace" }, error.backtrace.join("\n")) : null
    ]);
  }

  // Browser family and major version, with how many errors each had: "Chrome 131 · 24".
  function browsersChips(browsers) {
    return el("div", { className: "chips", "aria-label": "Navegadores" }, Object.keys(browsers).map(function (name) {
      return el("span", { className: "chip" }, name + " · " + fmt(browsers[name], 0));
    }));
  }

  function apisPane() {
    return load(servicePath() + "/browser_calls.json").then(function (data) {
      return data.browser_calls.length
        ? [splitLegend(), grid(API_HEADERS, data.browser_calls.map(callRow), null), note(MESSAGES.calls)]
        : note(MESSAGES.noCalls);
    });
  }

  // Without a value, the service has not sent this operationId yet: it runs a Boto older than the spa's.
  function serviceP95Cell(seconds) {
    var td = cell(ms(seconds), "num");
    if (seconds == null) td.title = "Sem dados do serviço para esta operação no período. O serviço precisa rodar a mesma versão do Boto que o spa, que grava o operationId nas rotas.";
    return td;
  }

  function callRow(call) {
    return row([
      cell(call.ref),
      cell(call.operation, "route-path"),
      cell(fmt(call.calls, 0), "num"),
      cell(ms(call.p50), "num"),
      cell(ms(call.p95), "num"),
      cell(ms(call.p99), "num"),
      serviceP95Cell(call.service_p95),
      cell(latencySplit(call.p95, call.service_p95)),
      cell(percent(call.error_rate), errorClass(call.error_rate, "num"))
    ]);
  }

  // The browser's p95, split into the service's share and the rest (network, ingress, queue).
  // Without the service's number, the bar is only the browser's time.
  function latencySplit(total, service) {
    if (total == null) return "—";
    if (service == null) {
      return el("span", { className: "split", role: "img", "aria-label": ms(total) + " no navegador" },
        el("i", { className: "browser", style: "width:100%" }));
    }
    var local = Math.min(service, total);
    var network = total - local;
    return [el("span", { className: "split", role: "img", "aria-label": ms(local) + " no serviço, " + ms(network) + " de rede" }, [
      el("i", { className: "svc", style: "width:" + share(local, total) }),
      el("i", { className: "net", style: "width:" + share(network, total) })
    ]), el("span", { className: "muted" }, "+" + ms(network))];
  }

  function splitLegend() {
    return el("div", { className: "legend", "aria-label": "Legenda da barra" }, [
      el("span", null, "p95 no navegador, dividido em"),
      el("span", null, [el("i", { className: "svc" }), "tempo no serviço (p95 do :telemetry)"]),
      el("span", null, [el("i", { className: "net" }), "rede, ingress e fila"])
    ]);
  }

  function spaSummaryText(pages) {
    return [
      fmt(pages.views_per_second, 1) + " visualizações/s",
      "LCP p75 " + vitalText("LCP", pages.vitals.LCP),
      "INP p75 " + vitalText("INP", pages.vitals.INP),
      "erros de JS em " + percent(pages.error_rate) + " das visualizações"
    ].join(" · ");
  }

