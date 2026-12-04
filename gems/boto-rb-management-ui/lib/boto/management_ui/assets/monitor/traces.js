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

  // A called service's request gets its name as a tag, as the design shows.
  function requestName(trace, depth) {
    var request = trace.verb + " " + (trace.route || trace.path);
    return depth === 0 ? request : [el("span", { className: "span__svc" }, trace.service), request];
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

