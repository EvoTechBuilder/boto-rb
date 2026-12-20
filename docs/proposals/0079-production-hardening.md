# 0079: Endurecimento para produção (correções da auditoria de 2026-12-20)

Status: aprovada (2026-12-20). Plano: [2026-12-20-production-hardening](../plans/2026-12-20-production-hardening.md). Origem: [auditoria de prontidão para produção](../audits/2026-12-20-production-readiness.md).
Emenda a 0039 (peças de autenticação), a 0031 (deploy) e a 0073 (OIDC).

## Problema

A auditoria de um projeto HTTP mínimo não achou execução remota, injeção nem
vazamento de memória. Mas cinco problemas impedem uma aplicação crítica com a
configuração padrão (B1 a B5), e alguns médios custam pouco para corrigir:

1. **B1:** o `MemoryStore` do `:rate_limit` indexa as janelas só por
   `floor(now / period)` e apaga as de índice menor a cada incremento. Com
   dois períodos no mesmo processo (o global e o de um endpoint), um apaga o
   outro. O `rate_limit limit: 5, period: 3600` de um login conta sempre 1
   quando há outro tráfego.
2. **B2:** o `:sessions` não tem validade por padrão (`expire_after: nil`).
   O `expire_after` que existe conta da última escrita, não da última visita.
   Não há como recusar um cookie copiado antes do logout: a sessão vive só no
   cookie.
3. **B3:** o servidor abre o endpoint sem `timeout:`. Um cliente que para de
   mandar bytes, ou um keep-alive ocioso, segura a conexão para sempre.
4. **B4:** o `:rate_limit` usa `trusted_proxies: []`. O SSE, o `:telemetry`
   e o throttle do `Basic` usam as redes privadas. Atrás de um ingress, o
   rate limit põe todos os clientes num balde só.
5. **B5:** `--processes auto` conta os núcleos do nó (`Etc.nprocessors`), não
   a cota de CPU do container.

## API pública

### B1: o rate limit em memória separa os períodos

Nada muda para o usuário. O mesmo `config/plugins.rb` passa a valer como
está escrito:

```ruby
plugin.use :rate_limit, limit: 300, period: 60

class Painel::Sessions::Create < Boto::Endpoint
  post "/login"
  rate_limit limit: 5, period: 3600, key: ->(env, body:) { body.email }
end
```

As janelas ficam indexadas por `[period, window]`, e o incremento descarta só
as janelas vencidas do mesmo período. O `max_keys` (100 mil) passa a valer
para o store inteiro, não por janela.

### B2: a sessão tem validade, idade máxima e revogação

```ruby
# apps/painel/config/plugins.rb
plugin.use :sessions,
           expire_after: 2 * 3600,      # 2 h sem visita: a sessão vence
           max_age: 12 * 3600,          # 12 h desde o login, com ou sem visita
           verify: ->(session, issued_at) {
             subject = session.dig("boto.oidc", "subject")
             subject.nil? || Painel::Logins.valid_after(subject) <= issued_at
           }
```

- **`expire_after:`** passa a ser **inatividade**. O cookie é regravado
  quando passou metade do prazo, mesmo sem mudança na sessão. O custo é uma
  cifragem a cada `expire_after / 2` por usuário, não por request. Uma sessão
  sem visita no prazo vence.
- **`max_age:`** (novo) é a idade máxima desde que a sessão foi emitida. O
  plugin grava `issued_at` no envelope do cookie, ao lado do `x`, quando a
  sessão passa de vazia para preenchida. Como o `sign_in` do OAuth2/OIDC
  limpa a sessão antes de gravar, ele também emite uma sessão nova. Uma
  sessão mais velha que `max_age` chega vazia ao app, e a resposta apaga o
  cookie.
- **`verify:`** (novo) é um callable `(session, issued_at) -> true/false`,
  chamado uma vez por request com a sessão não vazia, antes do app. `false`
  limpa a sessão. É a porta da revogação: "sair de todos os dispositivos" e
  "usuário bloqueado" gravam um `valid_after` no banco do app, e as sessões
  emitidas antes dele deixam de valer. O Boto não guarda sessões no servidor.
- **`Boto::Plugins::Sessions.issued_at(env)`** devolve o `issued_at` da
  sessão do request (ou `nil`). Assim o endpoint de "sair de todos" grava o
  `valid_after` sem conhecer o formato do cookie.
