# Auditoria de prontidão para produção (2026-12-20)

Escopo: um projeto HTTP mínimo (`webapi` ou `web`) da 3.0.1 mais os commits da
0078, com `boto-rb`, `boto-rb-security`, `boto-rb-data`, `boto-rb-web`,
`boto-rb-storage` e `boto-rb-oidc`/`boto-rb-oauth2`, servido pelo `boto deploy`
(Falcon, processos por fork) atrás de um ingress com TLS. Workers e
microservices ficam de fora.

Método:
- Leitura do código em quatro frentes: execução remota e injeção, limites HTTP
  e padrões de produção, memória e recursos, autenticação e criptografia.
- Provas com scripts sobre o `Boto::App` real.
- `bundle-audit` nos lockfiles.
- O serviço `sales` do exemplo `store` subiu em produção (`boto deploy`, 2
  processos, SQLite) e recebeu entrada hostil, slowloris e 4 minutos de carga
  com o `wrk`.
- Os scripts estão no scratchpad da sessão; os achados marcados
  **confirmado** foram reproduzidos.

## Correções

A [proposta 0079](../proposals/0079-production-hardening.md) corrigiu no
framework:
- os bloqueadores B1 a B5;
- os médios M1, M2 (aviso no `boto check`), M3, M5, M6, M8 e M9;
- o filtro de URL da `boto-rb-web` e o 400 da query.

Ficaram de fora, com o motivo na proposta:
- M4 (sessão acima de 4096 bytes);
- M7 (reciclagem de worker);
- a proteção contra replay do `:signature`, que continua a cargo da
  idempotência do app.

O que depende do ingress (B3) continua valendo.

## Veredito

Não há caminho de execução remota, desserialização insegura, SQL injection,
path traversal nem SSRF, e a memória fica estável sob carga. Com a
configuração padrão, porém, o Boto **ainda não está pronto** para uma
aplicação crítica. Há um bug que anula o rate limit do login (B1), a sessão
não expira (B2) e o servidor não tem timeouts (B3). Para B2 a B5, a
configuração e o ingress bastam. O B1 exige uma correção no framework, ou o
store Redis.

## Bloqueadores

| # | Achado | Situação | O que fazer |
|---|---|---|---|
| B1 | **O `MemoryStore` do `:rate_limit` mistura janelas de períodos diferentes.** `@windows` é indexado só por `floor(now / period)`, e cada incremento apaga as janelas de índice menor (`gems/boto-rb-security/lib/boto/plugins/rate_limit/memory_store.rb:23-48`). Com um limite global de 60 s, um `rate_limit limit: 5, period: 3600` no login conta `[1, 1, 1, ...]` e nunca bloqueia: brute force livre. O limite global também é zerado por um endpoint com período menor. | confirmado | Framework: indexar por `[period, window]` e só descartar janelas do mesmo período, com teste de regressão. Até lá: `store:` do `Boto::Redis` (o Redis põe o período na chave). |
| B2 | **A sessão não expira e o logout não revoga.** O `expire_after` padrão é `nil` (`plugins/sessions.rb:36`), e o template `web` e o guia usam `plugin.use :sessions` sem opções. O cookie leva só o que foi selado, então um cookie copiado vale para sempre, inclusive depois do logout (`sign_out` só limpa o cookie daquele navegador). A única revogação é trocar a `BOTO_SECRET_KEY`, que derruba todos. | confirmado (cookie aberto 10 anos depois) | Configuração: `plugin.use :sessions, expire_after: 8 * 3600` (conta da última escrita). Framework: `expire_after` no template, idade máxima do login (`signed_in_at`) e uma forma de revogar (versão por usuário ou store no servidor). |
| B3 | **O servidor não tem timeouts.** `Async::HTTP::Endpoint.parse` sem `timeout:` (`gems/boto-rb-cli/lib/boto/cli/server.rb:79`): sem prazo para headers, corpo, keep-alive ocioso nem request lento, e sem limite de conexões. A `protocol-http1` limita cada linha a 8 KiB, mas não a quantidade de headers. No servidor real, 575 conexões slowloris ficaram abertas por mais de 90 s, até a 576ª ser recusada; requests normais seguiram respondendo em ~5 ms. | confirmado | Ingress obrigatório na frente, com timeout de header, corpo, keep-alive e resposta, limite de headers e de conexões por IP. Framework: `timeout:` configurável no endpoint e um prazo por request. |
| B4 | **`:rate_limit` atrás do ingress vira um balde só.** `trusted_proxies: []` por padrão (`plugins/rate_limit.rb:68`): o `REMOTE_ADDR` é sempre o ingress, então todos os clientes dividem os 300/min. No teste de carga, quase todas as respostas foram 429. O mesmo vale para o `max_per_client` do SSE. | confirmado | Configuração: `trusted_proxies:` com o CIDR do ingress (ou `Boto::ClientIp::PRIVATE_NETWORKS`), e o ingress mandando `X-Forwarded-For`. O `ClientIp` pega o hop mais à direita não confiável, então o cliente não falsifica. |
| B5 | **`--processes auto` ignora a cota de CPU do container.** A contagem vem de `Etc.nprocessors` (`server/process_count.rb:16`), que não lê o `cpu.max` do cgroup: um pod com 1 CPU num nó de 32 núcleos faz 32 forks, com risco de OOM e de esgotar o pool do banco. | confirmado por leitura | Configuração: `BOTO_PROCESSES` explícito. Framework: ler `/sys/fs/cgroup/cpu.max`. |

