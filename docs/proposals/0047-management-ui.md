# 0047: painel de gestão numa gem própria (`boto-rb-management-ui`)

Status: implementada

## Problema

O painel `/_boto` e o monitor moram no `boto-rb-gateway`, presos ao projeto
gateway:

1. **Sem gateway, sem painel.** Uma solution sem projeto `gateway` não tem
   onde ver os serviços, e a telemetria de development é descartada: o
   agente entrega no `Telemetry::Delivery::InProcess`
   (`boto-rb-telemetry/lib/boto/telemetry/delivery/destination.rb:28`), e
   só o gateway registra um receptor (`gateway.rb:145`). O `boto run` só
   avisa (`cli/warnings/telemetry_gateway.rb:11`).
2. **O painel só vê as refs do gateway.** A lista vem de `mounts.entries`
   (`gateway/panel/page.rb:9`), ou seja, dos serviços que o gateway
   referencia. Um serviço fora das refs não aparece.
3. **Duas funções num projeto só.** Em produção o gateway não roteia (o
   ingress roteia); ele existe só para guardar o monitor, e por isso exige
   `:auth`, `BOTO_MONITOR_TOKEN` e `:database` (`monitor_setup.rb:27`).
   Quem quer só o roteamento de development leva junto o monitor, e quem
   quer só o monitor precisa de um projeto gateway.

## API pública

### Development: só adicionar a gem

```ruby
# Gemfile (raiz da solution)
gem "boto-rb-management-ui"
```

```bash
bin/boto bundle
bin/dev
```

```text
Boto running on http://127.0.0.1:3000 (sales)
Boto running on http://127.0.0.1:3001 (storefront)
Management UI on http://127.0.0.1:3900
```

- O `boto run` da solution inteira (sem argumento) sobe o painel numa porta
  própria, no mesmo processo, ao lado dos serviços.
- A porta é `BOTO_MANAGEMENT_PORT` (padrão `3900`, `0` = livre). O
  `--dev-container` passa a encaminhar a `3900`.
- O painel fica na raiz da porta (`/`), com as mesmas abas de hoje:
  serviços, rotas, health, env mascarado, links de OpenAPI e docs, e o
  Monitor.
- Lista **todos** os apps que o `boto run` subiu, com ou sem gateway. Com
  um gateway, cada serviço mostra também o endereço pelo gateway
  (`http://127.0.0.1:3000/sales`).
- A telemetria de development chega sozinha: o painel registra o receptor
  do `InProcess`. Nada a configurar no `:telemetry`.
- `boto run <projeto>` (um projeto só) não sobe o painel.

### Produção: um serviço próprio

```bash
bin/boto deploy prepare management-ui --out build/management-ui
```

```dockerfile
# Dockerfile.management-ui (raiz da solution; o site traz este arquivo)
FROM ruby:4.0-slim
WORKDIR /app
COPY . .
RUN bin/boto deploy prepare management-ui --out /srv && cd /srv && bundle install
WORKDIR /srv
CMD ["bin/boto", "deploy"]
```

- `management-ui` é um nome reservado no `deploy prepare` e no `deploy`,
  como o `boto` no Botofile: a solution reduzida leva só o Botofile sem
  projetos e as gems do Gemfile da raiz.
- Configuração só por variáveis de ambiente:

| Variável | Obrigatória | O que faz |
|---|---|---|
| `BOTO_MONITOR_TOKEN` | sim | Token que o `POST /ingest` confere (o mesmo dos serviços). |
| `DATABASE_URL` | sim | Banco do monitor (Postgres ou `sqlite://`), com as tabelas `boto_monitor_*` aplicadas sozinhas. |
| `BOTO_MANAGEMENT_USERS` | sim | `nome:hash` separados por vírgula; Basic auth no painel. O hash é do `Boto::Security::Password`. |
| `BOTO_MONITOR_RETENTION` | não | Dias de métricas e de traces, `7,3` por padrão. |
| `BOTO_MONITOR_PUBLIC_INGEST` | não | `1` aceita lote repassado por proxy público (hoje `public_ingest: true`). |

