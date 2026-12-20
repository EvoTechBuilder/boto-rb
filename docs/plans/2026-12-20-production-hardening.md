# Plano: endurecimento para produção

Status: concluído (2026-12-20). Suíte completa verde com YJIT ligado e desligado; benchmarks sem alocação a mais por request e req/s dentro do ruído (±2,3%). Proposta:
[0079](../proposals/0079-production-hardening.md). Origem:
[auditoria de 2026-12-20](../audits/2026-12-20-production-readiness.md).

## Objetivo

Corrigir no framework os cinco bloqueadores da auditoria (B1 a B5) e os
médios e baixos que a 0079 aceitou, com testes. Um projeto novo, com a
configuração padrão e um ingress na frente, fica pronto para uma aplicação
crítica.

## Fora de escopo

- Store de sessão no servidor. A revogação fica no `verify:`.
- Timeout por request, limite de conexões e prazo total de headers no
  servidor: ficam com o ingress.
- Reciclagem de worker (M7) e sessão acima de 4096 bytes (M4).
- Mudar o padrão `expire_after: nil` do plugin. Só o template muda.

## Grupos de execução

As tasks de um grupo não dividem arquivos e rodam em paralelo.

| Grupo | Tasks |
|---|---|
| A | 1, 2, 5, 6, 9, 11, 12, 13, 14 |
| B | 3, 7, 8 |
| C | 4 |
| D | 10 |
| E | 15 |

## Tasks

### 1. Janelas do rate limit por período (B1)

- **Objetivo:** o `MemoryStore` conta cada período em separado.
  - Uma janela é indexada por `[period, window]`.
  - O incremento descarta só as janelas vencidas do mesmo período.
  - O `max_keys` vale para o store inteiro: ao passar do teto, sai a chave
    mais antiga da janela atual, como hoje.
- **Arquivos:** `gems/boto-rb-security/lib/boto/plugins/rate_limit/memory_store.rb`.
- **Testes:** `gems/boto-rb-security/test/boto/plugins/rate_limit/memory_store_test.rb`.
  - Períodos 3600 e 60 intercalados contam `1..10` cada um (regressão da
    auditoria).
  - A janela vencida de um período sai, e a do outro fica.
  - `size` soma tudo.
  - `max_keys` total.
  - O teste de alocação do incremento não piora: se não existir, criar um,
    com o mesmo número de objetos antes e depois.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-security && bundle exec rake test`.

### 2. `issued_at` e `max_age` no `SessionCipher` (B2)

- **Objetivo:** o envelope do cookie ganha `"i"` (issued_at, em segundos
  inteiros).
  - `seal(data, issued_at:)` grava o valor recebido.
  - `unseal(token)` devolve `[data, issued_at]`, ou `nil`.
  - Um cookie antigo sem `"i"` devolve `issued_at` `nil`.
  - `SessionCipher.new(..., max_age: nil)`: com `max_age`, um
    `issued_at + max_age < now` dá `nil`.
  - O `"x"` (expires_at) continua como está.
  - `TooLarge` continua igual.
- **Arquivos:** `gems/boto-rb-security/lib/boto/security/session_cipher.rb`.
  Ajustar só os chamadores diretos que quebram (o `Sessions#load_session` e
  os testes), sem mudar o comportamento do plugin. O plugin muda na task 3.
