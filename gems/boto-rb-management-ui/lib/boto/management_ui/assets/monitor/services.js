  // ---------- Solution overview ----------

  function openSolution() {
    state.service = null;
    $("#view-title", root).textContent = "Solution";
    show(Promise.all([load("/solution.json"), load("/services.json")]), function (pair) {
      renderSolution(pair[0], pair[1].services);
    });
  }

  function renderSolution(solution, services) {
    fillSource(solution);
    fill(content, services.length ? [summary(solution), servicesCard(services)] : note(MESSAGES.empty));
    drawAll(content);
  }

  // tone: "failing" (red), "warn" (amber) or nothing.
  function stat(label, value, unit, delta, tone) {
    return el("div", { className: "stat" }, [
      el("div", { className: "stat__label" }, label),
      el("div", { className: "stat__value" + (tone ? " stat__value--" + tone : "") }, [value, unit ? el("small", null, unit) : null]),
      el("div", { className: "stat__delta" }, delta)
    ]);
  }

  // Only request and error numbers: CPU and memory belong to each service, not to the solution.
  function summary(solution) {
    var rate = solution.error_rate;
    return el("section", { className: "summary", "aria-label": "Resumo" }, [
      stat("Requests", fmt(solution.requests_per_second, 1), "req/s", "média " + PERIOD_LABELS[solution.period] + " · " + fmt(solution.requests, 0) + " requests"),
      stat("Latência p95", msValue(solution.latency.p95), "ms", "p50 " + ms(solution.latency.p50) + " · p99 " + ms(solution.latency.p99)),
      stat("Erros (5xx)", rate == null ? "—" : fmt(rate * 100, 1), "%", "sobre os requests do período", rate > 0 ? "failing" : null),
      stat("Em andamento", fmt(solution.in_flight, 0), "requests", fmt(solution.streams_open, 0) + " streams abertos · agora")
    ]);
  }

  function servicesCard(services) {
    var hasSpa = services.some(isSpa);
    return card("Serviços", "clique num serviço para ver as rotas, os erros, os traces e o runtime", [
      grid(SERVICE_HEADERS, services.map(serviceRow), "compact"),
      hasSpa ? el("p", { className: "callout" }, MESSAGES.spaColumns) : null
    ]);
  }

  function serviceRow(service) {
    return row([
      cell([el("strong", null, service.name), kindBadge(service)]),
      cell(service.instances, "num"),
      cell(spark(service.spark)),
      cell(fmt(service.requests_per_second, 1), "num"),
      cell(ms(service.latency.p50), "num"),
      cell(ms(service.latency.p95), "num"),
      cell(ms(service.latency.p99), "num"),
      cell(percent(service.error_rate), errorClass(service.error_rate, "num")),
      cell(usageCell(service.cpu, service.cpu_limit, cpuValue)),
      cell(usageCell(service.memory, service.memory_limit, memory))
    ], function () { openService(service.name); });
  }

  // ---------- One service ----------

  function openService(name, sub) {
    if (name !== state.service) state.traceId = null;
    state.service = name;
    state.sub = sub || null;
    $("#view-title", root).textContent = "Solution · " + name;
    show(loadService(name), function (loaded) {
      renderService(loaded.service, loaded.counts, loaded.pages);
    });
  }

  // The detail is drawn under the list, which can be 50 rows long: showSub scrolls it into view once drawn.
  function openTrace(traceId) {
    state.traceId = traceId;
    state.scrollToTrace = true;
    openService(state.service, "traces");
  }

  // Fetches what the header and the sub tabs need. A spa adds its pages summary and its JS error count.
  function loadService(name) {
    var path = servicePath(name);
    return Promise.all([load("/services.json"), load(path + "/errors.json"), load(path + "/n_plus_ones.json")]).then(function (results) {
      var service = results[0].services.find(function (entry) { return entry.name === name; });
      var loaded = {
        service: service, pages: null,
        counts: { errors: results[1].errors.length, n_plus_one: results[2].n_plus_ones.length }
      };
      return service && isSpa(service) ? loadSpaHead(path, loaded) : loaded;
    });
  }

  function loadSpaHead(path, loaded) {
    return Promise.all([load(path + "/pages.json"), load(path + "/browser_errors.json")]).then(function (pair) {
      loaded.pages = pair[0].summary;
      loaded.counts.js_errors = pair[1].errors.length;
      return loaded;
    });
  }

  // pages: the summary of a spa's pages, null for the other kinds.
  function renderService(service, counts, pages) {
    if (!service) return fill(content, note(MESSAGES.noService));
    state.sub = state.sub || (isSpa(service) ? SPA_DEFAULT_SUB : DEFAULT_SUB);
    // The default subtab may be one the service does not list: open the first it does.
    var listed = subtabs[service.name];
    if (listed && listed.length && listed.indexOf(state.sub) === -1) state.sub = listed[0];
    fill(content, [el("div", { className: "card" }, [serviceHead(service, pages), subTabs(service, counts), el("div", { className: "pane" })])]);
    return showSub(state.sub);
  }

  function serviceHead(service, pages) {
    var summaryText = isSpa(service) ? spaSummaryText(pages) : serverSummaryText(service);
    var kind = isSpa(service) ? "spa · " : "";
    return el("div", { className: "service-head" }, [
      el("div", { className: "service-head__identity" }, [
        el("a", { href: "#", className: "back", onclick: function (event) { event.preventDefault(); openSolution(); } }, "← Solution"),
        el("h2", { className: "service-head__name" }, service.name),
        el("span", { className: "muted" }, kind + plural(service.instances, "instância"))
      ]),
      el("div", { className: "muted" }, summaryText)
    ]);
  }

  function serverSummaryText(service) {
    return [
      fmt(service.requests_per_second, 1) + " req/s",
      "p95 " + ms(service.latency.p95),
      "erros " + percent(service.error_rate),
      "CPU " + usageText(service.cpu, service.cpu_limit, cpuValue),
      "memória " + usageText(service.memory, service.memory_limit, memory)
    ].join(" · ");
  }

  // Only the subtabs the panel lists for the service (its tabs in services.json); without a list, all of them.
  // Jobs is the exception: it shows when the list has it or the service card says it has jobs.
  function listedSubTabs(service, all) {
    var listed = subtabs[service.name];
    return all.filter(function (tab) {
      if (tab[0] === "jobs") return service.jobs || (listed && listed.indexOf("jobs") !== -1);
      return !listed || listed.indexOf(tab[0]) !== -1;
    });
  }

  // counts: the number shown next to a sub tab's name, when it has any (errors, N+1 and a spa's JS errors).
  function subTabs(service, counts) {
    var tabs = listedSubTabs(service, isSpa(service) ? SPA_SUB_TABS : SUB_TABS);
    return el("div", { className: "subtabs", role: "tablist" }, tabs.map(function (tab) {
      var label = [tab[1]];
      if (counts[tab[0]]) label.push(el("span", { className: "count" }, String(counts[tab[0]])));
      return el("button", {
        type: "button", role: "tab", "data-sub": tab[0], "aria-selected": String(tab[0] === state.sub),
        onclick: function () { showSub(tab[0]); }
      }, label);
    }));
  }

  function showSub(sub) {
    state.sub = sub;
    $$("[data-sub]", content).forEach(function (button) {
      button.setAttribute("aria-selected", String(button.dataset.sub === sub));
    });
    var pane = $(".pane", content);
    fill(pane, note(MESSAGES.loading));
    show(PANES[sub](), function (nodes) {
      fill(pane, nodes);
      drawAll(pane);
      scrollToTrace(pane);
    });
  }

  function scrollToTrace(pane) {
    if (!state.scrollToTrace) return;
    state.scrollToTrace = false;
    var detail = $(".trace", pane);
    if (detail) detail.scrollIntoView({ behavior: "smooth", block: "start" });
  }

  var PANES = {
    routes: routesPane,
    errors: errorsPane,
    n_plus_one: nPlusOnePane,
    traces: tracesPane,
    runtime: runtimePane,
    pages: pagesPane,
    js_errors: jsErrorsPane,
    apis: apisPane,
    jobs: jobsPane
  };