## Médios

| # | Achado | Situação | O que fazer |
|---|---|---|---|
| M1 | Com vários processos, o `:rate_limit` em memória vale N × o limite, e o `boto check` não avisa. | confirmado | Store Redis em produção. |
| M2 | Webhook `:signature` sem proteção contra replay: `tolerance: nil` por padrão, e mesmo com ela não há cache de id (`authentication/signature.rb:38,106-112`). | confirmado | `tolerance:` e idempotência pelo id do evento. |
| M3 | `:jwt` aceita segredo HS curto (`"dev"`) e não exige `issuer`/`audience` (`authentication/jwt.rb`): dois serviços com o mesmo segredo aceitam os tokens um do outro. `none` e a confusão HS/RS são barrados. | confirmado | Segredo de 32+ bytes, `issuer:` e `audience:`. Framework: mínimo como o do `IdToken` e aviso no `boto check`. |
| M4 | Sessão acima de 4096 bytes levanta `TooLarge` no seal, depois do `app.call`: 500 com os efeitos do endpoint já feitos (`security/session_cipher.rb:33-35`). Provável com `keep_tokens` e tokens grandes (Entra ID). | confirmado por leitura | Não usar `keep_tokens` com tokens grandes. Framework: conferir no `sign_in`. |
| M5 | `sign_out` não revoga o refresh token no provedor (RFC 7009); com `keep_tokens` e B2, um cookie roubado segue renovando. | confirmado | Framework: revogar quando houver `revocation_endpoint`. |
| M6 | `/health/ready` é público e cada chamada roda os checks; a fiber de um check que passou do prazo segue viva (`plugins/health.rb:91-97`). Com o banco lento, as fibers se acumulam. | suspeita (leitura) | Deixar o `/ready` só na rede interna. Framework: cancelar no prazo e guardar o resultado por 1 a 2 s. |
| M7 | Sem reciclagem de worker por requests ou memória: um vazamento do app só se resolve com o restart do orquestrador. | confirmado por leitura | Limite de memória no container. |
| M8 | Scrypt com N=2^15, abaixo do OWASP (2^17), e o teto de 64 MiB impede subir. O `verify` leva ~95 ms de CPU no reactor e bloqueia as fibers do processo. Um login próprio sem `rate_limit` vira vetor de DoS. | confirmado | `rate_limit` em todo endpoint de login (depois do B1). Framework: subir o teto. |
| M9 | Uma conexão do PostgreSQL pode voltar ao pool com transação aberta se o `ROLLBACK` for interrompido; o `alive?` não olha o `transaction_status`. | suspeita | Framework: descartar no checkin se não estiver `PQTRANS_IDLE`. |