- **Testes:** `gems/boto-rb-security/test/boto/security/session_cipher_test.rb`.
  - Ida e volta com `issued_at`.
  - Cookie sem `"i"`.
  - `max_age` vencido e dentro do prazo, com relógio injetado.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-security && bundle exec rake test`.

### 3. `:sessions` com inatividade, `max_age`, `verify:` e `issued_at(env)` (B2)

- **Objetivo:** mudar o plugin `:sessions`.
  - **Opções:** `configure(..., max_age: nil, verify: nil)`. `max_age` é um
    Integer positivo. `verify` é um objeto com `call(session, issued_at)`.
    Os dois são validados no boot com `ArgumentError`.
  - **`issued_at`:** quando a sessão passa de vazia para preenchida na
    resposta, vale `clock.now.to_i`. Fora isso, o do cookie lido. Um cookie
    sem `"i"` recebe o `now` e é regravado na mesma resposta.
  - **Validade e revogação:** `max_age` vencido dá sessão vazia, e a
    resposta apaga o cookie. Com `verify` e sessão não vazia, chamar antes
    do app; `false` ou `nil` limpa a sessão.
  - **Inatividade:** com `expire_after`, regravar o cookie (mesmo sem
    mudança na sessão) quando já passou metade do prazo desde a última
    gravação. A data da gravação é `expires_at - expire_after`.
  - **`Boto::Plugins::Sessions.issued_at(env)`:** devolve o issued_at do
    request, guardado num env `"boto.session.issued_at"`.
- **Arquivos:**
  - `gems/boto-rb-security/lib/boto/plugins/sessions.rb`. Se passar de ~250
    linhas, extrair a regra de validade para
    `plugins/sessions/lifetime.rb`.
- **Testes:** `gems/boto-rb-security/test/boto/plugins/sessions_test.rb` (ou
  `sessions/lifetime_test.rb`), com `Rack::MockRequest` e relógio injetado,
  sem `sleep`:
  - regrava depois da metade e não antes;
  - a sessão parada vence;
  - `max_age` limpa e apaga o cookie;
  - `session.clear` seguido de preenchimento emite um `issued_at` novo (o
    caso do `sign_in`);
  - `verify` false limpa;
  - `verify` não roda sem sessão;
  - cookie antigo sem `"i"`;
  - `Sessions.issued_at(env)`;
  - opções inválidas recusadas.
- **Dependências:** 2.
- **Comando:** `cd gems/boto-rb-security && bundle exec rake test`.

### 4. Template `web` e aviso do `boto check` para a sessão (B2)

- **Objetivo:** o template e o `boto check` cobrem a validade da sessão.
  - **Template:** o `config/plugins.rb.erb` do template `web` passa a gerar
    `plugin.use :sessions, expire_after: 8 * 3600, max_age: 24 * 3600`, com
    um comentário de uma linha que cita o `verify:` para revogar.
  - **Aviso novo `sessions_lifetime`:** em produção, `:sessions` sem
    `expire_after` nem `max_age` avisa. A configuração de produção vem pela
    `Workspace::ProductionConfig`, como os outros avisos de plugin.
- **Arquivos:**
  - `gems/boto-rb-cli/templates/web/config/plugins.rb.erb`;
  - `gems/boto-rb-cli/lib/boto/cli/warnings/sessions_lifetime.rb` (novo, no
    molde de `warnings/memory_pub_sub.rb`);
  - `gems/boto-rb-cli/lib/boto/cli/commands/check.rb`.
- **Testes:**
  - `gems/boto-rb-cli/test/boto/cli/warnings/sessions_lifetime_test.rb`;
  - um caso no teste do `boto check` que já cobre os avisos de plugin;
  - o teste do `boto add web` que confere o `plugins.rb` gerado.
- **Dependências:** 3.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 5. Timeout de IO no servidor (B3)

- **Objetivo:** o servidor corta clientes parados.
  - **Servidor:** `Boto::CLI::Server.new(..., io_timeout: DEFAULT_IO_TIMEOUT)`
    (30), passado como `timeout:` ao `Async::HTTP::Endpoint.parse`.
  - **CLI:** `--io-timeout N` (Float, positivo) e `BOTO_IO_TIMEOUT` no `boto
    run` e no `boto deploy`. A flag vence a variável.
  - **SSE:** o boot recusa (`Boto::CLI::Error`) um app cujo
    `streams heartbeat` é maior ou igual ao timeout, com mensagem que cita
    os dois valores.
- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/server.rb`;
  - `gems/boto-rb-cli/lib/boto/cli/commands/run.rb`;
  - `gems/boto-rb-cli/lib/boto/cli/commands/deploy.rb`.
  - A leitura do heartbeat sai de `App#streams` ou da
    `Configuration::Streams`: ler o código.
- **Testes:**
  - `server_test.rb` com o servidor real numa porta livre e `io_timeout: 1`:
    - um socket que manda meio header e para é fechado;
    - um keep-alive ocioso é fechado;
    - um endpoint de SSE com heartbeat de 0,5 s segue aberto depois de 1,5 s.
  - Testes de opção do `run` e do `deploy`: flag, env, inválido.
  - Recusa do heartbeat.
  - O `sleep` curto é aceito em teste de concorrência (até ~2 s aqui, com
    comentário).
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 6. `app.trusted_proxies` e `App#client_ip` (B4, core)

