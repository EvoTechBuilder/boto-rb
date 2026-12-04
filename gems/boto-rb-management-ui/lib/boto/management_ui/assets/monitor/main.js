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