## Baixos e informativos

- O filtro de `javascript:` só olha `href` e `src`, então `formaction` e
  `action` deixam passar (`gems/boto-rb-web/lib/boto/web/html.rb:11` e
  `assets/boto-web/template/html.js:7`). A CSP padrão bloqueia. Confirmado.
- O snapshot da `boto-rb-web` é assinado, mas legível e não ligado à sessão
  (TTL de 12 h):
  - um `state` sem `readonly` e as props são entrada do navegador;
  - nunca decida permissão ou preço por eles;
  - não guarde dado sensível em `state`;
  - considere um `snapshot_ttl` menor.
- Query com mais de 4096 parâmetros dá 500 no `Rack::MockRequest`, sem o
  tratamento que o `FormBody` tem. No servidor real, o limite de 8 KiB da
  linha corta antes.
- `BOTO_SECRET_KEY` só tem o tamanho conferido (`"a" * 32` passa). Gere com
  `openssl rand -hex 32`.
- O template `webapi` não traz `:secure_headers` (sem `nosniff` e HSTS).
- Não existe `force_ssl` no código, apesar do `CLAUDE.md`: o redirect para
  https fica no ingress, e o HSTS respeita o `X-Forwarded-Proto`.
- Sem `:telemetry`, não há access log: ligue `:telemetry, log: true` ou o log
  do ingress. O path sai cru no log, então nada de segredo na rota.
- Dockerfile gerado:
  - o `bundle install` da etapa de build não é congelado (a imagem final
    usa `BUNDLE_DEPLOYMENT`);
  - `/app` pertence ao usuário do app, que pode reescrever o próprio código;
  - a imagem base não está fixada por digest.
- A allowlist do `Boto::OAuth2::HttpClient` não confere a porta. O risco é
  mínimo, porque exige o discovery do próprio provedor adulterado.

## Conferido e adequado

- **Execução remota:** nenhum `eval`/`instance_eval` de string com dado do
  request (só Botofile, migrations e templates, no boot).
- **Desserialização:**
  - nenhum `Marshal`;
  - YAML com `safe_load` (`permitted_classes: []`, `aliases: false`);
  - JSON sem `create_additions`.
- **Snapshot:** HMAC-SHA256 conferido em tempo constante antes do parse.
  - O `const_get` só depois da assinatura e só de subclasse de
    `Boto::Component`.
  - Ações só por `action def` declarada.
  - Envelopes validados tipo a tipo; filhos resolvidos pelo registry, nunca
    pelo nome que o navegador manda.
- **SQL:** a `Boto::Orm` só aceita Symbol ou `Expression`. Identificadores
  citados, valores como bind, `LIKE` escapado.
- **Arquivos:** `StaticSite`, assets, hooks, `FileServer` e chave UUID v7 do
  storage sem path traversal; nome de upload sanitizado.
- **SSRF:** todo HTTP de saída pelo `HttpClient` com allowlist, https, timeout,
  limite de corpo e sem seguir redirect.
- **XSS:** escape no servidor e no runtime; redirect só para caminho do site
  ou objeto externo explícito; sem CRLF em `Set-Cookie` e `Location`.
- **ReDoS:** nenhuma regex com backreference ou lookaround sobre entrada.
- **Entrada:**
  - JSON e urlencoded limitados a 1 MiB (50 MB recebeu 413 em 2 ms, sem
    leitura);
  - multipart a 10 MiB e às partes do Rack;
  - JSON com profundidade 100 (400 sem detalhe);
  - header acima de 8 a 16 KiB derruba só aquela conexão.
