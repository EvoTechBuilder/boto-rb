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

