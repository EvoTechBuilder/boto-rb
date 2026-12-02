# Plano: template spa

Status: concluído (2026-12-01)

Proposta aprovada: [0040](../proposals/0040-spa-template.md).

## Objetivo

Entregar o template `spa`, em React com Vite:

- **`boto add spa`** gera o projeto.
- **`boto client`** gera o cliente TypeScript tipado a partir do OpenAPI dos
  refs.
- **`boto run`** sobe o Vite, que no dev com gateway também é servido pelo
  gateway em `/<nome>`.
- **`boto deploy`** serve o `dist/` em produção.
- **`boto check`** e **`deploy prepare`** fazem a mudança de contrato quebrar
  o build.

## Fora de escopo

- Vue e qualquer outro framework (decisão da revisão).
- pnpm, yarn e bun: só `npm`.
- `npm test` no `boto test`.
- Spa na raiz do gateway.
- Proxy de WebSocket no gateway. Só entra se o spike (task 1) falhar; nesse
  caso o plano volta para revisão.
- Template `web`.
- **Métricas do frontend:** ficam para a proposta 0041, que vem logo depois
  desta. Os pontos já combinados:
  - um agente gerado pelo Boto no projeto (`src/api/boto/telemetry.ts`,
    escrito pelo `boto client`), sem pacote npm próprio;
  - Web Vitals pela lib `web-vitals`;
  - erros de JS;
  - latência e `traceparent` pelo cliente gerado;
  - o lote enviado ao servidor do spa (o `StaticSite` em produção, o gateway
    no dev), que o repassa ao monitor com o token;
  - uma aba no painel do gateway.

## Peças compartilhadas

**`Boto::Templates.frontend?(name)`** (task 2): diz se o projeto é frontend,
isto é, tem `package.json`, sobe o Vite no `boto run` e serve o `dist/` no
deploy. É `true` só para o `:spa`.

**`App#frontends`** (task 4): no app de um gateway,
`{"painel" => "http://127.0.0.1:54124"}` para cada ref frontend; vazio nos
outros.

**`TypeScriptClient`** (tasks 5 e 6) é pura:

```ruby
Boto::CLI::TypeScriptTypes.new(document).source            # => "export interface UserSchema { ... }"
Boto::CLI::TypeScriptClient.new(document, ref: "pedidos").files
# => { "types.ts" => "...", "client.ts" => "..." }
```

**`FrontendClientSync`** (task 7): a única peça que escreve ou compara o
`src/api/`.

```ruby
sync = Boto::CLI::FrontendClientSync.new(root:, solution:, err:)
sync.expected("painel")          # => { "src/api/pedidos/types.ts" => "...", ... }
sync.write("painel", dir: root)  # escreve no projeto (ou no OUT do deploy prepare)
sync.stale("painel")             # => ["src/api/pedidos/client.ts"] (vazio se fresco)
```

**Variáveis que o `boto run` passa ao Vite** (task 12), lidas pelo
`vite.config.ts` do template (task 8):

| Variável | Com gateway | Sem gateway |
|---|---|---|
| `BOTO_BASE_PATH` | `/painel/` | `/` |
| `BOTO_HMR_PORT` | porta do Vite | (ausente) |
| `BOTO_PROXY` | `{"/pedidos":"http://127.0.0.1:<porta>"}` | igual |

## Tasks

Comandos de teste, a partir da raiz:

- **Uma gem inteira:** `cd gems/<gem> && bundle exec rake test`.
- **Um arquivo:** `cd gems/<gem> && bundle exec ruby -Itest <arquivo>`.
- **YJIT ligado e desligado:** `RUBY_YJIT_ENABLE=1` e `0`.

### 1. Spike do HMR com o gateway (feito na sessão principal, não no Haiku)

- **Objetivo:** confirmar que o HMR do Vite funciona com
  `base: "/painel/"` e `server.hmr.clientPort` apontando para a porta do
  Vite, com a página servida por outra porta através de um proxy HTTP simples
  (um script Ruby com `Net::HTTP`).
- **Arquivos:** nenhum no repositório; o rascunho fica no scratchpad.
- **Pronto quando:** editar o `App.tsx` atualiza a página aberta pela porta
  do proxy. Se falhar, paramos e a proposta volta para revisão.
- **Dependências:** nenhuma.

### 2. `frontend` no template