- O boot falha sem as três obrigatórias, como o gateway faz hoje.
- Os serviços apontam `BOTO_MONITOR_URL` para o management-ui, e o agente
  manda para `<url>/ingest` (hoje `<url>/_boto/ingest`).

### O gateway depois

```ruby
# apps/gateway/config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :gateway, prefixes: { "users" => "/accounts" }
end
```

- O `:gateway` volta a só rotear em development: monta as refs, faz o proxy
  do Vite dos spas e injeta a `<meta>` da telemetria do browser.
- `GET /` continua respondendo `{"status":"up","panel":"<url>"}`, com a URL
  do management-ui (`BOTO_MANAGEMENT_URL` em produção; em development, a do
  `boto run`; sem a gem, sem a chave `panel`).
- Em produção o gateway não exige mais `:auth`, token nem `:database`; sem
  rotas a servir, o `boto check` sugere tirar o projeto do deploy.
- `panel:`, `retention:` e `public_ingest:` saem do `:gateway`; o boot
  recusa a opção desconhecida, como faz com qualquer outra.

### Abas só do que existe

O painel mostra uma aba ou subaba só quando o recurso existe na solution;
nada aparece vazio ou desligado:

| Aba | Aparece quando |
|---|---|
| Serviços | sempre |
| Gateway | o Botofile tem um projeto com template `gateway` (em produção, nunca: o gateway não monta nada) |
| Monitor | algum projeto declara `:telemetry` (em development); em produção, sempre |

Dentro do Monitor, as subabas de cada serviço seguem a mesma regra:

| Subaba | Aparece quando |
|---|---|
| Rotas, Erros, Traces, Runtime | o serviço manda telemetria (projeto HTTP com `:telemetry`) |
| N+1 | o serviço tem o `:database` |
| Streams | o serviço tem um endpoint com `events` |
| Páginas, Erros de JS, APIs | o serviço é um spa com `:telemetry, browser:` |

Em development a decisão vem do Botofile e dos apps do boot; em produção,
dos lotes recebidos (um serviço sem lote de `streams` não ganha a subaba).

### O gateway no painel

O gateway é um serviço como os outros, então o management-ui mostra os
recursos dele também, e mais o que só ele tem:

- **Na lista de serviços:** o gateway aparece com o selo `gateway`, com
  porta, health (`/health/ready` no mesmo processo), plugins, env mascarado
  e as próprias rotas (o `GET /` e as que o projeto declarar).
- **Aba Gateway (development):** a tabela de montagem que o `:gateway`
  montou no boot, uma linha por entrada: prefixo (`/sales`, `/accounts`
  quando há `prefixes:`), destino (serviço ou spa), porta do destino e o
  health do destino. O management-ui lê do próprio plugin, pelo
  `app.plugin(:gateway).mounts` (leitor que já existe; as entradas são `[nome, prefixo, app]`) no app do gateway
  que o `boto run` entrega no `context.gateway`.
- **Monitor:** com `plugin.use :telemetry` no gateway, ele aparece no
  Monitor como qualquer serviço: requests por rota e status, latência,
  erros, traces e runtime. Um trace que entra pelo gateway e segue para o
  serviço já chega aninhado, pelo span `http` e pelo `traceparent` da
  proposta 0037. Ligar é o mesmo de qualquer serviço: `plugin.use
  :telemetry` no `config/plugins.rb` do gateway.
- **Produção:** o gateway não roteia (o ingress roteia), então não há
  tabela de montagem; o que ele expõe chega pelo `:telemetry`, como nos
  outros serviços.

### Monitoramento do spa

