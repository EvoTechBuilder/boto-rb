  // Network: one fetch per JSON, with the period of the buttons and an optional query (the jobs filter).
  // Errors reject, and the caller shows them.
  function load(path, query) {
    var url = base + path + "?period=" + encodeURIComponent(state.period) + (query ? "&" + query : "");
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

