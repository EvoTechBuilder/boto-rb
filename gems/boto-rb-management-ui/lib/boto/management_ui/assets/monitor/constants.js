  var DEFAULT_PERIOD = "1h";
  // "média de 15 min": the requests card divides by the whole period, so it names the period.
  var PERIOD_LABELS = { "15m": "de 15 min", "1h": "de 1 h", "24h": "de 24 h", "7d": "de 7 dias" };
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
  var SUB_TABS = [["routes", "Rotas"], ["errors", "Erros"], ["n_plus_one", "N+1"], ["traces", "Traces"], ["runtime", "Runtime"], ["jobs", "Jobs"]];
  var SPA_SUB_TABS = [["pages", "Páginas"], ["js_errors", "Erros de JS"], ["apis", "APIs"], ["traces", "Traces"], ["runtime", "Runtime"]];
  var SPA_DEFAULT_SUB = "pages";
  var SPAN_CLASSES = {
    plugin: "span__bar--plugin", operation: "span__bar--op", sql: "span__bar--sql", http: "span__bar--http",
    browser: "span__bar--browser", fetch: "span__bar--http"
  };
  var MS_PER_SECOND = 1000;
  var VITAL_LIMITS = { LCP: 2500, INP: 200 };
  var VITAL_GOOD = { LCP: "2,5 s", INP: "200 ms", CLS: "0,1" };
  var VITAL_CLASSES = { good: "vital--good", needs_improvement: "vital--warn", poor: "vital--poor" };
  var VITAL_TONES = { needs_improvement: "warn", poor: "failing" };
  var RATING_TEXT = { good: "bom", needs_improvement: "precisa melhorar", poor: "ruim" };
  var PAGE_VITALS = ["LCP", "INP", "CLS", "FCP", "TTFB"];
  var PAGE_HEADERS = [["Página"], ["Visualizações", true]].concat(PAGE_VITALS.map(function (name) { return [name, true]; }));
  var API_HEADERS = [["API"], ["Operação"], ["Chamadas", true], ["Navegador p50", true], ["Navegador p95", true],
    ["Navegador p99", true], ["Serviço p95", true], ["Onde vai o p95"], ["Erros", true]];
  // The texts of the ⓘ tips, as the approved design writes them.
  var INFO = {
    views: { label: "Visualizações", title: "Visualizações", text: "quantas vezes uma página do spa foi carregada por segundo no período, estimado a partir das sessões amostradas. Abaixo, o total do período." },
    LCP: { label: "LCP p75", title: "Largest Contentful Paint", text: "tempo até o maior elemento visível da página (uma imagem ou um bloco de texto) aparecer. Mede quando a página parece carregada. O p75 quer dizer que 75% das visualizações foram mais rápidas que esse valor. É uma estimativa feita a partir de faixas de valores: serve para o selo, não como medida exata.", limits: "Bom até 2,5 s · ruim acima de 4 s" },
    INP: { label: "INP p75", title: "Interaction to Next Paint", text: "quanto a página demora para mostrar a resposta a um clique, toque ou tecla, pela interação mais lenta de cada visita. Mede se a página parece travada. O p75 quer dizer que 75% das visualizações responderam mais rápido. É uma estimativa feita a partir de faixas de valores: serve para o selo, não como medida exata.", limits: "Bom até 200 ms · ruim acima de 500 ms" },
    CLS: { label: "CLS p75", title: "Cumulative Layout Shift", text: "quanto o conteúdo pula de lugar sem o visitante pedir, como um botão que desce quando uma imagem carrega. Não tem unidade: quanto menor, mais estável. O p75 quer dizer que 75% das visualizações ficaram abaixo desse valor. É uma estimativa feita a partir de faixas de valores: serve para o selo, não como medida exata.", limits: "Bom até 0,1 · ruim acima de 0,25" },
    errors: { label: "Erros de JS", title: "Erros de JS", text: "parte das visualizações que teve pelo menos um erro de JavaScript não tratado (uma exceção ou uma promessa rejeitada). Os erros, agrupados, ficam na aba Erros de JS." }
  };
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
    spaColumns: "No spa, as colunas são do servidor que entrega o dist/ (o StaticSite). O que o visitante sente, Web Vitals, erros de JS e chamadas às APIs, fica na visão dele.",
    noJsErrors: "Nenhum erro de JavaScript neste período.",
    jsErrors: "Agrupados por mensagem e arquivo:linha. A mensagem passa pelo filter: do :telemetry (token, senha, e-mail e números longos mascarados). Só a família e a versão maior do navegador são guardadas.",
    noCalls: "Nenhuma chamada de API vista pelo navegador neste período.",
    calls: "Por ref e operationId do cliente gerado; só entram as operações do operations.json que o servidor conhece.",
    failed: "Não foi possível ler o monitor"
  };
  var SERVICE_HEADERS = [["Serviço"], ["Instâncias", true], ["Requests"], ["req/s", true], ["p50", true], ["p95", true], ["p99", true], ["Erros", true], ["CPU"], ["Memória"]];
  var ROUTE_HEADERS = [["Método"], ["Rota"], ["Requests"], ["req/min", true], ["p50", true], ["p95", true], ["p99", true], ["Erros", true]];
  var TRACE_HEADERS = [["Quando"], ["Request"], ["Status", true], ["Duração", true], ["Por que foi guardado"]];
  var N_PLUS_ONE_HEADERS = [["Rota"], ["Consulta"], ["Vezes", true], ["Máx. repetições", true], ["Última vez"], ["Trace"]];
  var STREAM_HEADERS = [["Rota"], ["Abertos", true], ["Retomados", true], ["Recusas"], ["Fechamentos"], ["Eventos", true],
    ["Falhas", true], ["Overflows", true], ["p50", true], ["p95", true]];
  var RUNTIME_HEADERS = [["Instância"], ["Desde"], ["Workers", true], ["CPU"], ["Memória"], ["GC/min", true], ["Pool do banco"], ["Em andamento", true], ["Último lote"]];