**Produção não muda.** O spa com `config/plugins.rb` sobe como `Boto::App`
(proposta 0041): o `Boto::StaticSite` injeta a `<meta name="boto-telemetry">`,
o `Browser::Receiver` recebe o `POST <base>_boto/rum` no próprio servidor do
spa e o agente manda o lote ao `BOTO_MONITOR_URL`, agora o management-ui.

**Development: o Vite repassa `/_boto` ao management-ui, com ou sem
gateway.** Hoje o spa de development é só o Vite, e quem recebe o beacon e
injeta a `<meta>` é o gateway. Passa a ser assim:

1. **Beacon pelo proxy que já existe.** O `boto run` acrescenta ao
   `BOTO_PROXY` do spa a entrada `"<base>_boto"` apontando para
   `http://127.0.0.1:3900/spas/<nome>`. O `vite.config.ts` gerado já tira o
   prefixo (`rewrite`), então `POST /_boto/rum` chega ao management-ui como
   `POST /spas/storefront/rum`, na mesma origem da página (o `sendBeacon`
   não precisa de CORS). Atrás do gateway, a base é `/storefront/` e a
   entrada vira `/storefront/_boto`; o gateway só repassa ao Vite, como já
   faz com o resto.
2. **Configuração sem `<meta>`.** Em development, o `startTelemetry()`
   gerado, sem achar a `<meta>`, busca uma vez `<base>_boto/telemetry.json`
   (o mesmo proxy), que o management-ui responde com o conteúdo que a
   `<meta>` teria, lido do `:telemetry, browser:` do `config/plugins.rb` do
   spa. Só com `import.meta.env.DEV`: o build de produção nunca faz essa
   busca.
3. **Receptor no management-ui.** O `BrowserTelemetry` de hoje muda para a
   gem nova sem mudar de regra: um `Browser::Receiver` por spa (origem,
   tamanho, 60 por minuto por IP, máscara, só operações do
   `public/.boto/operations.json`) e um agente com o nome do spa, que
   entrega pelo `InProcess`. O painel mostra Páginas, Erros de JS, APIs e
   Traces como hoje.
4. **O gateway sai do caminho.** Ele deixa de receber `/<spa>/_boto/rum` e
   de injetar a `<meta>`: só monta as refs e faz o proxy do Vite.
5. **Spa sem `:telemetry, browser:`** (ou spa da 0040, sem
   `config/plugins.rb`): o `telemetry.json` responde 404 e o agente fica
   desligado, como hoje sem a `<meta>`. Sem a gem, o `BOTO_PROXY` não ganha
   a entrada e nada muda.

### Assinaturas

- `Boto::ManagementUi` (gem `boto-rb-management-ui`).
- Ponto de extensão novo no `boto-rb-cli`, para uma gem subir um app ao lado
  da solution no `boto run`:

```ruby
# lib/boto/companions/management_ui.rb (descoberto por Gem.find_files)
Boto::CLI::Companion.define(:management_ui) do |companion|
  companion.port env: "BOTO_MANAGEMENT_PORT", default: 3900
  companion.app { |context| Boto::ManagementUi::App.new(context) }
end
```

  - `context`: `solution`, `apps` (todos os `Boto::App` do boot, por nome,
    com a porta de cada um), `gateway` (o app do gateway, se houver),
    `env_name` e `host`.
  - Só a solution inteira em development sobe companions; `start` e `stop`
    seguem os do `Server`.

## Estrutura

### Gem nova: `gems/boto-rb-management-ui/`

```
lib/boto/management_ui.rb             # Zeitwerk, VERSION
lib/boto/management_ui/app.rb         # Rack: /, /services.json, /monitor/*, /ingest, /rum, assets
lib/boto/management_ui/setup.rb       # MonitorSetup de hoje, lendo as variáveis acima
lib/boto/management_ui/service_list.rb # apps do boot -> ServiceInfo (com o endereço pelo gateway)
lib/boto/management_ui/gateway_view.rb # aba Gateway: a tabela de montagem e o health de cada destino
lib/boto/management_ui/panel/...      # movido de boto-rb-gateway/lib/boto/gateway/panel/
lib/boto/management_ui/monitor/...    # movido de boto-rb-gateway/lib/boto/gateway/monitor/
lib/boto/management_ui/assets/...     # movido de boto-rb-gateway/lib/boto/gateway/assets/
lib/boto/management_ui/browser_telemetry.rb # movido
lib/boto/companions/management_ui.rb  # o define acima
db/migrations/                        # movido de boto-rb-gateway/db/migrations
test/                                 # os testes de panel/ e monitor/ movidos
```