- **Template `web`:** `plugin.use :sessions, expire_after: 8 * 3600, max_age: 24 * 3600`,
  com um comentário que cita o `verify:`.
- **`boto check`:** avisa sobre `:sessions` sem `expire_after` nem `max_age`
  em produção.

### B3: o servidor tem timeout de IO

```sh
boto deploy --io-timeout 30
BOTO_IO_TIMEOUT=30 boto deploy
```

- O `Async::HTTP::Endpoint` do `Boto::CLI::Server` passa a ter `timeout:`,
  que vale para cada leitura e escrita do socket. Um cliente que fica 30 s
  sem mandar um byte (headers, corpo ou um keep-alive ocioso) perde a
  conexão. O padrão é 30 s, no `boto run` e no `boto deploy`.
- **O SSE não vence por isso:** o heartbeat (15 s) é uma escrita, e o
  servidor não lê do socket enquanto o stream está aberto. Um
  `heartbeat` maior que o timeout é recusado no boot.
- **O que continua com o ingress:** um cliente que manda um byte a cada 29 s
  (slowloris que "pinga") não é cortado. Um prazo total para os headers
  exigiria mudar a `protocol-http1`. Também ficam no ingress o limite de
  conexões e de quantidade de headers. A documentação de deploy diz isso
  com todas as letras.

### B4: uma regra de IP do cliente para o projeto

```ruby
# apps/painel/config/app.rb
Boto.configure do |app|
  app.trusted_proxies Boto::ClientIp::PRIVATE_NETWORKS + %w[100.64.0.0/10]
end
```

- **`app.trusted_proxies`** (novo, padrão `Boto::ClientIp::PRIVATE_NETWORKS`)
  monta o `App#client_ip`, que o `:rate_limit`, o SSE, o `:telemetry` e o
  throttle do `Basic` passam a usar. Hoje cada um tem o seu.
- O `trusted_proxies:` do `:rate_limit` continua aceito e vence o do app.
- O padrão do rate limit muda de `[]` para as redes privadas. Um cliente da
  internet tem `REMOTE_ADDR` público, que não é proxy confiável, então não
  falsifica o `X-Forwarded-For`. Só quem já está na rede privada poderia, e
  o SSE já confia nela hoje.

### B5: processos pela cota do container

`--processes auto` (o padrão do deploy) passa a ser o menor entre
`Etc.nprocessors` e o teto da cota do cgroup:
- `cpu.max` no v2, com `max` querendo dizer sem cota;
- `cpu.cfs_quota_us` / `cpu.cfs_period_us` no v1.

O resultado é arredondado para cima e nunca fica abaixo de 1. Fora de Linux,
ou sem os arquivos, nada muda. O `boto deploy` imprime a contagem e a
origem: `2 processes (cgroup quota)`.

### Médios e baixos que entram

| # | Mudança |
|---|---|
| M1 | `boto check` avisa sobre `:rate_limit` com o store em memória em produção, como já faz com o `:pubsub` em memória. |
| M2 | `boto check` avisa sobre `authenticate :signature` sem `tolerance:`. |
| M3 | `:jwt` com HS256/384/512 recusa no boot segredo com menos de 32/48/64 bytes, a mesma regra do `IdToken`. O `boto check` avisa sobre `:jwt` sem `issuer:` ou `audience:`. |
| M5 | `oidc.sign_out(provider:)` revoga o refresh token guardado (`keep_tokens`) no `revocation_endpoint` do discovery (RFC 7009), quando há um. Uma falha é logada e não impede o logout. |
| M6 | `/health/ready` guarda o resultado por 1 s (`cache:`, configurável; `0` desliga) e para as fibers dos checks que passaram do prazo. |
| M8 | O teto de memória do scrypt sobe de 64 MiB para 256 MiB, para permitir N=2^17 (OWASP). O custo padrão não muda; o guia mostra como subir. |
| M9 | O pool do PostgreSQL descarta, no checkin, a conexão que não está em `PQTRANS_IDLE`. |
| baixo | O filtro de `javascript:` da `boto-rb-web` passa a cobrir também `action`, `formaction`, `poster` e `xlink:href`, e a barrar `vbscript:` e `data:` nesses atributos, no Ruby e no JS. |
| baixo | Query string acima dos limites do Rack responde 400, como o formulário (hoje dá 500). |
| doc | O `CLAUDE.md` deixa de citar um `force_ssl` que não existe: o redirect para https fica no ingress. |

