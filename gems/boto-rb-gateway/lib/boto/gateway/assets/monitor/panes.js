  function routesPane() {
    return Promise.all([load(servicePath() + "/routes.json"), load(servicePath() + "/charts.json")]).then(function (pair) {
      var routes = pair[0].routes;
      return [chartsRow([requestsChart(pair[1]), latencyChart(pair[1])]),
        routes.length ? grid(ROUTE_HEADERS, routes.map(routeRow), null) : note(MESSAGES.noRequests)];
    });
  }

  function routeRow(route) {
    var unmatched = route.route == null;
    var flag = route.n_plus_one ? el("span", { className: "badge badge--n1", title: "Consultas repetidas num request" }, "N+1") : null;
    return row([
      cell(unmatched ? "—" : verbBadge(route.verb)),
      cell(unmatched ? "sem rota (404 e 405)" : [route.route, flag], "route-path"),
      cell(spark(route.spark)),
      cell(fmt(route.requests_per_minute, 0), "num"),
      cell(ms(route.latency.p50), "num"),
      cell(ms(route.latency.p95), "num"),
      cell(ms(route.latency.p99), "num"),
      cell(percent(route.error_rate), errorClass(route.error_rate, "num"))
    ]);
  }

  function errorsPane() {
    return load(servicePath() + "/errors.json").then(function (data) {
      return data.errors.length ? data.errors.map(errorRow) : note(MESSAGES.noErrors);
    });
  }

  function nPlusOnePane() {
    return load(servicePath() + "/n_plus_ones.json").then(function (data) {
      return data.n_plus_ones.length ? grid(N_PLUS_ONE_HEADERS, data.n_plus_ones.map(nPlusOneRow), null) : note(MESSAGES.noNPlusOne);
    });
  }

  function nPlusOneRow(group) {
    return row([
      cell(routeOf(group)),
      cell(el("span", { className: "sql" }, group.sql)),
      cell(fmt(group.count, 0), "num"),
      cell(fmt(group.max_repeats, 0), "num"),
      cell(ago(group.last_at), "muted"),
      cell(traceLink(group.trace_id))
    ]);
  }

  function errorRow(error) {
    return el("div", { className: "error-row" }, [
      el("div", null, [
        el("span", { className: "error-class" }, error.class),
        el("div", { className: "error-msg" }, error.message),
        el("div", { className: "error-meta" }, [
          error.location || "—", " · ", routeOf(error), " · primeira vez ", ago(error.first_at),
          " · última ", ago(error.last_at), " ", traceLink(error.trace_id)
        ])
      ]),
      occurrences(error.count),
      error.backtrace.length ? el("pre", { className: "backtrace" }, error.backtrace.join("\n")) : null
    ]);
  }

  function occurrences(count) {
    return el("div", { className: "error-count" }, [fmt(count, 0), el("small", null, count === 1 ? "ocorrência" : "ocorrências")]);
  }

  function routeOf(error) {
    if (!error.verb || !error.route) return "—";
    return [verbBadge(error.verb), " ", el("span", { className: "route-path" }, error.route)];
  }

  function traceLink(traceId) {
    if (!traceId) return null;
    return el("button", { type: "button", className: "link", onclick: function () { openTrace(traceId); } }, "ver trace");
  }