- Dependências: `boto-rb`, `boto-rb-data` (o `SqlStore` de produção) e
  `boto-rb-security` (`Boto::Authentication::Basic` e
  `Boto::Security::Password`). `boto-rb-telemetry` segue opcional, como
  hoje.
- Conexão de produção a partir do `DATABASE_URL`, sem projeto: o
  `boto-rb-data` ganha `Boto::Database::Connections.open(url)`, o
  `open_connection` do plugin `:database` (hoje privado) tornado público.

### `boto-rb-cli`

- `lib/boto/cli/companion.rb` (registro e DSL) e a subida dos companions no
  `commands/run.rb` e no `server.rb`, depois dos projetos.
- `deployment/`: o nome reservado `management-ui` no `deploy prepare` e no
  `deploy`.
- `warnings/telemetry_gateway.rb` vira `warnings/telemetry_management_ui.rb`:
  avisa sobre `:telemetry` sem a gem, não mais sem gateway.
- `--dev-container` encaminha a `3900`.
- `frontend/runner.rb`: a entrada `<base>_boto` no `BOTO_PROXY` quando a gem
  está no bundle; `frontend/type_script_telemetry.rb`: o agente gerado busca
  o `telemetry.json` em development quando não há `<meta>`.

### `boto-rb-gateway`

- Fica com `plugins/gateway.rb`, `routing/` e o template.
- Não depende do `boto-rb-management-ui`: o `BrowserTelemetry`, a injeção
  da `<meta>` e o desvio de `/<spa>/_boto/rum` saem do gateway.

### `boto-rb` (core)

- O Botofile recusa um projeto chamado `management-ui`.

### Site

As 14 páginas que citam `/_boto` (7 em cada língua): o tutorial do gateway
(capítulo 10) e o do frontend (9) mostram o painel na `3900`; o guia
`running`, `telemetry` e `spa`; a referência `plugins` (`:gateway` sem as
opções do monitor) e uma seção nova sobre o management-ui no `running` e na
referência de variáveis de ambiente.

## Fase do roadmap

Fase 4 (em andamento), antes do beta num serviço real: o painel sem gateway
é o que um time que começa vê primeiro.

## Performance

- **Boot:** um app a mais, montado depois dos projetos; o roteador do painel
  é o mesmo de hoje. Sem a gem, nada muda.
- **Por request dos serviços:** nada. O painel tem listener próprio; os
  serviços não passam por ele.
- **Telemetria:** o caminho do agente não muda (o mesmo `InProcess` em
  development, o mesmo `Sender` HTTP em produção).
- **Gateway em development:** perde o desvio `/_boto` no `call`; o resto
  segue igual.

## Segurança

- **Development:** o painel escuta no mesmo host do `boto run`
  (`127.0.0.1` por padrão). Fora do loopback vale a regra de hoje: sem
  `BOTO_MONITOR_TOKEN`, o `boto run` gera um token por execução para o
  ingest. O painel mostra o env mascarado (`Panel::Masking`), como hoje.
- **Produção:** o boot falha sem Basic auth, sem token ou sem banco. A
  senha vai como hash scrypt, nunca em texto. O ingest mantém o 403 para
  lote repassado por proxy público, o limite de bytes e o 429.
- **Superfície menor no gateway:** em produção ele deixa de guardar dados e
  de expor um painel.

## Compatibilidade

