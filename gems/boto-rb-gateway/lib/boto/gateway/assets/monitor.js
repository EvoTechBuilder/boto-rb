// Behaviour of the /_boto panel: the Serviços and Monitor tabs, and the monitor's JSON api under data-base.
// Data never reaches innerHTML: nodes are built with createTextNode, and the charts are SVG built with setAttribute.
(function () {
  "use strict";

  var DEFAULT_PERIOD = "1h";
  var DEFAULT_SUB = "routes";
  var MINUTE_STEP = 60;
  var WARN_SHARE = 90;
  var INDENT = 12;
  var MB = 1024 * 1024;
  var GB = 1024 * MB;
  var SVG_NS = "http://www.w3.org/2000/svg";
  var CHART = { width: 300, height: 150, left: 40, right: 6, top: 8, bottom: 18 };
  var SPARK = { width: 90, height: 22 };
  var COLORS = { total: "#cc342d", errors: "#b42318", p50: "#71717a", p95: "#1e40af", p99: "#cc342d", usage: "#1e40af", limit: "#cc342d" };
  var SUB_TABS = [["routes", "Rotas"], ["errors", "Erros"], ["n_plus_one", "N+1"], ["traces", "Traces"], ["runtime", "Runtime"]];
  var SPAN_CLASSES = { plugin: "span__bar--plugin", operation: "span__bar--op", sql: "span__bar--sql", http: "span__bar--http" };
  var REASONS = {
    error: ["erro", "badge--error"], slow: ["lento", "badge--slow"], sample: ["amostra", "badge--sample"],
    all: ["todos", "badge--sample"], n_plus_one: ["N+1", "badge--n1"],
    parent: ["pai", "badge--parent"]
  };
  var MIN_REPEATS = 2;
  var MESSAGES = {
    empty: "Ainda não chegou nenhum lote de serviço. Os lotes chegam dos projetos a cada poucos segundos.",
    loading: "Carregando…",
    noService: "Este serviço não enviou lotes.",
    noRequests: "Nenhum request neste período.",
    noErrors: "Nenhum erro de 500 neste período. Os 4xx são respostas, não falhas.",
    noNPlusOne: "Nenhum N+1 guardado para este serviço. Consultas repetidas no mesmo request aparecem aqui.",
    noTraces: "Nenhum trace guardado neste período.",
    traceMissing: "Este trace não ficou guardado: só entram os amostrados, os com erro e os lentos.",
    noInstances: "Nenhuma instância enviou lotes recentemente.",
    noData: "Sem dados neste período.",
    runtime: "Uma linha por instância (a soma dos workers do fork). Uma instância que para de enviar some depois de 2 minutos sem lote.",
    sql: "O SQL aparece com os valores trocados por ?: nenhum dado do usuário sai do serviço.",
    failed: "Não foi possível ler o monitor"
  };
  var SERVICE_HEADERS = [["Serviço"], ["Instâncias", true], ["Requests"], ["req/s", true], ["p50", true], ["p95", true], ["p99", true], ["Erros", true], ["CPU"], ["Memória"]];
  var ROUTE_HEADERS = [["Método"], ["Rota"], ["Requests"], ["req/min", true], ["p50", true], ["p95", true], ["p99", true], ["Erros", true]];
  var TRACE_HEADERS = [["Quando"], ["Request"], ["Status", true], ["Duração", true], ["Por que foi guardado"]];
  var N_PLUS_ONE_HEADERS = [["Rota"], ["Consulta"], ["Vezes", true], ["Máx. repetições", true], ["Última vez"], ["Trace"]];
  var RUNTIME_HEADERS = [["Instância"], ["Desde"], ["Workers", true], ["CPU"], ["Memória"], ["GC/min", true], ["Pool do banco"], ["Em andamento", true], ["Último lote"]];

  var $ = function (selector, scope) { return (scope || document).querySelector(selector); };
  var $$ = function (selector, scope) { return Array.prototype.slice.call((scope || document).querySelectorAll(selector)); };

  var root = document.getElementById("monitor-view");
  var content = $("[data-content]", root);
  var base = root.dataset.base;
  var production = root.dataset.env === "production";
  var state = { period: DEFAULT_PERIOD, service: null, sub: DEFAULT_SUB, traceId: null };
  var sequence = 0;

  // Adds children to a node: strings become text nodes, arrays are flattened, null and false are skipped.
  function append(node, items) {
    (Array.isArray(items) ? items : [items]).forEach(function (item) {
      if (item == null || item === false) return;
      if (Array.isArray(item)) append(node, item);
      else node.appendChild(item instanceof Node ? item : document.createTextNode(String(item)));
    });
    return node;
  }

  function fill(node, children) {
    node.replaceChildren();
    return append(node, children);
  }

  function setProp(node, key, value) {
    if (value == null) return;
    if (key === "className") node.className = value;
    else if (key === "onclick") node.addEventListener("click", value);
    else if (key === "hidden") node.hidden = value;
    else node.setAttribute(key, value);
  }

  function el(tag, props, children) {
    var node = document.createElement(tag);
    Object.keys(props || {}).forEach(function (key) { setProp(node, key, props[key]); });
    return append(node, children);
  }

  function svg(tag, attrs, children) {
    var node = document.createElementNS(SVG_NS, tag);
    Object.keys(attrs || {}).forEach(function (key) { node.setAttribute(key, attrs[key]); });
    return append(node, children);
  }

  function note(text) { return el("p", { className: "note" }, text); }

  function card(title, hint, body) {
    return el("div", { className: "card" }, [
      el("div", { className: "card__head" }, [el("h2", { className: "card__title" }, title), el("span", { className: "muted" }, hint)]),
      body
    ]);
  }

  function grid(headers, rows, className) {
    var head = el("thead", null, el("tr", null, headers.map(function (header) {
      return el("th", { className: header[1] ? "num" : null }, header[0]);
    })));
    return el("div", { className: "table-wrap" }, el("table", { className: className }, [head, el("tbody", null, rows)]));
  }

  function row(cells, onclick, selected) {
    var classes = [onclick ? "clickable" : "", selected ? "selected" : ""].join(" ").trim();
    return el("tr", { className: classes, onclick: onclick }, cells);
  }

  function cell(content, className) { return el("td", { className: className }, content); }

  // Formatting: pt-BR numbers, and "—" for a value the store did not have.
  function fmt(value, digits) {
    return value == null ? "—" : value.toLocaleString("pt-BR", { maximumFractionDigits: digits });
  }

  function msValue(seconds) { return seconds == null ? "—" : fmt(seconds * 1000, 0); }

  function ms(seconds) { return seconds == null ? "—" : msValue(seconds) + " ms"; }

  function percent(rate) { return rate == null ? "—" : fmt(rate * 100, 1) + "%"; }

  function errorClass(rate, base) { return rate > 0 ? base + " err" : base; }

  function memory(bytes) {
    if (bytes == null) return "—";
    return bytes >= GB ? fmt(bytes / GB, 1) + " GB" : fmt(bytes / MB, 0) + " MB";
  }

  function cpuValue(cores) { return fmt(cores, 2); }

  function plural(count, word) { return count + " " + (count === 1 ? word : word + "s"); }

  function clock(iso) { return new Date(iso).toLocaleTimeString("pt-BR", { hour: "2-digit", minute: "2-digit" }); }

  var AGO_UNITS = [[86400, "d"], [3600, "h"], [60, "min"]];

  function ago(iso) {
    if (!iso) return "—";
    var seconds = Math.max(0, Math.round((Date.now() - Date.parse(iso)) / 1000));
    var unit = AGO_UNITS.find(function (entry) { return seconds >= entry[0]; });
    return unit ? "há " + Math.floor(seconds / unit[0]) + " " + unit[1] : "há " + seconds + " s";
  }

  function shortId(traceId) { return traceId.slice(0, 8) + "…" + traceId.slice(-4); }

  function verbBadge(verb) {
    return el("span", { className: "verb verb--" + verb.toLowerCase() }, verb);
  }

  function statusBadge(code) {
    return el("span", { className: "status status--" + String(code).charAt(0) }, String(code));
  }

  function reasonBadge(reason) {
    var entry = REASONS[reason] || [reason, "badge--sample"];
    return el("span", { className: "badge " + entry[1] }, entry[0]);
  }

  // Usage text: "used / limit", or only "used" when the container has no limit.
  function usageText(used, limit, format) {
    if (used == null) return "—";
    return limit == null ? format(used) : format(used) + " / " + format(limit);
  }

  function meter(used, limit) {
    var share = Math.min(100, used / limit * 100);
    return el("span", { className: "meter" + (share >= WARN_SHARE ? " meter--warn" : "") }, el("i", { style: "width:" + share + "%" }));
  }

  function usageCell(used, limit, format) {
    var text = usageText(used, limit, format);
    return used == null || !limit ? text : el("span", null, [meter(used, limit), text]);
  }

  function spark(values) {
    var max = Math.max.apply(null, [1].concat(values));
    var step = values.length > 1 ? SPARK.width / (values.length - 1) : 0;
    var points = values.map(function (value, i) {
      return (i * step).toFixed(1) + "," + (SPARK.height - 1 - value / max * (SPARK.height - 2)).toFixed(1);
    }).join(" ");
    return svg("svg", { "class": "spark", viewBox: "0 0 " + SPARK.width + " " + SPARK.height },
      svg("polyline", { points: points, fill: "none", stroke: COLORS.total, "stroke-width": 1.6 }));
  }

  // Network: one fetch per JSON, with the period of the buttons. Errors reject, and the caller shows them.
  function load(path) {
    var url = base + path + "?period=" + encodeURIComponent(state.period);
    return fetch(url, { headers: { accept: "application/json" } }).then(function (response) {
      if (!response.ok) throw new Error(response.status + " " + path);
      return response.json();
    });
  }

  function servicePath(name) { return "/services/" + encodeURIComponent(name || state.service); }

  // Only the latest navigation writes to the panel: a slow response for an old choice is dropped.
  function show(promise, render) {
    var mine = ++sequence;
    promise.then(function (value) {
      if (mine === sequence) render(value);
    }, function (error) {
      if (mine === sequence) fill(content, note(MESSAGES.failed + ": " + error.message));
    });
  }

  function setField(name, text) {
    var node = $("[data-field='" + name + "']", root);
    if (node) node.textContent = text;
  }

  function fillSource(solution) {
    var fleet = plural(solution.services, "serviço");
    if (!production) {
      setField("fleet", "Mesmo processo · " + fleet);
      return;
    }
    setField("fleet", "Recebendo de " + fleet + " · " + plural(solution.instances, "instância"));
    setField("last-batch", ago(solution.last_batch_at));
  }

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

  function stat(label, value, unit, delta, failing) {
    return el("div", { className: "stat" }, [
      el("div", { className: "stat__label" }, label),
      el("div", { className: "stat__value" + (failing ? " stat__value--failing" : "") }, [value, unit ? el("small", null, unit) : null]),
      el("div", { className: "stat__delta" }, delta)
    ]);
  }

  // Only request and error numbers: CPU and memory belong to each service, not to the solution.
  function summary(solution) {
    var rate = solution.error_rate;
    return el("section", { className: "summary", "aria-label": "Resumo" }, [
      stat("Requests", fmt(solution.requests_per_second, 1), "req/s", fmt(solution.requests, 0) + " requests no período"),
      stat("Latência p95", msValue(solution.latency.p95), "ms", "p50 " + ms(solution.latency.p50) + " · p99 " + ms(solution.latency.p99)),
      stat("Erros (5xx)", rate == null ? "—" : fmt(rate * 100, 1), "%", "sobre os requests do período", rate > 0),
      stat("Em andamento", fmt(solution.in_flight, 0), null, "soma das instâncias, agora")
    ]);
  }

  function servicesCard(services) {
    return card("Serviços", "clique num serviço para ver as rotas, os erros, os traces e o runtime",
      grid(SERVICE_HEADERS, services.map(serviceRow), "compact"));
  }

  function serviceRow(service) {
    return row([
      cell(el("strong", null, service.name)),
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
    state.sub = sub || DEFAULT_SUB;
    $("#view-title", root).textContent = "Solution · " + name;
    var requests = [load("/services.json"), load(servicePath(name) + "/errors.json"), load(servicePath(name) + "/n_plus_ones.json")];
    show(Promise.all(requests), function (results) {
      renderService(results[0].services.find(function (entry) { return entry.name === name; }), {
        errors: results[1].errors.length, n_plus_one: results[2].n_plus_ones.length
      });
    });
  }

  function openTrace(traceId) {
    state.traceId = traceId;
    openService(state.service, "traces");
  }

  function renderService(service, counts) {
    if (!service) return fill(content, note(MESSAGES.noService));
    fill(content, [el("div", { className: "card" }, [serviceHead(service), subTabs(counts), el("div", { className: "pane" })])]);
    return showSub(state.sub);
  }

  function serviceHead(service) {
    var summaryText = [
      fmt(service.requests_per_second, 1) + " req/s",
      "p95 " + ms(service.latency.p95),
      "erros " + percent(service.error_rate),
      "CPU " + usageText(service.cpu, service.cpu_limit, cpuValue),
      "memória " + usageText(service.memory, service.memory_limit, memory)
    ].join(" · ");
    return el("div", { className: "service-head" }, [
      el("div", { className: "service-head__identity" }, [
        el("a", { href: "#", className: "back", onclick: function (event) { event.preventDefault(); openSolution(); } }, "← Solution"),
        el("h2", { className: "service-head__name" }, service.name),
        el("span", { className: "muted" }, plural(service.instances, "instância"))
      ]),
      el("div", { className: "muted" }, summaryText)
    ]);
  }

  // counts: the number shown next to a sub tab's name, when it has any (errors and N+1).
  function subTabs(counts) {
    return el("div", { className: "subtabs", role: "tablist" }, SUB_TABS.map(function (tab) {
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
    });
  }

  var PANES = {
    routes: routesPane,
    errors: errorsPane,
    n_plus_one: nPlusOnePane,
    traces: tracesPane,
    runtime: runtimePane
  };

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
      el("div", { className: "error-count" }, [fmt(error.count, 0), el("small", null, error.count === 1 ? "ocorrência" : "ocorrências")]),
      error.backtrace.length ? el("pre", { className: "backtrace" }, error.backtrace.join("\n")) : null
    ]);
  }

  function routeOf(error) {
    if (!error.verb || !error.route) return "—";
    return [verbBadge(error.verb), " ", el("span", { className: "route-path" }, error.route)];
  }

  function traceLink(traceId) {
    if (!traceId) return null;
    return el("button", { type: "button", className: "link", onclick: function () { openTrace(traceId); } }, "ver trace");
  }

  function tracesPane() {
    return Promise.all([load(servicePath() + "/traces.json"), detailOf(state.traceId)]).then(function (pair) {
      var traces = pair[0].traces;
      return [traces.length ? tracesGrid(traces) : note(MESSAGES.noTraces), pair[1]];
    });
  }

  function detailOf(traceId) {
    if (!traceId) return Promise.resolve(null);
    var trace = load(servicePath() + "/traces/" + encodeURIComponent(traceId) + ".json").catch(function () { return null; });
    return Promise.all([trace, load(servicePath() + "/n_plus_ones.json")]).then(function (pair) {
      return pair[0] ? traceDetail(pair[0], pair[1].n_plus_ones) : note(MESSAGES.traceMissing);
    });
  }

  function tracesGrid(traces) {
    return grid(TRACE_HEADERS, traces.map(function (trace) {
      return row([
        cell(ago(trace.started_at), "muted"),
        cell([verbBadge(trace.verb), " ", el("span", { className: "route-path" }, trace.route || trace.path)]),
        cell(statusBadge(trace.status), "num"),
        cell(ms(trace.duration), "num"),
        cell(reasonBadge(trace.reason))
      ], function () { openTrace(trace.trace_id); }, trace.trace_id === state.traceId);
    }), null);
  }

  function traceDetail(trace, groups) {
    var head = el("div", { className: "trace__head" }, [
      el("span", null, [verbBadge(trace.verb), " ", el("span", { className: "route-path" }, trace.route || trace.path),
        " · ", statusBadge(trace.status), " · ", el("strong", null, ms(trace.duration))]),
      el("span", { className: "muted" }, "trace " + shortId(trace.trace_id))
    ]);
    var repeats = repeatedQueries(trace, groups).map(repeatedQueryNote);
    return [el("div", { className: "trace" }, [head, traceLines(trace, 0)])].concat(repeats, [note(MESSAGES.sql)]);
  }

  // The N+1 groups of this route that ran at least MIN_REPEATS times as sql spans of this trace.
  function repeatedQueries(trace, groups) {
    return groups.filter(function (group) {
      return group.verb === trace.verb && group.route === trace.route;
    }).map(function (group) {
      return { sql: group.sql, times: countSql(trace, group.sql) };
    }).filter(function (entry) { return entry.times >= MIN_REPEATS; });
  }

  function countSql(trace, sql) {
    return trace.spans.filter(function (span) { return span.kind === "sql" && span.name === sql; }).length;
  }

  function repeatedQueryNote(entry) {
    return el("div", { className: "n1-note" }, [
      el("strong", null, "Possível N+1: "), el("span", { className: "sql" }, entry.sql),
      " rodou " + entry.times + " vezes neste request."
    ]);
  }

  // The waterfall of a trace. Under each http span, the trace of the service it called, one level deeper.
  // The children come from the server, already nested, so each level only looks at its own http spans.
  function traceLines(trace, depth) {
    var lines = [spanLine(requestName(trace, depth), "span__bar--request", 0, trace.duration, trace.duration, depth * INDENT)];
    trace.spans.slice().sort(function (a, b) { return a.start - b.start; }).forEach(function (span) {
      lines.push(spanLine(span.name, SPAN_CLASSES[span.kind], span.start, span.duration, trace.duration, (depth + 1) * INDENT));
      trace.children.filter(function (child) { return child.parent_id === span.id; }).forEach(function (child) {
        lines.push(traceLines(child, depth + 1));
      });
    });
    return lines;
  }

  function requestName(trace, depth) {
    var request = trace.verb + " " + (trace.route || trace.path);
    return depth === 0 ? request : trace.service + " · " + request;
  }

  function spanLine(name, barClass, start, duration, total, indent) {
    return el("div", { className: "span" }, [
      el("span", { className: "span__name", style: "padding-left:" + indent + "px" }, name),
      el("span", { className: "span__track" }, el("span", {
        className: "span__bar " + barClass, style: "left:" + share(start, total) + ";width:" + share(duration, total)
      })),
      el("span", { className: "span__ms" }, ms(duration))
    ]);
  }

  function share(part, total) { return total > 0 ? (part / total * 100).toFixed(2) + "%" : "0%"; }

  function runtimePane() {
    return Promise.all([load(servicePath() + "/runtime.json"), load(servicePath() + "/charts.json")]).then(function (pair) {
      var instances = pair[0].instances;
      var charts = pair[1];
      return [
        instances.length ? grid(RUNTIME_HEADERS, instances.map(instanceRow), "compact") : note(MESSAGES.noInstances),
        chartsRow([usageChart("CPU do serviço", charts.cpu, charts.step, cpuValue), usageChart("Memória do serviço", charts.memory, charts.step, memory)]),
        note(MESSAGES.runtime)
      ];
    });
  }

  function instanceRow(info) {
    return row([
      cell(el("span", { className: "route-path" }, info.instance)),
      cell(ago(info.started_at), "muted"),
      cell(fmt(info.workers, 0), "num"),
      cell(usageCell(info.cores, info.cpu_limit, cpuValue)),
      cell(usageCell(info.memory, info.memory_limit, memory)),
      cell(fmt(info.gc_per_minute, 0), "num"),
      cell(info.pool ? usageCell(info.pool.in_use, info.pool.size, function (value) { return fmt(value, 0); }) : "—"),
      cell(fmt(info.in_flight, 0), "num"),
      cell(ago(info.last_batch_at), "muted")
    ]);
  }

  // ---------- Charts ----------

  function column(rows, key) { return rows.map(function (item) { return item[key]; }); }

  function scaled(values, factor) { return values.map(function (value) { return value == null ? null : value * factor; }); }

  function lastOf(values) {
    for (var i = values.length - 1; i >= 0; i--) {
      if (values[i] != null) return values[i];
    }
    return null;
  }

  function line(name, color, values, options) {
    return Object.assign({ name: name, color: color, values: values }, options);
  }

  // Builds what the drawing needs: the largest value (the axis top) and the text of the current point.
  function chartConfig(spec) {
    var config = Object.assign({ limit: null, tick: spec.format }, spec);
    config.max = scaleMax(config);
    config.limitLabel = config.limit == null ? null : "limite " + config.format(config.limit);
    config.now = config.series.map(function (item) { return item.name + " " + valueText(config, lastOf(item.values)); }).join(" · ");
    return config;
  }

  function scaleMax(config) {
    var values = config.series.reduce(function (all, item) { return all.concat(item.values); }, [0, config.limit]);
    var max = Math.max.apply(null, values.filter(function (value) { return value != null; }));
    return max > 0 ? max : 1;
  }

  function valueText(config, value) { return value == null ? "—" : config.format(value); }

  function hasValues(config) {
    return config.series.some(function (item) { return item.values.some(function (value) { return value != null; }); });
  }

  function requestsChart(charts) {
    var rows = charts.requests;
    return chartConfig({
      title: "Requests por segundo", step: charts.step, times: column(rows, "at"),
      series: [line("total", COLORS.total, column(rows, "per_second"), { fill: "#fdf2f1" }),
        line("5xx", COLORS.errors, column(rows, "errors_per_second"), { bars: true })],
      format: function (value) { return fmt(value, 1) + " req/s"; },
      tick: function (value) { return fmt(value, 0); }
    });
  }

  function latencyChart(charts) {
    var rows = charts.latency;
    return chartConfig({
      title: "Latência", step: charts.step, times: column(rows, "at"),
      series: [line("p50", COLORS.p50, scaled(column(rows, "p50"), 1000)),
        line("p95", COLORS.p95, scaled(column(rows, "p95"), 1000)),
        line("p99", COLORS.p99, scaled(column(rows, "p99"), 1000))],
      format: function (value) { return fmt(value, 0) + " ms"; }
    });
  }

  function usageChart(title, rows, step, format) {
    return chartConfig({
      title: title, step: step, times: column(rows, "at"),
      series: [line("uso", COLORS.usage, column(rows, "usage"), { fill: "#e0ecff" })],
      limit: lastOf(column(rows, "limit")), format: format
    });
  }

  function chartsRow(configs) {
    return el("div", { className: "charts" }, configs.map(chartBox));
  }

  function chartBox(config) {
    var plot = el("div", { className: "chart__plot", "data-plot": "" });
    plot.chartConfig = config;
    return el("div", { className: "chart" }, [
      el("div", { className: "chart__title" }, [el("span", null, config.title), el("span", { className: "chart__now" }, config.now)]),
      el("div", { className: "chart__legend" }, legend(config)),
      plot
    ]);
  }

  function legend(config) {
    var items = config.series.map(function (item) {
      return el("span", null, [el("i", { style: "background:" + item.color }), item.name]);
    });
    if (config.limitLabel) items.push(el("span", null, [el("i", { className: "dash" }), config.limitLabel]));
    return items;
  }

  function drawAll(scope) {
    $$("[data-plot]", scope).forEach(function (plot) { drawChart(plot, plot.chartConfig); });
  }

  function drawChart(plot, config) {
    var width = plot.clientWidth;
    if (!width) return;
    fill(plot, hasValues(config) ? chartParts(config, width) : note(MESSAGES.noData));
  }

  function plotScale(config, width) {
    var span = width - CHART.left - CHART.right;
    var count = config.times.length;
    var base = CHART.height - CHART.bottom;
    return {
      base: base,
      right: width - CHART.right,
      x: function (i) { return CHART.left + (count > 1 ? i * span / (count - 1) : span / 2); },
      y: function (value) { return CHART.top + (base - CHART.top) * (1 - value / config.max); },
      index: function (px) { return Math.max(0, Math.min(count - 1, Math.round((px - CHART.left) / span * (count - 1)))); }
    };
  }

  function chartParts(config, width) {
    var scale = plotScale(config, width);
    var node = svg("svg", { viewBox: "0 0 " + width + " " + CHART.height, width: width, height: CHART.height });
    var cursor = svg("line", { "class": "cursor", y1: CHART.top, y2: scale.base, visibility: "hidden" });
    var dots = config.series.map(function (item) {
      return svg("circle", { r: 3.5, fill: "#ffffff", stroke: item.color, "stroke-width": 2, visibility: "hidden" });
    });
    var tip = el("div", { className: "tooltip", hidden: true });
    drawAxes(node, config, scale);
    config.series.forEach(function (item) { drawSeries(node, item, scale); });
    append(node, [cursor, dots]);
    attachHover(node, config, scale, { cursor: cursor, dots: dots, tip: tip, width: width });
    return [node, tip];
  }

  function drawAxes(node, config, scale) {
    [0, config.max / 2, config.max].forEach(function (value) {
      var y = scale.y(value);
      append(node, [
        svg("line", { "class": "grid", x1: CHART.left, x2: scale.right, y1: y, y2: y }),
        svg("text", { "class": "axis", x: CHART.left - 4, y: y + 3, "text-anchor": "end" }, config.tick(value))
      ]);
    });
    var last = config.times.length - 1;
    [0, Math.floor(last / 2), last].filter(function (i, pos, all) { return all.indexOf(i) === pos; }).forEach(function (i) {
      var anchor = i === 0 ? "start" : i === last ? "end" : "middle";
      append(node, svg("text", { "class": "axis", x: scale.x(i), y: CHART.height - 4, "text-anchor": anchor }, clock(config.times[i])));
    });
    if (config.limit != null) {
      var limitY = scale.y(config.limit);
      append(node, svg("line", { x1: CHART.left, x2: scale.right, y1: limitY, y2: limitY, stroke: COLORS.limit, "stroke-dasharray": "4 4" }));
    }
  }

  function drawSeries(node, item, scale) {
    var known = [];
    item.values.forEach(function (value, i) { if (value != null) known.push([i, value]); });
    if (!known.length) return;
    if (item.bars) {
      append(node, known.map(function (point) {
        return svg("rect", { x: scale.x(point[0]) - 1.2, width: 2.4, y: scale.y(point[1]), height: scale.base - scale.y(point[1]), fill: item.color });
      }));
      return;
    }
    var points = known.map(function (point) { return scale.x(point[0]) + "," + scale.y(point[1]); });
    if (item.fill) {
      var first = scale.x(known[0][0]);
      var last = scale.x(known[known.length - 1][0]);
      append(node, svg("polygon", { points: [first + "," + scale.base].concat(points, [last + "," + scale.base]).join(" "), fill: item.fill }));
    }
    append(node, svg("polyline", { points: points.join(" "), fill: "none", stroke: item.color, "stroke-width": 2, "vector-effect": "non-scaling-stroke" }));
  }

  function attachHover(node, config, scale, marks) {
    node.addEventListener("mousemove", function (event) {
      showPoint(config, scale, marks, scale.index(event.clientX - node.getBoundingClientRect().left));
    });
    node.addEventListener("mouseleave", function () { hidePoint(marks); });
  }

  function showPoint(config, scale, marks, i) {
    var x = scale.x(i);
    marks.cursor.setAttribute("x1", x);
    marks.cursor.setAttribute("x2", x);
    marks.cursor.setAttribute("visibility", "visible");
    config.series.forEach(function (item, k) {
      var value = item.values[i];
      marks.dots[k].setAttribute("cx", x);
      marks.dots[k].setAttribute("cy", scale.y(value == null ? 0 : value));
      marks.dots[k].setAttribute("visibility", value == null || item.bars ? "hidden" : "visible");
    });
    fillTip(marks.tip, config, i);
    marks.tip.hidden = false;
    var left = x + 12;
    if (left + marks.tip.offsetWidth > marks.width) left = x - marks.tip.offsetWidth - 12;
    marks.tip.style.left = left + "px";
  }

  function hidePoint(marks) {
    marks.cursor.setAttribute("visibility", "hidden");
    marks.dots.forEach(function (dot) { dot.setAttribute("visibility", "hidden"); });
    marks.tip.hidden = true;
  }

  function fillTip(tip, config, i) {
    fill(tip, [
      el("b", null, clock(config.times[i])), " ", el("span", { className: "muted" }, pointLabel(config.step)),
      config.series.map(function (item) {
        return el("div", { className: "row" }, [
          el("i", { style: "background:" + item.color }), item.name + ": ", el("b", null, valueText(config, item.values[i]))
        ]);
      })
    ]);
  }

  function pointLabel(step) {
    return step === MINUTE_STEP ? "média do minuto" : "média de " + fmt(step / MINUTE_STEP, 0) + " min";
  }

  // ---------- Tabs and period ----------

  function showMainTab(name) {
    $$("[data-main]").forEach(function (tab) { tab.setAttribute("aria-selected", String(tab.dataset.main === name)); });
    $("#services-view").hidden = name !== "services";
    root.hidden = name !== "monitor";
    if (name === "monitor") refresh();
  }

  function refresh() {
    if (state.service) openService(state.service, state.sub);
    else openSolution();
  }

  $$("[data-main]").forEach(function (tab) {
    tab.addEventListener("click", function () { showMainTab(tab.dataset.main); });
  });

  $$("[data-period]", root).forEach(function (button) {
    button.addEventListener("click", function () {
      state.period = button.dataset.period;
      $$("[data-period]", root).forEach(function (other) { other.setAttribute("aria-pressed", String(other === button)); });
      refresh();
    });
  });

  window.addEventListener("resize", function () { drawAll(content); });

  refresh();
})();