## Estrutura

- **`boto-rb-security`:**
  - `plugins/rate_limit/memory_store.rb`: janelas por período.
  - `plugins/sessions.rb` e `security/session_cipher.rb`: `issued_at` no
    envelope, `max_age`, `verify` e regravação por inatividade.
  - `plugins/rate_limit.rb`: `client_ip` do app quando não há
    `trusted_proxies:`.
  - `authentication/jwt.rb`: tamanho mínimo do segredo.
  - `security/password.rb`: teto de memória.
- **`boto-rb` (core):**
  - `configuration.rb` (`trusted_proxies`) e `App#client_ip`, que substitui
    o `stream_client_ip`.
  - `plugins/health.rb`: cache e parada das fibers.
  - `http/app/request_input.rb`: 400 na query.
- **`boto-rb-cli`:**
  - `server.rb`: `timeout:` no endpoint.
  - `commands/run.rb` e `commands/deploy.rb`: `--io-timeout`.
  - `server/process_count.rb`: `CgroupQuota`, com os caminhos injetáveis.
  - `warnings/`: `sessions_lifetime.rb`, `memory_rate_limit.rb`,
    `signature_tolerance.rb` e `jwt_claims.rb`.
  - Templates do `web`: `config/plugins.rb.erb`.
- **`boto-rb-data`:** `orm/pool/connections.rb` (`keep?`) e o `alive?`/estado
  de transação do adaptador PostgreSQL.
- **`boto-rb-oidc`:** `oidc/session.rb` e um `oidc/revocation.rb`.
- **`boto-rb-web`:** `web/html.rb` e `assets/boto-web/template/html.js`.
- **`boto-rb-telemetry`:** o limite do RUM pelo `App#client_ip`.
- **Site:**
  - guia de deploy, com o que o ingress precisa fazer;
  - referência dos plugins (`:sessions`, `:rate_limit`, `:health`, `:jwt`);
  - referência do CLI (`--io-timeout`, `auto`) e `configuration.md`
    (`app.trusted_proxies`);
  - nas duas línguas.

## Fase do roadmap

3.x (minor depois da 3.0.1): correções de segurança e padrões de produção,
antes do beta num serviço real da Evo.

## Performance

- **Boot:** o `App#client_ip` é montado uma vez. O cgroup é lido uma vez no
  `deploy`.
- **Por request:**
  - `MemoryStore`: um `Array` de chave `[period, window]` por incremento. É
    pré-montado por período e reaproveitado enquanto a janela não muda, então
    sem alocação a mais no caminho comum. Teste de alocação no store.
  - `:sessions`:
    - sem sessão, nada muda;
    - com sessão, a comparação de `issued_at` e `max_age` são dois inteiros;
    - a regravação por inatividade cifra no máximo uma vez a cada
      `expire_after / 2`;
    - o `verify:` é do usuário (uma consulta ao banco, se ele quiser).
  - Timeout de IO: um timer por operação de socket, que o `io-endpoint` já
    sabe fazer. O benchmark `hello` mede antes e depois, com teto de 2% em
    req/s e zero alocação a mais.
  - `/health/ready` com cache: menos trabalho por chamada.

## Segurança

- O B1 fecha o brute force no login com o store em memória.
- O B2 dá validade e revogação às sessões. O padrão do plugin continua `nil`,
  pela compatibilidade. O template novo e o aviso do `boto check` cobrem os
  projetos novos e os antigos.
- O B3 corta clientes parados. O slowloris que pinga continua exigindo o
  ingress, e a documentação diz isso.
- O B4 confia nas redes privadas por padrão. Um atacante dentro da rede
  privada poderia escolher o IP do rate limit. Isso já vale hoje para SSE,
  telemetria e `Basic`. Quem quer mais restrito põe os CIDRs exatos em
  `app.trusted_proxies`.
- O M3 recusa segredo JWT curto no boot. Isso pode parar um app que sobe hoje
  com um segredo fraco: é a intenção, com a mensagem dizendo o tamanho exigido.

## Compatibilidade

Minor (3.1.0), com estas entradas no CHANGELOG:

- **Fixed:**
  - B1, janelas por período;
  - M9, conexão com transação aberta;
  - query acima do limite responde 400;
  - filtro de URL da `boto-rb-web`.