Antes da 1.0: entra numa minor (`0.31.0`), sem camada de transição. O
CHANGELOG registra em `Changed`:

- o painel e o monitor saem do gateway para o `boto-rb-management-ui`;
- o `:gateway` perde `panel:`, `retention:` e `public_ingest:` e deixa de
  servir `/_boto`;
- o agente manda para `<BOTO_MONITOR_URL>/ingest`;
- `Boto::Gateway::Panel` e `Boto::Gateway::Monitor` viram
  `Boto::ManagementUi::Panel` e `Boto::ManagementUi::Monitor`.

## Testes planejados

- **Companion (`boto-rb-cli`):** a gem no bundle registra o companion; o
  `boto run` da solution sobe a porta `3900` (e a livre com `0`); o
  `boto run <projeto>` não sobe; sem a gem, nada muda.
- **Lista de serviços:** solution sem gateway lista todos os apps; com
  gateway, lista também os que não são refs dele e mostra o endereço pelo
  gateway; spa aparece como frontend.
- **Telemetria em development:** um lote do agente real chega ao monitor
  sem gateway (teste de contrato que já existe, agora na gem nova).
- **Produção:** o boot falha sem cada variável obrigatória; o Basic auth
  com hash protege `/` e `/monitor/*`; `/ingest` com token, 403 por proxy
  público e 429; o `SqlStore` a partir do `DATABASE_URL` (SQLite).
- **Deploy:** `deploy prepare management-ui` gera a solution reduzida sem
  projetos; o Botofile recusa um projeto `management-ui`.
- **Gateway:** só roteia; recusa `panel:`, `retention:` e
  `public_ingest:`; `GET /` traz a URL do management-ui.
- **Gateway no painel:** aparece na lista com o selo `gateway`; a aba
  Gateway lista prefixo, destino, porta e health de cada entrada (com
  `prefixes:` e com spa); com `:telemetry`, o gateway entra no Monitor e o
  trace do serviço chamado vem aninhado.
- **Spa em development:** com e sem gateway, o `BOTO_PROXY` ganha a entrada
  `_boto`; o beacon chega ao receptor do spa certo; o `telemetry.json`
  devolve a config do `config/plugins.rb` e 404 sem `browser:`; o agente
  gerado só busca a config com `import.meta.env.DEV`.
- **Movidos:** os testes de `panel/` e `monitor/` (28 arquivos) passam na
  gem nova sem mudar asserção, só o namespace.

## Alternativas descartadas

- **Gateway continua guardando o monitor em produção:** mantém as duas
  funções num projeto só, que é o problema 3.
- **Management-ui só em development:** divide o painel em duas gems e deixa
  o código do monitor de produção no gateway.
- **Management-ui como template (`boto add management-ui`):** pede um
  projeto e arquivos para algo que não tem código do usuário; o pedido é
  "só adicionar a gem".
- **Painel montado em `/_boto` de cada serviço:** repete o painel em todo
  serviço e mistura rotas do Boto com as do projeto.
- **Processo separado no development:** perde o `InProcess` e o acesso aos
  apps em memória (health, rotas, env), que é o que o painel mostra hoje.

## Desvios na implementação

- O `Companion::Context` ganhou `frontends` (nome => configuração do projeto,
  lida sem carregar código): em development o spa roda só no Vite, sem
  `Boto::App`, e sem isso o management-ui não achava a telemetria do
  navegador dele.
- O template do gateway não gera `config/database.yml` nem as gems de
  segurança, de dados e o driver: um template que monta as refs não tem
  banco (`Boto::Templates.database?`).
- O gateway deixou de reservar o prefixo `/_boto`; os spas usam
  `/<spa>/_boto`, que fica sob o prefixo do projeto.
- `startTelemetry()` do agente gerado virou `async`, por causa da busca do
  `telemetry.json` em development.
- `boto deploy` do management-ui pede `BOTO_PROJECT=management-ui`: a
  solution preparada não tem projetos de onde deduzir o alvo.