- **Objetivo:**
  - a opção `t.frontend` (booleano) no builder;
  - `Template#frontend`;
  - `Templates.frontend?`;
  - a declaração do `:spa` com `frontend true` e o summary "React frontend
    with Vite and a typed client for its APIs".
- **Arquivos:**
  - `gems/boto-rb/lib/boto/template.rb`;
  - `gems/boto-rb/lib/boto/template/builder.rb`;
  - `gems/boto-rb/lib/boto/templates.rb`;
  - `gems/boto-rb/lib/boto/templates/spa/template.rb`;
  - testes em `gems/boto-rb/test/boto/` (os do builder e do registry).
- **Testes:**
  - `frontend true` e `false` aceitos;
  - valor não booleano falha com o caminho do arquivo;
  - o padrão é `false`;
  - `Templates.frontend?(:spa)` é `true` e `(:webapi)` é `false`.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 3. Refs de um frontend no Botofile

- **Objetivo:** no `check_references`, um projeto frontend só referencia
  projetos `http` que não montam refs. Os erros, com a linha do projeto:
  - `spa "painel" can only reference HTTP projects, "dominio" is library`;
  - `spa "painel" cannot reference the gateway "gateway": reference its services`.
- **Arquivos:** `gems/boto-rb/lib/boto/solution/botofile.rb` e o teste do
  Botofile.
- **Testes:**
  - ref para webapi passa;
  - ref para library falha;
  - ref para gateway falha;
  - o ref declarado depois do spa também é conferido.
- **Dependências:** 2.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 4. Gateway aceita refs frontend no boot

- **Objetivo:**
  - `Boot#mount_refs` separa os refs `http` (apps, em `services:`) dos
    frontend (`frontends:`, `"http://127.0.0.1:#{@ports[ref]}"`);
  - um frontend sem porta (fora do `boto run`) fica de fora, sem erro;
  - `App` ganha `frontends:` (padrão vazio, congelado) e o leitor
    `frontends`;
  - o `check_http_ref!` passa a aceitar frontend.
- **Arquivos:** `gems/boto-rb/lib/boto/solution/boot.rb`,
  `gems/boto-rb/lib/boto/http/app.rb` e os testes do boot.
- **Testes:**
  - gateway com refs webapi e spa;
  - `services` só com o webapi;
  - `frontends` com a URL da porta;
  - sem porta, `frontends` vazio;
  - ref library continua falhando.
- **Dependências:** 2.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 5. Tipos TypeScript a partir do OpenAPI

- **Objetivo:** `Boto::CLI::TypeScriptTypes.new(document).source` gera um
  `export interface` por `components/schemas`. O mapeamento:
  - `integer` e `number` -> `number`;
  - `string` (inclusive `date`, `date-time`, `decimal` e `uuid`) -> `string`;
  - `boolean` -> `boolean`;
  - `type: [object, array]` (Json) -> `unknown`;
  - `binary` -> `Blob`;
  - `enum` -> união de literais;
  - `array` -> `T[]`;
  - `$ref` -> nome do tipo;
  - fora de `required` -> `campo?:`.
  - O nome do schema vira identificador TS válido, e a saída é determinística
    (ordem alfabética).
- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/support/type_script_types.rb`;
  - teste em `gems/boto-rb-cli/test/boto/cli/support/`;
  - golden em `gems/boto-rb-cli/test/fixtures/type_script/`.
- **Testes:**
  - cada mapeamento acima;
  - schema aninhado por `$ref`;
  - o golden de um documento completo.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 6. Cliente TypeScript a partir do OpenAPI

- **Objetivo:** `Boto::CLI::TypeScriptClient.new(document, ref:).files`
  devolve `types.ts` (da task 5) e `client.ts`:
  - cabeçalho "Generated by boto client from <ref>. Do not edit.";
  - `export const <ref> = createClient()` com uma função por `operationId`
    (camelCase);
  - params de rota e de query no objeto, e o corpo em `body`;
  - `multipart/form-data` com `FormData`;
  - verbo `QUERY` com corpo;
  - retorno tipado pelo schema 2xx;
  - `BotoApiError` com o `problem+json`;
  - base `import.meta.env.VITE_BOTO_API_<REF>` ou `/<ref>`;
  - `createClient({ headers })` para auth.
  - Sem dependência npm.
- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/support/type_script_client.rb`;
  - teste;
  - goldens em `gems/boto-rb-cli/test/fixtures/type_script/`.