- **Changed:**
  - `expire_after` passa a contar da última visita, não da última escrita.
    Uma sessão ativa dura mais, e uma parada vence igual.
  - `:rate_limit` sem `trusted_proxies:` confia nas redes privadas, como o
    resto.
  - `--processes auto` respeita a cota do cgroup.
  - Timeout de IO de 30 s no servidor.
  - `:jwt` recusa segredo HS curto. É breaking para quem usa segredo fraco,
    o que é proposital e fica destacado.
  - Teto do scrypt maior.
- **Added:**
  - `max_age:`, `verify:` e `Sessions.issued_at`;
  - `app.trusted_proxies`;
  - `--io-timeout`/`BOTO_IO_TIMEOUT`;
  - revogação no `sign_out`;
  - cache do `/health/ready`;
  - avisos do `boto check`.
- **Cookie:** um cookie sem `issued_at` (gravado antes da mudança) é aceito.
  O `issued_at` passa a ser o momento em que ele é lido pela primeira vez, e
  o cookie é regravado na mesma resposta. Com `max_age`, isso dá a essas
  sessões um prazo cheio a partir da atualização, e só uma vez.

## Testes planejados

- **B1:** períodos intercalados contam cada um o seu, com o teste da
  auditoria como regressão. `max_keys` no store inteiro. Alocação do
  incremento igual à de hoje.
- **B2:**
  - `expire_after` regrava depois da metade e não antes;
  - sessão parada vence;
  - `max_age` limpa a sessão velha, e o `sign_in` emite uma nova;
  - `verify: false` limpa;
  - `verify:` não roda sem sessão;
  - cookie antigo sem `issued_at`;
  - `Sessions.issued_at`;
  - com relógio injetado, sem `sleep`.
- **B3:**
  - teste com o `Boto::CLI::Server` real em porta livre: um socket que manda
    meio header e para é fechado em `--io-timeout 1`;
  - um keep-alive ocioso também;
  - um SSE com heartbeat de 0,5 s sobrevive;
  - recusa de `heartbeat` maior que o timeout.
- **B4:** `app.trusted_proxies` chega ao `:rate_limit`, ao SSE e ao
  `:telemetry`; o `trusted_proxies:` do plugin vence; o padrão confia nas
  redes privadas.
- **B5:**
  - `cpu.max` com `200000 100000` dá 2;
  - `max 100000` dá o número de núcleos;
  - v1 com quota `-1` também;
  - cota maior que os núcleos fica nos núcleos;
  - sem os arquivos, nada muda;
  - caminhos injetados.
- **Médios:**
  - um teste por aviso do `boto check`;
  - segredo JWT curto recusado e o de 32 bytes aceito;
  - revogação com o `FakeProvider` (chamada feita, falha tolerada) e no
    Keycloak da CI;
  - cache e parada das fibers do `/ready`;
  - pool com transação aberta descartada (PostgreSQL da CI);
  - filtro de URL nos dois runtimes;
  - query com 5000 parâmetros responde 400.
- Benchmark `hello` antes e depois (B3, B4).

## Alternativas descartadas

- **Store de sessão no servidor para revogar:** muda o modelo do `:sessions`
  e exige Redis ou banco em todo projeto; o `verify:` dá a revogação a quem
  precisa.
- **`expire_after` com padrão de 24 h no plugin:** quebraria projetos que
  contam com a sessão sem prazo; o template e o aviso resolvem os novos.
- **Timeout por request (cancelar o `call` depois de N s):** interromper um
  endpoint no meio de uma transação ou de um efeito externo é pior que o
  request lento; fica para o ingress e para o `timeout:` do `concurrently`.
- **Prazo total para os headers no próprio servidor:** exige mudar a
  `protocol-http1` ou trocar o parser; o ingress já faz isso melhor.
- **Limite de conexões no servidor:** o ingress conhece os clientes e os IPs
  reais; no processo seria um número fixo sem contexto.
- **Reciclagem de worker por memória (M7):** a auditoria não achou vazamento;
  o limite de memória do container já reinicia o processo.
- **Sessão acima de 4096 bytes (M4):** tratar exige decidir o que cortar da
  sessão; fica documentado (sem `keep_tokens` com tokens grandes) e para uma
  proposta própria se aparecer num caso real.
