  function routesPane() {
    var paths = ["/routes.json", "/charts.json", "/streams.json"];
    return Promise.all(paths.map(function (path) { return load(servicePath() + path); })).then(function (results) {
      var routes = results[0].routes;
      var nodes = [chartsRow([requestsChart(results[1]), latencyChart(results[1])]),
        routes.length ? grid(ROUTE_HEADERS, routes.map(routeRow), null) : note(MESSAGES.noRequests)];
      return results[2].routes.length ? nodes.concat(streamsSection(results[2])) : nodes;
    });
  }

  // Only shown when the service had streams in the period: under the route list, with the open ones of now.
  function streamsSection(data) {
    return [
      el("h3", { className: "streams__title" }, "Streams"),
      el("p", { className: "muted streams__open" }, fmt(data.open, 0) + " abertos agora"),
      grid(STREAM_HEADERS, data.routes.map(streamRow), null)
    ];
  }

  function streamRow(stream) {
    return row([
      cell(stream.route, "route-path"),
      cell(fmt(stream.opened, 0), "num"),
      cell(fmt(stream.resumed, 0), "num"),
      cell(reasonsText(stream.rejected)),
      cell(reasonsText(stream.closed)),
      cell(fmt(stream.events_sent, 0), "num"),
      cell(fmt(stream.serialization_failures + stream.write_failures, 0), "num"),
      cell(fmt(stream.overflows, 0), "num"),
      cell(ms(stream.duration.p50), "num"),
      cell(ms(stream.duration.p95), "num")
    ]);
  }

  // The reasons with a count, as "draining 2 · client 1"; "—" when none.
  function reasonsText(counts) {
    var parts = Object.keys(counts).filter(function (reason) { return counts[reason] > 0; })
      .map(function (reason) { return reason + " " + counts[reason]; });
    return parts.length ? parts.join(" · ") : "—";
  }

  function routeRow(route) {
    var unmatched = route.route == null;
    var flag = route.n_plus_one ? el("span", { className: "badge badge--n1", title: "Consultas repetidas num request" }, "N+1") : null;
    var streamFlag = route.streams ? el("span", { className: "badge badge--stream", title: "Conexões SSE ou WebSocket no período" }, "stream") : null;
    return row([
      cell(unmatched ? "—" : verbBadge(route.verb)),
      cell(unmatched ? "sem rota (404 e 405)" : [route.route, flag, streamFlag], "route-path"),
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