- **Testes:**
  - goldens de GET com param de rota, POST com body, QUERY, upload e rota
    versionada (`/v2/...`);
  - operação sem retorno;
  - nome de ref com `_` -> constante e variável de ambiente corretas.
  - Se o `npx tsc` estiver no PATH, um teste extra roda
    `tsc --noEmit --strict` nos goldens (pulado sem Node).
- **Dependências:** 5.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 7. `FrontendClientSync` e `boto client`

- **Objetivo:**
  - **`FrontendClientSync`:** para cada ref do spa, o documento do
    `Boto::OpenAPI.generate` (boot como no `boto openapi`, em development)
    vira arquivos em `src/api/<ref>/`. `write` apaga as pastas de refs que
    não existem mais. `stale` compara.
  - **Comando `boto client [projeto] [--check]`:** sem projeto, o
    `BOTO_PROJECT` ou todos os spa. `--check` sai com 1 e lista os arquivos
    desatualizados. Projeto que não é frontend é recusado.
- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/support/frontend_client_sync.rb`;
  - `gems/boto-rb-cli/lib/boto/cli/commands/client.rb`;
  - o registro de comandos (siga o padrão dos outros, com `POSITION`);
  - testes.
- **Testes:**
  - escreve;
  - `--check` com 0 e 1;
  - ref removido apaga a pasta;
  - `BOTO_PROJECT`;
  - recusa webapi;
  - spa sem refs não escreve nada.
- **Dependências:** 2, 6.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 8. Arquivos do template spa e o `boto add spa`

- **Objetivo:**
  - **`gems/boto-rb-cli/templates/spa/`:**
    - `package.json.erb` (nome, scripts `dev`, `build: tsc -b && vite build`
      e `preview`; React, Vite, TypeScript e `@vitejs/plugin-react` com
      versões fixas);
    - `vite.config.ts` (lê `BOTO_BASE_PATH`, `BOTO_HMR_PORT` e
      `BOTO_PROXY`; o proxy tira o prefixo);
    - `tsconfig.json`, `index.html`, `src/main.tsx` e `src/App.tsx`;
    - `.gitignore` (`node_modules/` e `dist/`);
    - `.env.example` (os dois casos de API em produção);
    - `README.md.erb`;
    - `bin/boto` e `bin/console`, iguais aos do webapi;
    - `Dockerfile.erb`, com estágio Node (`npm ci`, `npm run build`) e
      imagem final Ruby com usuário sem privilégio, que roda
      `boto deploy` (siga `.claude/rules/templates.md`).
  - **`add.rb`:**
    - para frontend, sem Gemfile do projeto e sem banco;
    - com refs, chama o `FrontendClientSync#write`;
    - imprime `next: cd <path> && npm install`.
- **Arquivos:** os do template, `gems/boto-rb-cli/lib/boto/cli/commands/add.rb`
  e o teste do `add`.
- **Testes:**
  - conteúdo renderizado (nome no `package.json`, variáveis no
    `vite.config.ts`);
  - sem `Gemfile`;
  - `bin/` com 0755 e `ruby -c`;
  - `src/api/pedidos/` criado com `--refs pedidos`;
  - Botofile com a linha do spa;
  - `Gemfile.projects` sem grupo do spa.
- **Dependências:** 2, 3, 7.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 9. `StaticSite`

- **Objetivo:** um app Rack do `dist/`:
  - `Rack::Files` para os arquivos;
  - `/assets/*` com `Cache-Control: public, max-age=31536000, immutable`;
  - `index.html` lido no boot, com `no-cache`;
  - um caminho sem extensão que não existe devolve o `index.html`;
  - um caminho com extensão que não existe é 404;
  - dotfile é 404;
  - `base:` (padrão `/`) tira o prefixo.
  - Headers em constantes congeladas.
- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/support/static_site.rb` e o
  teste (com `Rack::MockRequest` num `dist/` temporário).
- **Testes:**
  - cada regra acima;
  - `..` recusado;
  - `HEAD`;
  - `dist/` ou `index.html` ausente falha no boot com uma mensagem clara.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 10. `ViteProcess`

- **Objetivo:**
  - `ViteProcess.new(dir:, port:, host:, env:, spawner:, err:)` com `start`
    e `stop`;
  - `start` roda `npm run dev -- --port N --strictPort --host H` como array,
    sem shell, com `pgroup: true` e `chdir: dir`;
  - `stop` manda TERM ao grupo e espera, com timeout e KILL depois;
  - erros claros sem `node_modules/` (diz para rodar `npm install`) e sem
    `npm` no PATH;
  - o spawner é injetado (padrão `Process.spawn`).
- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/support/vite_process.rb` e o
  teste.
