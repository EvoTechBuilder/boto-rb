  // ---------- Jobs sections ----------

  var QUEUE_HEADERS = [["Fila"], ["Esperando", true], ["Mais antigo", true], ["Vagas", true]];
  var RUNNING_HEADERS = [["Job"], ["Params"], ["Fila"], ["Processo"], ["Há quanto"]];
  var SCHEDULED_HEADERS = [["Job"], ["Params"], ["Quando"], ["Motivo"]];
  var SCHEDULE_HEADERS = [["Job"], ["Horário"], ["Próximo disparo"]];
  var FAILED_HEADERS = [["Job"], ["Params"], ["Tentativas", true], ["Falhou"], ["Erro"], ["Onde"], ["Ações"]];
  var BATCH_HEADERS = [["Lote"], ["Step"], ["Situação"], ["Lidos", true], ["Filtrados", true], ["Pulados", true],
    ["Gravados", true], ["Tentativas", true], ["Duração", true]];
  var BY_JOB_HEADERS = [["Job"], ["Processados", true], ["Falhas", true], ["Novas tentativas", true], ["Duração média", true]];
  var BATCH_STATUS = { running: "rodando", completed: "concluído", failed: "falhou" };
  var JOB_SECTION_MESSAGES = {
    queues: "Nenhuma fila com jobs neste momento.",
    running: "Nenhum job rodando agora.",
    scheduled: "Nenhum job esperando.",
    failed: "Nenhum job em falha.",
    byJob: "Nenhum job processado neste período.",
    more: "mostrando "
  };

  // The name without the project prefix: "Pedidos::Jobs::Boom" shows as "Boom".
  function shortName(name) { return name.replace(/^[^:]+::(Jobs|Steps)::/, ""); }

  function secondsText(seconds) { return seconds == null ? "—" : fmt(seconds, 0) + " s"; }

  function millisText(value) { return value == null ? "—" : fmt(value, 0) + " ms"; }

  // The day only when it is not today.
  function hourText(iso) {
    if (!iso) return "—";
    var at = new Date(iso);
    if (at.toDateString() === new Date().toDateString()) return clock(iso);
    return at.toLocaleDateString("pt-BR", { day: "2-digit", month: "2-digit" }) + " " + clock(iso);
  }

  function spanText(start, finish) {
    if (!start || !finish) return "—";
    var seconds = Math.round((Date.parse(finish) - Date.parse(start)) / MS_PER_SECOND);
    if (seconds < 1) return "< 1 s";
    return seconds < 120 ? seconds + " s" : fmt(seconds / 60, 0) + " min";
  }

  function paramsCell(params) {
    return cell(params && Object.keys(params).length ? JSON.stringify(params) : "—", "route-path jobs-params");
  }

  // The file and line of the error, from src/ on: the full path stays in the title.
  function errorSpot(location) {
    if (!location) return "—";
    var file = location.replace(/:in .*$/, "");
    var match = /(?:^|\/)(src\/.*)$/.exec(file);
    return match ? match[1] : file.slice(file.lastIndexOf("/") + 1);
  }

  function jobCell(name) { return el("td", { title: name }, shortName(name)); }

  function section(title, total, body) {
    return el("div", { className: "jobs-section" }, [
      el("h3", { className: "jobs-section__title" }, [title, el("span", { className: "muted" }, " " + fmt(total, 0))]),
      body
    ]);
  }

  // A table of the list's items, a line when there are none, and a note when the list is cut.
  function listSection(title, list, headers, toRow, empty) {
    if (!list.items.length) return section(title, list.total, note(empty));
    var more = list.total > list.items.length ? note(JOB_SECTION_MESSAGES.more + list.items.length + " de " + list.total) : null;
    return section(title, list.total, [grid(headers, list.items.map(toRow), "compact"), more]);
  }

  function queuesSection(queues) {
    var body = queues.length ? grid(QUEUE_HEADERS, queues.map(queueRow), "compact") : note(JOB_SECTION_MESSAGES.queues);
    return section("Filas", queues.length, body);
  }

  function queueRow(queue) {
    return row([
      cell(queue.queue, "route-path"),
      cell(fmt(queue.waiting, 0), "num"),
      cell(secondsText(queue.oldest_seconds), "num"),
      cell(fmt(queue.busy, 0) + " de " + fmt(queue.slots, 0), "num")
    ]);
  }

  function runningSection(running) {
    return listSection("Rodando agora", running, RUNNING_HEADERS, runningRow, JOB_SECTION_MESSAGES.running);
  }

  function runningRow(item) {
    return row([
      jobCell(item.job),
      paramsCell(item.params),
      cell(item.queue),
      cell(item.process || "—", "route-path"),
      cell(ago(item.started_at), "muted")
    ]);
  }

  function scheduledSection(scheduled) {
    return listSection("Agendados", scheduled, SCHEDULED_HEADERS, scheduledRow, JOB_SECTION_MESSAGES.scheduled);
  }

  function scheduledRow(item) {
    var reason = item.kind === "retry" ? "nova tentativa " + fmt(item.attempt, 0) : "espera";
    return row([jobCell(item.job), paramsCell(item.params), cell(hourText(item.run_at)), cell(reason)]);
  }

  // Only when the app declares schedules: without them the section is not there.
  function schedulesSection(schedules) {
    if (!schedules.total) return null;
    return listSection("Horários fixos", schedules, SCHEDULE_HEADERS, scheduleRow, "");
  }

  function scheduleRow(item) {
    return row([jobCell(item.job), cell(item.expression, "route-path"), cell(hourText(item.next_at))]);
  }

  function failedSection(failed, panelActions) {
    return listSection("Falhas", failed, FAILED_HEADERS, function (item) {
      return failedRow(item, panelActions);
    }, JOB_SECTION_MESSAGES.failed);
  }

  function failedRow(item, panelActions) {
    var actions = el("td", { className: "jobs-actions", "aria-live": "polite" });
    paintAction(actions, item, actionOf(item), panelActions);
    return row([
      jobCell(item.job),
      paramsCell(item.params),
      cell(fmt(item.attempts, 0), "num"),
      cell(ago(item.finished_at), "muted"),
      cell([item.error_class, item.error_code].filter(Boolean).join(" · ") || "—"),
      el("td", { className: "route-path", title: item.error_location }, errorSpot(item.error_location)),
      actions
    ]);
  }

  // Only when there are batches: each batch is a row, and its steps come under it.
  function batchesSection(batches) {
    if (!batches.items.length) return null;
    return listSection("Lotes", batches, BATCH_HEADERS, batchRows, "");
  }

  function batchStatus(status) { return BATCH_STATUS[status] || status; }

  function batchRows(batch) {
    var head = row([
      el("td", { title: batch.job, className: "route-path" }, shortName(batch.job) + " · rodada " + fmt(batch.run, 0)),
      cell(""), cell(batchStatus(batch.status)), cell(""), cell(""), cell(""), cell(""), cell(""),
      cell(spanText(batch.started_at, batch.finished_at), "num")
    ]);
    return [head].concat(batch.steps.map(stepRow));
  }

  function stepRow(step) {
    var status = [batchStatus(step.status), step.error_class].filter(Boolean).join(" · ");
    return el("tr", { className: "jobs-step" }, [
      cell(""), cell(shortName(step.name)), cell(status),
      cell(fmt(step.read, 0), "num"), cell(fmt(step.filtered, 0), "num"), cell(fmt(step.skipped, 0), "num"),
      cell(fmt(step.written, 0), "num"), cell(fmt(step.retries, 0), "num"),
      cell(spanText(step.started_at, step.finished_at), "num")
    ]);
  }

  function byJobSection(jobs) {
    var body = jobs.length ? grid(BY_JOB_HEADERS, jobs.map(byJobRow), "compact") : note(JOB_SECTION_MESSAGES.byJob);
    return section("Por job", jobs.length, body);
  }

  function byJobRow(entry) {
    return row([
      jobCell(entry.job),
      cell(fmt(entry.processed, 0), "num"),
      cell(fmt(entry.failed, 0), "num"),
      cell(fmt(entry.retried, 0), "num"),
      cell(millisText(entry.average_duration_ms), "num")
    ]);
  }