- **Objetivo:** uma regra de IP do cliente para o projeto inteiro.
  - **Configuração:** `Boto::Configuration#trusted_proxies(list)` (Array de
    String CIDR ou `IPAddr`, validado). Sem chamada, vale
    `Boto::ClientIp::PRIVATE_NETWORKS`. A leitura é por um reader público
    (`client_ip_rule` ou o nome que o código já usa), que devolve o
    `Boto::ClientIp` montado uma vez.
  - **App:** `App#client_ip` devolve a regra do `:rate_limit` quando ele foi
    configurado com `trusted_proxies:` explícito. Senão, a da configuração.
    Substitui o `stream_client_ip` privado de `http/app.rb`.
- **Arquivos:**
  - `gems/boto-rb/lib/boto/configuration.rb`;
  - `gems/boto-rb/lib/boto/http/app.rb`;
  - onde o builder passa a configuração ao `App`: ler o código.
- **Testes:**
  - `gems/boto-rb/test/boto/configuration_test.rb`: padrão, lista válida,
    lista inválida;
  - um teste do `App#client_ip`: com e sem a regra do rate limit.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 7. Consumidores da regra do app (B4)

- **Objetivo:** todo consumidor de IP usa a regra do app.
  - **`:rate_limit`:** sem `trusted_proxies:`, usa a regra da configuração
    do projeto (o plugin lê a configuração pela mesma via de `env`). O
    `client_ip` público só devolve uma regra própria quando a opção foi dada
    (para o `App#client_ip` da task 6 saber se ela é explícita).
  - **`:telemetry`:** a recusa do RUM usa a mesma regra
    (`plugins/telemetry.rb:160`).
  - **`LoginThrottle` do `Basic`:** também usa essa regra quando há
    configuração.
- **Arquivos:**
  - `gems/boto-rb-security/lib/boto/plugins/rate_limit.rb`;
  - `gems/boto-rb-security/lib/boto/authentication/basic.rb`;
  - `gems/boto-rb-telemetry/lib/boto/plugins/telemetry.rb`.
- **Testes:**
  - o padrão do rate limit confia nas redes privadas;
  - `app.trusted_proxies` chega ao rate limit, à telemetria e ao basic;
  - o `trusted_proxies:` do plugin vence.
- **Dependências:** 6.
- **Comando:**
  `for g in boto-rb-security boto-rb-telemetry; do (cd gems/$g && bundle exec rake test); done`.

### 8. Processos pela cota do cgroup (B5)

- **Objetivo:** o `auto` respeita a cota de CPU do container.
  - **Leitura:**
    `Boto::CLI::Server::CgroupQuota.cpus(root: "/sys/fs/cgroup")` devolve a
    cota arredondada para cima, ou `nil` sem cota.
    - No v2, lê `cpu.max` (`"max 100000"` dá `nil`; `"200000 100000"`
      dá 2).
    - No v1, lê `cpu/cpu.cfs_quota_us` e `cpu/cpu.cfs_period_us` (quota `-1`
      dá `nil`).
    - Arquivo ausente ou ilegível dá `nil`.
  - **Contagem:** `ProcessCount.resolve` usa no `auto`
    `[nprocessors, quota].compact.min`, nunca abaixo de 1.
  - **Saída:** o `deploy`/`run` imprime a contagem e a origem
    (`N processes (cgroup quota)` ou `(cpus)`), se já imprime algo sobre
    processos; senão, uma linha nova.
- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/server/cgroup_quota.rb` (novo);
  - `gems/boto-rb-cli/lib/boto/cli/server/process_count.rb`.
- **Testes:** `cgroup_quota_test.rb` com pastas temporárias:
  - v2 com cota;
  - v2 sem cota;
  - v1;
  - v1 com `-1`;
  - sem arquivos;
  - cota maior que os núcleos.

  E `process_count_test.rb` com a cota injetada.
- **Dependências:** 5 (mexe no `run.rb`/`deploy.rb`).
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 9. Segredo JWT mínimo e teto do scrypt (M3, M8)

- **Objetivo:**
  - **`:jwt`:** com algoritmo `HS256`/`HS384`/`HS512`, o segredo carregado
    precisa ter pelo menos 32/48/64 bytes. Senão, `ArgumentError` com o
    tamanho exigido, nunca com o valor. A conferência é no `load!`, onde o
    segredo é resolvido, e vale para lambda e literal. Com vários
    algoritmos HS, vale o maior exigido.
  - **Scrypt:** `Boto::Security::Password::MAX_MEMORY_BYTES` passa a 256 MiB.
    O `DEFAULT_COST` não muda.
- **Arquivos:**
  - `gems/boto-rb-security/lib/boto/authentication/jwt.rb`;
  - `gems/boto-rb-security/lib/boto/security/password.rb`.
- **Testes:**
  - segredo de 31 bytes recusado e de 32 aceito, em HS256;
  - HS512 exige 64;
  - um hash com N=2^17, r=8 é aceito no `verify`.
  - Corrigir os testes e fixtures de todas as gems que usam segredo curto
    (`grep -rn "secret:" gems/*/test`): trocar por um segredo de 32+ bytes.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-security && bundle exec rake test`, depois
  `bundle exec rake test` na raiz para pegar outras gems.

### 10. Avisos do `boto check`: rate limit em memória, `:signature` e `:jwt` (M1, M2, M3)

- **Objetivo:** três avisos novos, cada um num arquivo de `warnings/`, no
  molde de `memory_pub_sub.rb`. Todos leem a configuração de produção pela
  `Workspace::ProductionConfig`.
  - **`memory_rate_limit`:** `:rate_limit` sem `store:` (ou com o
    `MemoryStore`) em produção.
  - **`signature_tolerance`:** endpoint com `authenticate :signature` sem
    `tolerance:`, ou estratégia nomeada `:signature` sem ela.
  - **`jwt_claims`:** `:auth` com `:jwt` (estratégia principal ou nomeada)
    sem `issuer:` ou sem `audience:`.
- **Arquivos:**
  - `gems/boto-rb-cli/lib/boto/cli/warnings/memory_rate_limit.rb`;
  - `gems/boto-rb-cli/lib/boto/cli/warnings/signature_tolerance.rb`;
  - `gems/boto-rb-cli/lib/boto/cli/warnings/jwt_claims.rb`;
  - `gems/boto-rb-cli/lib/boto/cli/commands/check.rb`.
- **Testes:** um teste por aviso em `test/boto/cli/warnings/`, mais um caso
  de integração no teste do `check`.
- **Dependências:** 4, que também mexe no `check.rb`. Roda depois dela.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 11. Revogação do refresh token no `sign_out` (M5)

- **Objetivo:** `oidc.sign_out(provider:)` revoga o refresh token antes de
  limpar a sessão.
  - Só quando o login guardado tem `tokens.refresh_token` e o discovery
    anuncia `revocation_endpoint`.
  - A chamada é um `POST` com `token` e `token_type_hint=refresh_token`, com
    a autenticação do cliente que o token request já usa, pelo
    `Boto::OAuth2::HttpClient`.
  - Qualquer erro (HTTP, timeout, status não 200) é logado sem o token e
    não impede o logout.
- **Arquivos:**
  - `gems/boto-rb-oidc/lib/boto/oidc/revocation.rb` (novo);
  - `gems/boto-rb-oidc/lib/boto/oidc/session.rb`;
  - `gems/boto-rb-oidc/lib/boto/oidc/testing/fake_provider.rb`: anunciar o
    `revocation_endpoint` e registrar os tokens revogados.
- **Testes:**
  - com o `FakeProvider`: o token é revogado no `sign_out`;
  - sem `keep_tokens`, nada é chamado;
  - um provedor que responde 500 não impede o logout e não loga o token;
  - sem `revocation_endpoint`, nada é chamado.
  - Um caso no `test/integration/keycloak_test.rb`, que só roda com
    `BOTO_TEST_KEYCLOAK_URL`.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-oidc && bundle exec rake test`.

### 12. `/health/ready` com cache e parada dos checks (M6)

- **Objetivo:**
  - **Cache:** `:health` ganha `cache:` (segundos, Float >= 0, padrão 1).
    Dentro do prazo, o resultado dos checks é reaproveitado, e um só
    request roda os checks de cada vez (os outros esperam ou leem o
    anterior).
  - **Parada:** sob fiber scheduler, as fibers de checks que passaram do
    prazo são paradas (`Async::Task#stop`, ou `Fiber#raise` se for o
    mecanismo do código) antes de responder.
  - O relógio entra pelo `clock:` que o plugin já usa (o `now`), ou um novo
    injetável.
- **Arquivos:** `gems/boto-rb/lib/boto/plugins/health.rb`.
- **Testes:**
  - duas chamadas no prazo rodam o check uma vez;
  - depois do prazo, roda de novo;
  - `cache: 0` sempre roda;
  - sob `Sync`, um check que dorme além do timeout tem a fiber parada (o
    `ensure` dele roda).
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 13. Pool descarta conexão com transação aberta (M9)

- **Objetivo:** o pool nunca devolve uma conexão no meio de uma transação.
  - Os adaptadores ganham `idle_transaction?`: no PostgreSQL,
    `@connection.transaction_status == PG::PQTRANS_IDLE`; no SQLite,
    `!@db.transaction_active?` ou o equivalente da gem.
  - O `checkin` do pool descarta a conexão quando ela não está ociosa.
- **Arquivos:**
  - `gems/boto-rb-data/lib/boto/orm/pool/connections.rb`;
  - `gems/boto-rb-data/lib/boto/orm/adapters/postgres.rb`;
  - `gems/boto-rb-data/lib/boto/orm/adapters/sqlite.rb`.
- **Testes:**
  - no SQLite, um adaptador com `BEGIN` aberto devolvido ao pool é
    descartado (`stats` e um `checkout` novo);
  - no PostgreSQL, o mesmo caso só com `BOTO_TEST_POSTGRES_URL`.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-data && bundle exec rake test`.

### 14. Query acima do limite responde 400

- **Objetivo:** o `query_hash` de `request_input.rb` responde 400 com
  `"invalid query string"` quando o Rack levanta
  `Rack::QueryParser::QueryLimitError`, `ParamsTooDeepError` ou
  `InvalidParameterError`.
  - O erro é `Boto::Error::BadRequest`, ou o que o `FormBody` usa.
  - O caminho comum não aloca nada a mais.
- **Arquivos:** `gems/boto-rb/lib/boto/http/app/request_input.rb`.
- **Testes:** `Rack::MockRequest` com 5000 parâmetros, encoding inválido e
  query acima do tamanho dão 400 em JSON. Parâmetro profundo não se aplica:
  o Boto lê a query sem aninhamento (`parse_query`), e `a[b][c]` é uma chave.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 15. Filtro de URL perigosa na `boto-rb-web`

- **Objetivo:** fechar os atributos que a CSP não cobre sozinha.
  - **Atributos:** `href`, `src`, `action`, `formaction`, `poster` e
    `xlink:href`, no Ruby (`URL_ATTRIBUTES` de `web/html.rb`) e no runtime
    (`template/html.js`).
  - **Esquemas:** recusar `javascript:`, `vbscript:` e `data:` (com
    espaços, controles e maiúsculas, como o filtro atual). `data:image/` só
    fica permitido em `src`.
  - O tamanho do runtime continua dentro dos 17 KB (`scripts/size.js`).
- **Arquivos:**
  - `gems/boto-rb-web/lib/boto/web/html.rb`;
  - `gems/boto-rb-web/assets/boto-web/template/html.js`.
- **Testes:** casos nos testes Ruby e JS do filtro, para cada atributo e
  esquema.
- **Dependências:** nenhuma. Mas roda sozinha (grupo E) por causa do
  orçamento do runtime.
- **Comando:**
  `cd gems/boto-rb-web && bundle exec rake test && npm test && node scripts/size.js`.

## Fechamento

- Suíte completa com YJIT ligado e desligado.
- Benchmark `hello` (B3, B4) e `db_auth` antes e depois.
- CHANGELOG (Fixed, Changed com o segredo JWT curto destacado, Added).
- Site nas duas línguas:
  - `site/guide/deployment.md`: o que o ingress precisa fazer;
  - `reference/plugins.md`: `:sessions`, `:rate_limit`, `:health`, `:jwt`;
  - `reference/cli.md`: `--io-timeout` e `auto`;
  - `configuration.md`: `app.trusted_proxies`;
  - `environment.md`: `BOTO_IO_TIMEOUT`.
- O `CLAUDE.md` deixa de citar `force_ssl`.
- A auditoria ganha uma nota com o que foi corrigido.
- `sync-claude-context`.
