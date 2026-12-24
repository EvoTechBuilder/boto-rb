  // ---------- Chart helpers ----------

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
      el("b", null, clock(config.times[i])), " ", el("span", { className: "muted" }, pointLabel(config)),
      config.series.map(function (item) {
        return el("div", { className: "row" }, [
          el("i", { style: "background:" + item.color }), item.name + ": ", el("b", null, valueText(config, item.values[i]))
        ]);
      })
    ]);
  }

  // counted: the points are totals, not averages.
  function pointLabel(config) {
    var kind = config.counted ? "total" : "média";
    return kind + (config.step === MINUTE_STEP ? " do minuto" : " de " + fmt(config.step / MINUTE_STEP, 0) + " min");
  }