- **Testes:**
  - argv, env e opções do spawn;
  - `stop` com TERM no grupo;
  - KILL depois do timeout;
  - as duas mensagens de erro.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 11. `PortPlan` e `PortAnnouncement` com frontend

- **Objetivo:**
  - **`PortPlan`:** um spa ref de gateway ganha porta livre, como os
    serviços; sem gateway, porta sequencial.
  - **`PortAnnouncement`:** o spa no bloco do gateway, com
    `http://host:3000/painel` e `(vite http://host:<porta>)`; sem gateway, a
    linha com `(vite)`.
  - O anúncio recebe quais nomes são frontend.
- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/support/port_plan.rb`;
  - `gems/boto-rb-cli/lib/boto/cli/support/port_announcement.rb`;
  - os testes dos dois.
- **Testes:** os dois casos de porta e as duas formas do anúncio.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 12. `boto run` com frontend

- **Objetivo:**
  - **Projetos:** frontend é servível.
    - `boto run painel` sobe o painel e os refs dele.
    - `boto run gateway` sobe também os spa que ele referencia.
  - **Boot:** os frontends ficam fora do boot Ruby (não há app Rack). Cada
    um vira um `ViteProcess`, com as variáveis da tabela das peças
    compartilhadas e a porta do `PortPlan`.
  - **Vida do processo:**
    - inicia depois que os servidores sobem e para no shutdown (`ensure`);
    - se o Vite cair, um aviso no `err` e as APIs seguem;
    - com `--processes > 1` ou fora de development, frontend não sobe e
      avisa.
  - **Cliente:** o `FrontendClientSync#write` roda antes de subir o Vite.
- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/commands/run.rb` e o teste
  do `run` (spawner e server factory injetados).
- **Testes:**
  - solution com webapi e spa;
  - com gateway (env com `BOTO_BASE_PATH=/painel/` e `BOTO_HMR_PORT`);
  - sem gateway (`BOTO_BASE_PATH=/`);
  - `boto run painel` sobe o `pedidos`;
  - `stop` chamado no shutdown;
  - o cliente escrito antes do spawn.
- **Dependências:** 4, 7, 10, 11.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 13. Reload regenera o cliente

- **Objetivo:** depois de um reload que deu certo, o `Reloader` chama o
  `FrontendClientSync#write` dos spa cujos refs estão na solution
  recarregada. Um erro de geração vira aviso, e o reload não falha.
  Recebe por argumento um callback `after_reload:`, e o `run.rb` o liga.
- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/support/reloader.rb`;
  - `gems/boto-rb-cli/lib/boto/cli/commands/run.rb`;
  - os testes do reloader.
- **Testes:**
  - o callback chamado depois do reload bem-sucedido;
  - não chamado no reload que falhou;
  - erro no callback vira aviso.
- **Dependências:** 12.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 14. Deploy do spa

- **Objetivo:**
  - **`DeployBundle`:** um frontend vai sozinho, sem refs, como o gateway.
  - **`DeployPreparation`:** para o spa, escreve o `src/api/` fresco no OUT
    (`FrontendClientSync#write(dir: out)`) e pula o `bundle install` de
    grupos de projeto.
  - **`boto deploy`:** um único projeto frontend é deployável. Serve
    `StaticSite.new(dist, base: "/")` pelo mesmo `Server` e com os mesmos
    workers.
- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/support/deploy_bundle.rb`;
  - `gems/boto-rb-cli/lib/boto/cli/support/deploy_preparation.rb`;
  - `gems/boto-rb-cli/lib/boto/cli/commands/deploy.rb`;
  - os testes.
- **Testes:**
  - `prepare painel`: o OUT só com o painel, o Botofile reduzido e o
    `src/api/` fresco (mesmo com o do projeto desatualizado);
  - `boto deploy` numa solution só com o spa serve o `index.html`;
  - sem `dist/`, erro claro.
- **Dependências:** 7, 9.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 15. `boto check` com spa e gateway

- **Objetivo:**
  - **Spa:** o `src/api/` desatualizado é problema (falha), com os arquivos
    e a dica `boto client <projeto>`.
  - **Gateway:** um endpoint com rota `/` num projeto gateway é aviso, com a
    explicação de que o `GET /` do gateway responde antes dele.
- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/commands/check.rb`, uma
  classe de suporte por regra (no padrão das `*Warning`) e os testes.
