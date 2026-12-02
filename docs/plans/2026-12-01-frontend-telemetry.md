# Plano: telemetria do frontend (spa)

Status: concluído (2026-12-02)

Proposta aprovada: [0041](../proposals/0041-frontend-telemetry.md). Design
aprovado do painel:
[Monitor do spa no gateway](https://claude.ai/artifact/4PQBRksSbJD6TG17Ck1N3n).

## Objetivo

O navegador mede Web Vitals, erros de JS e chamadas às APIs e manda ao
servidor do próprio spa (`POST <base>_boto/rum`). O servidor valida, agrega e
repassa ao gateway com o token, e o painel mostra a visão do spa: Páginas,
Erros de JS, APIs e Traces. Para isso o spa ganha `Gemfile`,
`config/plugins.rb` e um `App` sem endpoints com o `StaticSite` no fim.

## Fora de escopo

- Simbolização da stack pelos source maps (decisão 2).
- Sessões ou usuários únicos (decisão 4).
- Tempo de troca de rota do spa (decisão 5).
- Token do monitor por projeto (decisão 6).
- Telemetria no template `web` (fica para a 0042 ou depois).
- Alertas no monitor (v2).

## Peças compartilhadas

**`Boto::ClientIp`** (task 1, core): a regra de IP do `:rate_limit`, agora
pública e usada pelos dois.

```ruby
ip = Boto::ClientIp.new(trusted_proxies: %w[10.0.0.0/8])
ip.call(env) # => "203.0.113.7" (X-Forwarded-For só vale vindo de um proxy confiável)
```

**`App` com `fallback:`** (task 2, core): o que o roteador não encontra vai ao
`fallback` (um app Rack) no lugar do 404. Os plugins globais rodam antes, como
em qualquer request.

**`Boto::StaticSite`** (task 3): o `StaticSite` da 0040 sai do CLI e vai para o
core, para o `Boot` usá-lo. Ganha `meta:` (a `<meta name="boto-telemetry">`
injetada no `index.html` no boot) e nunca serve `*.map`.

**Contrato do navegador** (tasks 7, 9 e 10): o que o `telemetry.ts` manda em
`POST <base>_boto/rum`, em JSON, no máximo 64 KiB e 200 eventos:

```json
{ "v": 1, "route": "/pedidos/:id", "browser": "Chrome 131",
  "events": [
    { "t": "vital", "name": "LCP", "value": 1820 },
    { "t": "call", "ref": "pedidos", "op": "ordersShow", "status": 200, "ms": 62,
      "trace": { "id": "4bf9…", "span": "00f0…", "start": 1730000000000 } },
    { "t": "error", "kind": "TypeError", "message": "…", "source": "assets/index.js:1:48211",
      "stack": "…", "unhandled": false }
  ] }
```

E o que o servidor do spa entrega na `<meta>`:
`{"endpoint":"/painel/_boto/rum","sample":0.1,"traceSample":0.01}`.

**Chaves novas do lote** (tasks 8 e 11): `pages` (série por rota e métrica,
histograma de 15 buckets como as de rota; CLS × 1000), `browser_calls` (por
ref, operação e status), `browser_errors` (por fingerprint) e traces com spans
`browser` e `fetch`. Todas opcionais, e a versão do lote continua 1.

## Tasks

Comandos de teste, a partir da raiz:

- **Uma gem inteira:** `cd gems/<gem> && bundle exec rake test`.
- **Um arquivo:** `cd gems/<gem> && bundle exec ruby -Itest <arquivo>`.
- **YJIT ligado e desligado:** `RUBY_YJIT_ENABLE=1` e `0`.

### 1. `Boto::ClientIp`

- **Objetivo:** extrair do `:rate_limit` a regra de IP (`client_ip`,
  `forwarded_client`, `trusted?`, `parse_ip`, `parse_proxies`) para
  `Boto::ClientIp.new(trusted_proxies:)` com `call(env)`. O `:rate_limit`
  passa a usá-la, sem mudar comportamento.
- **Arquivos:**
  - `gems/boto-rb/lib/boto/client_ip.rb` e o teste;
  - `gems/boto-rb-security/lib/boto/plugins/rate_limit.rb` (só a troca).
- **Testes:** sem header; header vindo de proxy confiável; header vindo de
  vizinho não confiável ignorado; vários saltos; IP inválido; CIDR.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb && bundle exec rake test` e
  `cd gems/boto-rb-security && bundle exec rake test`.

### 2. `App` com `fallback:`

- **Objetivo:** `Boto::App.new(..., fallback: nil)`. Com `fallback`, um
  request sem rota (o que hoje dá 404) vai a ele; 405 continua 405. Os
  plugins globais rodam antes, os de endpoint não. Sem `fallback`, nada muda.
- **Arquivos:** `gems/boto-rb/lib/boto/http/app.rb` (e o roteamento, se o
  404 for decidido lá) e os testes.
- **Testes:** GET sem rota vai ao fallback; rota existente não; 405 continua;
  plugin global roda antes do fallback; sem fallback, 404.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb && bundle exec rake test` e a skill
  `benchmark` (toca o caminho do roteador).

### 3. `Boto::StaticSite` no core, com `meta:` e sem `*.map`

- **Objetivo:**
  - mover `gems/boto-rb-cli/lib/boto/cli/support/static_site.rb` para
    `gems/boto-rb/lib/boto/static_site.rb` (`Boto::StaticSite`), com os
    testes; o CLI passa a usar `Boto::StaticSite`; o erro de boot vira
    `Boto::App::BootError` (ou o erro de boot do core que já existir);
  - `meta:` (String ou nil): inserida uma vez, no boot, logo antes de
    `</head>` do `index.html`, com o conteúdo escapado para atributo HTML;
  - `*.map` é 404 mesmo existindo.
- **Arquivos:** os dois caminhos acima, os testes, e os usos no CLI
  (`commands/deploy.rb`).
- **Testes:** os de hoje; `meta` presente no `index.html` servido (e no
  fallback de SPA); `content-length` certo com a meta; `.map` 404.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb && bundle exec rake test` e
  `cd gems/boto-rb-cli && bundle exec rake test`.

### 4. `Boot` monta o app de um spa

- **Objetivo:** para um projeto frontend com `config/plugins.rb` (spa da
  0041; o critério não é o `Gemfile`, porque numa solution antiga o spa
  novo não tem `Gemfile`), o `Boot#app` monta um `App` sem endpoints, com os plugins do
  `config/plugins.rb` e `fallback: Boto::StaticSite.new(dist, meta:)`. A
  `meta` vem do plugin `:telemetry` quando ele tem `browser:`
  (`app.plugin(:telemetry)&.browser_meta(base:)`; até a task 8 existir,
  `nil`). Sem `dist/`, o boot falha com a mensagem do `StaticSite`. Um spa da
  0040 (sem `config/plugins.rb`) não passa por aqui.
- **Arquivos:** `gems/boto-rb/lib/boto/solution/boot.rb` e os testes.
- **Testes:** spa com `dist/` responde o `index.html`; `:health` do
  `config/plugins.rb` responde antes; sem `dist/`, erro; spa sem
  `config/plugins.rb` não é montado.
- **Dependências:** 2, 3.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 5. `boto deploy` serve o spa pelo `Boot`

- **Objetivo:** um spa com `config/plugins.rb` é deployado como um projeto HTTP (o
  `Run` com o app do `Boot`), e o `serve_frontend` do `deploy.rb` fica só
  para o spa da 0040 (sem `config/plugins.rb`). O `DeployPreparation` faz o
  `bundle install` do grupo do spa quando ele tem `Gemfile`.
- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/commands/deploy.rb`,
  `support/deploy_preparation.rb`, `commands/run.rb` (o spa com `config/plugins.rb`
  é um projeto Ruby servível fora de development) e os testes.
- **Testes:** spa novo no deploy passa pelo `Run` e responde o
  `index.html`; spa antigo segue no `serve_frontend`; `prepare` instala o
  grupo do spa novo.
- **Dependências:** 4.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 6. Template spa com `Gemfile`, `config/plugins.rb` e `web-vitals`

- **Objetivo:**
  - `templates/spa/Gemfile.erb` (com `boto-rb-telemetry`, sem versão) e
    `templates/spa/config/plugins.rb.erb` (`:health` e
    `:telemetry, browser: {}`), no estilo do webapi;
  - `web-vitals` 4.2.4 (versão fixa) no `package.json.erb`;
  - `src/main.tsx` chama `startTelemetry()` de `./api/boto/telemetry`;
  - `add.rb`, `project_gemfile_setup.rb` e `projects_gemfile.rb`: o spa novo
    ganha `Gemfile` e grupo no `Gemfile.projects`; quem decide é a
    existência do `Gemfile` do projeto, não o template, para um spa da 0040
    continuar sem grupo.
- **Arquivos:** os do template, os três de suporte acima e o teste do `add`.
- **Testes:** `Gemfile` e `config/plugins.rb` gerados; grupo do spa no
  `Gemfile.projects`; spa sem `Gemfile` continua sem grupo; `main.tsx` com o
  `startTelemetry()`; `web-vitals` no `package.json`.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 7. Eventos do navegador: parse e limites

- **Objetivo:** `Boto::Telemetry::Browser::Payload.parse(body, operations:,
  filter:)`, puro: valida o contrato do navegador (versão, tipos, textos com
  limite como o `BatchSchema`, no máximo 200 eventos, vitals entre 0 e 60 s,
  CLS entre 0 e 10, fora da faixa descartado), descarta operação fora de
  `operations`, normaliza o navegador para família e versão maior, trunca a
  stack em 50 linhas e passa a mensagem pelo `filter:` do `:telemetry`.
  Devolve eventos limpos ou um erro de validação.
- **Arquivos:** `gems/boto-rb-telemetry/lib/boto/telemetry/browser/payload.rb`
  e o teste.
- **Testes:** cada limite (tamanho, eventos, faixas, textos); operação
  desconhecida; mensagem mascarada; stack truncada; navegador normalizado.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-telemetry && bundle exec rake test`.

### 8. Coletor, receiver e `browser:` no `:telemetry`

- **Objetivo:**
  - `Browser::Collector`: séries `pages` (rota, métrica), `browser_calls`
    (ref, operação, status) e `browser_errors` (fingerprint: classe +
    mensagem normalizada + arquivo:linha), pré-alocadas com o teto de
    `routes:` (o excesso vira `"(other)"`), e o trace (`browser` + `fetch`)
    quando o evento traz `trace`;
  - `Browser::Receiver`: app Rack do `POST <base>_boto/rum`: corpo até
    64 KiB, `Sec-Fetch-Site: same-origin` ou `Origin` igual ao host,
    `text/plain` ou `application/json`, limite por IP com `Boto::ClientIp`
    (os `trusted_proxies:` e o store do `:rate_limit` do projeto quando ele
    existir; senão, em memória por processo), 429 contado em `dropped`, 204
    no sucesso;
  - `Options` aceita `browser: { sample:, trace_sample:, routes: }` (padrões
    1.0 em development, 0.1 e 0.01 em produção, 200 rotas);
  - o plugin responde `POST <base>_boto/rum` antes do resto e expõe
    `browser_meta(base:)`; o `Agent`/`Batch` incluem as chaves novas;
  - `operations.json` (task 9) lido no boot de `dist/.boto/operations.json`.
- **Arquivos:** `browser/collector.rb`, `browser/receiver.rb`,
  `options.rb`, `plugins/telemetry.rb`, `agent.rb`, `batch.rb` e os testes.
- **Testes:** cada regra de origem e de volume (429, IP pelo proxy
  confiável); rotas acima do teto viram `(other)`; lote com as chaves novas;
  sem `browser:`, nada muda e a rota `_boto/rum` não existe; meta com os
  valores certos.
- **Dependências:** 1, 7.
- **Comando:** `cd gems/boto-rb-telemetry && bundle exec rake test`.

### 9. Agente TypeScript e `operations.json`

- **Objetivo:**
  - `Boto::CLI::TypeScriptTelemetry.new.source` gera
    `src/api/boto/telemetry.ts`: `startTelemetry()` (lê a `<meta>`, sorteia
    pelo `sample`, não faz nada sem ela), `setRoute()`, normalização de
    rota (segmentos numéricos e UUID viram `:id`), `web-vitals` (LCP, INP,
    CLS, FCP, TTFB), `window.onerror` e `unhandledrejection`, fila com
    envio por `sendBeacon` no `visibilitychange`/`pagehide` e a cada 30 s,
    e `recordCall()`/`traceHeaders()` para o cliente (task 10);
  - o `FrontendClientSync` escreve também esse arquivo e
    `public/.boto/operations.json` (os `operationId` de todos os refs); a
    pasta `src/api/boto/` nunca é tratada como ref órfão; o `stale` e o
    `boto check` cobrem os dois;
  - o Botofile recusa um projeto chamado `boto` (colidiria com a pasta).
- **Arquivos:** `support/type_script_telemetry.rb`,
  `support/frontend_client_sync.rb`, `gems/boto-rb/lib/boto/solution/botofile.rb`,
  os testes e um golden em `test/fixtures/type_script/telemetry.ts`.
- **Testes:** golden; `tsc --strict` no golden quando houver `tsc` (pula
  sem); sync escreve e compara os dois arquivos; `src/api/boto/` não é
  apagado; projeto `boto` recusado.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test` e
  `cd gems/boto-rb && bundle exec rake test`.

### 10. Cliente gerado medindo as chamadas

- **Objetivo:** o `client.ts` importa `recordCall` e `traceHeaders` de
  `../boto/telemetry`; cada chamada manda o `traceparent` quando há trace
  e registra ref, operação, status e duração. Sem `startTelemetry()`, o
  custo é um `if`.
- **Arquivos:** `support/type_script_client.rb`,
  `support/type_script_operation.rb`, os goldens e o teste.
- **Testes:** golden atualizado; `tsc --strict` com o `telemetry.ts` ao
  lado; operação e ref certos no registro.
- **Dependências:** 9.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 11. `BatchSchema` com as chaves do navegador

- **Objetivo:** `pages`, `browser_calls` e `browser_errors` opcionais,
  validados como as séries e os erros de hoje (entradas novas em
  `batch_schema/`); `SPAN_KINDS` ganha `browser` e `fetch`. Lote antigo
  continua válido, versão 1.
- **Arquivos:** `gems/boto-rb-gateway/lib/boto/gateway/monitor/batch_schema.rb`,
  arquivos novos em `batch_schema/` e os testes.
- **Testes:** lote com e sem as chaves; cada limite; span `browser`.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-gateway && bundle exec rake test`.

### 12. Stores com os dados do navegador

- **Objetivo:** `MemoryStore` e `SqlStore` guardam `pages` e
  `browser_calls` na tabela de séries com `kind` novo e os erros de JS na de
  erros com a coluna `source` (`server` ou `browser`, padrão `server`); a
  migration `boto_monitor_*` aplicada sozinha; `Retention` cobre os novos.
- **Arquivos:** `monitor/memory_store.rb`, `monitor/sql_store.rb`,
  `monitor/sql_store/*_writer.rb`, `monitor/schema.rb`,
  `monitor/retention.rb` e os testes.
- **Testes:** ingest e leitura nas duas stores; banco antigo migrado;
  retenção apaga os novos.
- **Dependências:** 11.
- **Comando:** `cd gems/boto-rb-gateway && bundle exec rake test`.

### 13. Consultas e API do monitor para o spa

- **Objetivo:** em `monitor/queries` e `monitor/api`:
  `services/<spa>/pages.json` (p75 por rota e métrica, visualizações e
  séries para os três gráficos), `browser_errors.json` (agrupados, com
  navegadores e páginas), `browser_calls.json` (p50/p95/p99 no navegador e
  p95 no serviço pela mesma ref e operação) e o `kind: "spa"` no
  `services.json`. Traces do spa entram no `traces.json` existente, com a
  árvore pelo `traceparent`.
- **Arquivos:** `monitor/queries.rb`, `monitor/queries/*.rb` (novo
  `browser_view.rb` se precisar), `monitor/api.rb` e os testes.
- **Testes:** cada JSON com dados de exemplo; p75 pelos buckets; p95 do
  serviço casado com a chamada; trace do navegador com o do serviço
  aninhado.
- **Dependências:** 12.
- **Comando:** `cd gems/boto-rb-gateway && bundle exec rake test`.

### 14. Painel: a visão do spa

- **Objetivo:** seguir o design aprovado:
  - Solution: selo `spa` e a nota sobre as colunas do servidor;
  - subabas Páginas, Erros de JS, APIs, Traces e Runtime para o spa;
  - Páginas: cards com ⓘ à direita (tooltip no hover e no foco, botão
    real), gráficos com limite tracejado, tabela com selos e legenda;
  - APIs: barra serviço × rede;
  - Traces: span da página em âmbar e etiqueta de serviço;
  - CSS novo só onde o design pede (selos, ⓘ, barra dividida, cores de
    span), no `panel.css`.
- **Arquivos:** `gems/boto-rb-gateway/lib/boto/gateway/assets/monitor.js`,
  `assets/panel.css` e o teste do painel (o que ele cobre hoje do HTML e
  dos assets).
- **Testes:** os do painel; conferência manual no fechamento.
- **Dependências:** 13.
- **Comando:** `cd gems/boto-rb-gateway && bundle exec rake test`.

### 15. Gateway em development: `_boto/rum` e a `<meta>`

- **Objetivo:** no plugin `:gateway`, para cada frontend, o
  `POST /<spa>/_boto/rum` vai a um `Browser::Receiver` local que entrega no
  mesmo processo (como o `:telemetry` em development), antes do
  `FrontendProxy`; o `FrontendProxy` injeta a `<meta>` (com `sample: 1.0`)
  nas respostas `text/html` do Vite.
- **Arquivos:** `plugins/gateway.rb`, `gateway/frontend_proxy.rb` e os
  testes.
- **Testes:** POST de rum não chega ao Vite; HTML do Vite com a meta;
  outros tipos intocados; sem `boto-rb-telemetry` no bundle, nada muda.
- **Dependências:** 8.
- **Comando:** `cd gems/boto-rb-gateway && bundle exec rake test`.

### 16. Token em development fora do loopback

- **Objetivo:** com `--host`/`BOTO_HOST` diferente de loopback e sem
  `BOTO_MONITOR_TOKEN`, o `boto run` gera um token aleatório
  (`Boto::Security::Token.random` ou `SecureRandom`) e o põe no env dos
  projetos da execução, para o ingest do gateway exigir o token; os agentes
  do mesmo processo continuam entregando direto.
- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/commands/run.rb` (ou um
  suporte novo) e os testes.
- **Testes:** host `0.0.0.0` gera o token; `127.0.0.1` não; token já
  definido é mantido.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 17. Fechamento (sessão principal)

- **Suíte:** `bundle exec rake test` na raiz, com YJIT ligado e desligado.
- **Teste manual:** solution com webapi, spa novo e gateway; `npm install`;
  `boto run`; página aberta, um erro forçado e uma chamada; o painel
  mostrando vitals, erro, chamada e trace do clique ao SQL. Deploy: `boto
  deploy prepare painel` e `boto deploy` com o `dist/`, `POST _boto/rum`
  aceito e o lote chegando ao gateway.
- **Benchmark:** a skill `benchmark` (task 2 toca o roteador).
- **Docs:** recomendação de não publicar o `/_boto/ingest` no ingress.
- **CHANGELOG:** `Unreleased` com as entradas.
- **Contexto:** `sync-claude-context`.

## Ordem e paralelismo

- **Onda 1:** 1, 2, 3, 6, 7, 9, 11 e 16.
- **Onda 2:** 4, 8, 10 e 12.
- **Onda 3:** 5, 13 e 15.
- **Onda 4:** 14.

Sem arquivos em comum dentro da mesma onda. As exceções:

- O 3 e o 5 mexem no `deploy.rb`, e o 5 vem depois.
- O 9 e o 10 mexem no `frontend_client_sync.rb`/cliente, e o 10 vem depois.
- O 9 mexe no `botofile.rb` do core, que nenhuma outra task da onda 1 toca.
