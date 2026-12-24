  // ---------- Jobs tab ----------

  var JOB_ACTIONS = {
    pending: "enviado",
    sent: "enviado",
    done: "feito",
    refused: "recusado: o job não está mais em falha",
    failed: "não deu certo",
    expired: "sem resposta do projeto"
  };
  // The statuses that put the buttons back: the request ended without effect, so it can be sent again.
  var RETRYABLE_ACTIONS = ["refused", "failed", "expired"];
  var JOB_MESSAGES = {
    allJobs: "Todos os jobs",
    noSnapshot: "Ainda não chegaram dados dos jobs deste serviço.",
    stale: "Nenhum processo de jobs enviou dados recentemente; as listas são de ",
    sendFailed: "não foi possível enviar",
    confirmDelete: "Apagar o job "
  };

  // The job filter and the actions sent from this page outlive a render, so a refresh keeps them.
  var JOBS_REFRESH_MS = 5000;
  var jobsView = { job: null, names: [], actions: {}, sequence: 0 };

  function jobsPane() {
    return jobsRequest(jobsView.job).then(function (data) {
      if (!jobsView.job) jobsView.names = data.jobs.map(function (entry) { return entry.job; });
      return [filterRow(), el("div", { className: "jobs-body" }, renderJobs(data))];
    });
  }

  function jobsRequest(job) {
    return load(servicePath() + "/jobs.json", job ? "job=" + encodeURIComponent(job) : null);
  }

  // Only the body is redrawn: the select keeps its focus and value while the numbers change.
  function filterRow() {
    var options = [el("option", { value: "", selected: jobsView.job ? null : "" }, JOB_MESSAGES.allJobs)];
    jobsView.names.forEach(function (name) {
      options.push(el("option", { value: name, title: name, selected: name === jobsView.job ? "" : null }, shortName(name)));
    });
    var select = el("select", null, options);
    select.addEventListener("change", function () { chooseJob(select.value); });
    return el("label", { className: "jobs-filter" }, ["Job ", select]);
  }

  function chooseJob(job) {
    jobsView.job = job || null;
    var body = $(".jobs-body", content);
    var mine = ++jobsView.sequence;
    fill(body, note(MESSAGES.loading));
    jobsRequest(jobsView.job).then(function (data) {
      if (mine !== jobsView.sequence) return;
      fill(body, renderJobs(data));
      drawAll(body);
    }, function (error) {
      if (mine === jobsView.sequence) fill(body, note(MESSAGES.failed + ": " + error.message));
    });
  }

  // The lists move on their own while the tab is open. A button under focus holds the redraw, so it is not lost.
  function refreshJobs() {
    var body = $(".jobs-body", content);
    if (!body || document.hidden || root.hidden || body.contains(document.activeElement)) return;
    var mine = ++jobsView.sequence;
    jobsRequest(jobsView.job).then(function (data) {
      if (mine !== jobsView.sequence || body.contains(document.activeElement)) return;
      fill(body, renderJobs(data));
      drawAll(body);
    }, function () { /* the next tick tries again; the last lists stay on the screen */ });
  }

  window.setInterval(refreshJobs, JOBS_REFRESH_MS);

  function renderJobs(data) {
    return [staleNote(data), jobsSummary(data.totals), chartsRow([jobsChart(data.points)]),
      queuesSection(data.queues), runningSection(data.running), scheduledSection(data.scheduled),
      schedulesSection(data.schedules), failedSection(data.failed, data.panel_actions),
      batchesSection(data.batches), byJobSection(data.jobs)];
  }

  function staleNote(data) {
    if (!data.snapshot_at) return note(JOB_MESSAGES.noSnapshot);
    if (!data.stale) return null;
    return el("p", { className: "note jobs-warning" }, JOB_MESSAGES.stale + clock(data.snapshot_at) + ".");
  }

  function jobsSummary(totals) {
    return el("section", { className: "summary", "aria-label": "Resumo dos jobs" }, [
      stat("Processados", fmt(totals.processed, 0), null, "completos " + fmt(totals.completed, 0) + " · novas tentativas " + fmt(totals.retried, 0)),
      stat("Falhas", fmt(totals.failed, 0), null, "descartados " + fmt(totals.discarded, 0), totals.failed > 0 ? "failing" : null),
      stat("Taxa de falha", percent(totals.failure_rate), null, "sobre os processados do período"),
      stat("Duração média", fmt(totals.average_duration_ms, 0), totals.average_duration_ms == null ? null : "ms", "por execução")
    ]);
  }

  function jobsChart(points) {
    return chartConfig({
      title: "Jobs processados", counted: true, times: column(points, "at"),
      step: (Date.parse(points[1].at) - Date.parse(points[0].at)) / MS_PER_SECOND,
      series: [line("processados", COLORS.p95, column(points, "processed"), { fill: "#eff6ff" }),
        line("falhas", COLORS.errors, column(points, "failed"), { bars: true })],
      format: function (value) { return fmt(value, 0) + " jobs"; },
      tick: function (value) { return fmt(value, 0); }
    });
  }

  // The shared actions: the server's status wins once it has one; before that, the state of this page's click.
  function actionOf(item) {
    var key = actionKey(item);
    if (!item.action) return jobsView.actions[key] || {};
    delete jobsView.actions[key];
    return { status: item.action.status };
  }

  // The failure is part of the key: a job that was retried and failed again gets its buttons back.
  function actionKey(item) { return [state.service, item.id, item.finished_at].join("#"); }

  function paintAction(holder, item, action, enabled) {
    fill(holder, actionContent(holder, item, action, enabled));
  }

  function actionContent(holder, item, action, enabled) {
    var retryable = RETRYABLE_ACTIONS.indexOf(action.status) !== -1;
    if (action.status && !retryable) return JOB_ACTIONS[action.status];
    var status = action.status ? JOB_ACTIONS[action.status] : null;
    var error = action.error ? el("span", { className: "jobs-action__error" }, action.error) : null;
    return [status, error, enabled ? actionButtons(holder, item) : null];
  }

  function actionButtons(holder, item) {
    var name = shortName(item.job) + " (id " + item.id + ")";
    var buttons = [el("button", {
      type: "button", className: "jobs-action", "aria-label": "Repetir " + name,
      onclick: function () { sendAction(holder, item, "retry"); }
    }, "Repetir")];
    // A batch is only retried: deleting it would lose the checkpoint it resumes from.
    if (!item.batch) {
      buttons.push(el("button", {
        type: "button", className: "jobs-action", "aria-label": "Apagar " + name,
        onclick: function () {
          if (window.confirm(JOB_MESSAGES.confirmDelete + name + "? Não tem volta.")) sendAction(holder, item, "delete");
        }
      }, "Apagar"));
    }
    return buttons;
  }

  function sendAction(holder, item, verb) {
    var key = actionKey(item);
    jobsView.actions[key] = { status: "pending" };
    paintAction(holder, item, jobsView.actions[key], false);
    var url = base + servicePath() + "/jobs/" + encodeURIComponent(item.id) + "/" + verb;
    fetch(url, { method: "POST", headers: { "X-Boto-Panel": "1" }, credentials: "same-origin" }).then(function (response) {
      jobsView.actions[key] = response.status === 202 ? { status: "pending" } : { error: JOB_MESSAGES.sendFailed + " (" + response.status + ")" };
    }, function () {
      jobsView.actions[key] = { error: JOB_MESSAGES.sendFailed };
    }).then(function () {
      paintAction(holder, item, jobsView.actions[key], true);
    });
  }