- **Testes:** fresco passa, desatualizado falha, aviso do gateway.
- **Dependências:** 7.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 16. `FrontendProxy` e `Mounts` com frontends

- **Objetivo:**
  - **`Boto::Gateway::FrontendProxy.new(url)`:**
    - app Rack que repassa o request ao Vite com `Net::HTTP`, com o caminho
      inteiro (`SCRIPT_NAME + PATH_INFO`), a query, o método, os headers
      (sem hop-by-hop) e o corpo;
    - devolve status, headers (sem hop-by-hop) e corpo;
    - Vite fora do ar dá 502 com um JSON curto.
  - **`Mounts`:** recebe `frontends:` e monta em `/<nome>`; `prefixes:` com
    o nome de um frontend é erro.
- **Arquivos:**
  - `gems/boto-rb-gateway/lib/boto/gateway/frontend_proxy.rb`;
  - `gems/boto-rb-gateway/lib/boto/gateway/mounts.rb`;
  - os testes (o proxy contra um `TCPServer`/WEBrick local de teste).
- **Testes:**
  - caminho inteiro e query repassados;
  - POST com corpo;
  - hop-by-hop removido;
  - 502;
  - `Mounts` com frontend;
  - prefixo recusado.
- **Dependências:** 4.
- **Comando:** `cd gems/boto-rb-gateway && bundle exec rake test`.

### 17. Plugin `:gateway`: frontends, `GET /` e painel

- **Objetivo:**
  - **`attach`:** monta os `app.frontends` com `FrontendProxy` no URLMap
    (development).
  - **`GET`/`HEAD` em `/` exato:** responde
    `{"status":"up","panel":"<base_url>/_boto"}`, sem `panel` quando o painel
    está desligado. Vale em todo ambiente, antes do roteamento.
  - **Painel:** lista o spa com a marca `vite` (`ServiceInfo` e `Page`).
- **Arquivos:**
  - `gems/boto-rb-gateway/lib/boto/plugins/gateway.rb`;
  - `gems/boto-rb-gateway/lib/boto/gateway/panel.rb`;
  - `gems/boto-rb-gateway/lib/boto/gateway/service_info.rb` e a `page` ou
    view;
  - os testes do plugin e do painel.
- **Testes:**
  - `GET /` em development e production;
  - `X-Forwarded-Proto: https` na URL;
  - painel desligado sem `panel`;
  - `POST /` e `/x` seguem o caminho normal;
  - `/painel/x` chega ao proxy;
  - o painel mostra o spa.
- **Dependências:** 16.
- **Comando:** `cd gems/boto-rb-gateway && bundle exec rake test`.

### 18. Fechamento (sessão principal)

- **Suíte:** `bundle exec rake test` na raiz, com YJIT ligado e desligado.
- **Teste manual:**
  - `boto new` + `boto add webapi pedidos` + `boto add spa painel --refs
    pedidos` + `boto add gateway gateway --refs pedidos,painel` +
    `npm install`;
  - `boto run`: página em `:3000/painel/`, chamada a `/pedidos` e HMR;
  - `boto deploy prepare` e `docker build` do painel, e uma mudança de
    contrato quebrando o build.
- **Benchmark:** a skill `benchmark` não é necessária, porque o caminho do
  request das APIs não muda.
- **CHANGELOG:** `Unreleased` com as entradas da proposta.
- **Contexto:** `sync-claude-context` (o `CLAUDE.md` ainda cita Vue).

## Ordem e paralelismo

- **Onda 1:** 2, 5, 9, 10 e 11.
- **Onda 2:** 3, 4 e 6.
- **Onda 3:** 7 e 16.
- **Onda 4:** 8, 12, 14, 15 e 17.
- **Onda 5:** 13.

Sem arquivos em comum dentro da mesma onda. As exceções:

- O 12 e o 13 mexem no `run.rb`, então o 13 vem depois.
- O 8 e o 14 mexem no Dockerfile do template e no deploy, mas em arquivos
  diferentes.
- O spike (1) roda antes da onda 3, porque o 16 e o 17 dependem dele.
