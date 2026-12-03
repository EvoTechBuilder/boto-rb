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

  // A trace that starts in the browser has no verb: it begins at the page, not at a request.
  function verbBadge(verb) {
    if (!verb) return null;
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