- **Erros:** em produção, 500 sem detalhe, caminho ou SQL; stack trace só no
  stderr.
- **Ambiente:** `BOTO_ENV` vale `production` por padrão, e o `boto deploy` e o
  Dockerfile o forçam.
  - `/openapi.json`, reload, companions e RUM ficam fora de produção (404
    conferido no servidor real).
  - `:hosts` e `:auth` falham fechados sem configuração.
- **Criptografia:**
  - sessão em AES-256-GCM com IV aleatório e o nome do cookie como AAD;
  - cookie adulterado vira sessão vazia;
  - subchaves HKDF separadas;
  - `HttpOnly`, `Secure` e `SameSite=Lax`;
  - sem chave, o boot fora de development para.
- **CSRF:** token por sessão com máscara contra BREACH, `secure_compare`,
  `Origin`/`Referer` conferidos, todos os métodos que alteram estado.
- **Autenticação:**
  - comparação de tokens por SHA-256 mais `secure_compare`;
  - `:auth` protege tudo por padrão (saída só por `skip`);
  - `authorize` antes do `call`;
  - `Basic` com senha falsa e throttle.
- **OIDC:**
  - `state` e `nonce` aleatórios, de uso único, ligados à sessão;
  - PKCE S256;
  - `id_token` conferido na ordem da Core 3.1.3.7;
  - `return_to` só local;
  - sessão rotacionada no `sign_in`.
- **Memória:**
  - 200 mil requests hostis no processo deixaram a curva plana (o único
    crescimento é o store do rate limit, até o teto de 100 mil chaves);
  - os caches são limitados (statements, shapes, logs, telemetria, JWKS);
  - fiber storage restaurado em `ensure`;
  - símbolos estáveis;
  - no servidor real, 4 minutos a ~28 mil req/s (cerca de 6,7 milhões de
    requests, caminhos e IPs aleatórios): os workers foram de 19 MB a 44 MB
    no primeiro minuto e terminaram em 36 MB, sem tendência de alta.
- **Dependências:** `bundle-audit` sem vulnerabilidades no repositório e nos
  cinco exemplos.
- **Operação:**
  - drain no SIGTERM (25 s);
  - worker que cai é reposto;
  - 10 quedas rápidas encerram com status 1;
  - container sem root.

## Fora do escopo desta auditoria

- Storage S3/R2.
- PostgreSQL sob carga.
- Runtime da `boto-rb-web` e SSE sob carga.
- `:telemetry` ligado no soak.
- TLS (fica no ingress).
- Um pentest externo com o app de verdade.

## Checklist para a primeira aplicação crítica

1. Ingress com TLS, redirect para https, `X-Forwarded-Proto` e
   `X-Forwarded-For`, timeouts de header, corpo, keep-alive e resposta,
   limite de headers e de conexões por IP (B3).
2. `:rate_limit` com `trusted_proxies:` do ingress (B4) e o store do
   `Boto::Redis` (B1, M1).
3. `:sessions, expire_after:` (B2); no `web`, `rate_limit` no login e nas
   ações sensíveis.
4. `BOTO_PROCESSES` explícito e limite de memória no container (B5, M7).
5. `BOTO_SECRET_KEY` de `openssl rand -hex 32`, segredos nas credentials ou
   no gerenciador de segredos, nunca em `.env` na imagem.
6. `/health/ready` só na rede interna (M6).
7. `:telemetry, log: true` ou access log no ingress.
8. Webhooks com `tolerance:` e idempotência (M2); JWT com segredo de 32+ bytes,
   `issuer:` e `audience:` (M3).
9. `BOTO_ENV=production` (o padrão) e sempre `boto deploy`, nunca `boto run`.
10. `boto check` e `bundle-audit` na CI antes de cada deploy.
