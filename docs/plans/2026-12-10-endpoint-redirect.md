# Plano: redirect no endpoint

Proposta: [0065](../proposals/0065-endpoint-redirect.md) (aprovada).

Status: em andamento

## Objetivo

O endpoint responde com redirect (`redirects` e `redirect_to`), validado
contra open redirect, documentado no OpenAPI, entendido pelo cliente
TypeScript e devolvido como valor no `call_endpoint`.

## Fora de escopo

- Redirect para outro host.
- O exemplo `kitchen` usar o redirect: entra na task 13 do plano dos
  exemplos, depois desta e de uma versão nova (os exemplos usam as gems
  publicadas; até a versão sair, a CI dos exemplos testa contra as gems do
  repositório).

## Tasks

### 1. `redirects` e `redirect_to` no core

- **Objetivo:** `redirects` na DSL de respostas (recusado com `events`);
  `Boto::Endpoint::Redirect` (`Data` congelado com `location` e `status`);
  `redirect_to(path, status: 303)` com a validação (só `302`, `303`, `307`,
  `308`; caminho que começa com `/`, não com `//` nem `/\`, sem caractere de
  controle; o resto levanta `ArgumentError`); sem `redirects`, levanta
  `ArgumentError` em development e test (a mesma régua do cookie não
  declarado, `Cookies::Policy#strict?`) e responde em produção; o
  `ResponseBuilder` transforma o `Redirect` na tripla com `location`
  (prefixado com o `SCRIPT_NAME`) e o `EndpointRunner` aplica os cookies,
  como faz com o sucesso; o endpoint com view e `Accept: text/html` deixa o
  redirect passar.
- **Arquivos:** `gems/boto-rb/lib/boto/endpoint/endpoint/dsl/responses.rb`,
  `gems/boto-rb/lib/boto/endpoint/endpoint/redirect.rb` (novo),
  `gems/boto-rb/lib/boto/endpoint/endpoint.rb` (o `redirect_to`, ao lado do
  `not_found` e do `unauthorized`), `gems/boto-rb/lib/boto/http/app/response_builder.rb`,
  `gems/boto-rb/lib/boto/http/app/endpoint_runner.rb`;
  `gems/boto-rb/test/boto/endpoint/redirect_test.rb` (novo).
- **Testes:** 303 com `Location`; cada status aceito; status fora da lista,
  URL absoluta, `//host`, `/\host`, CR e LF levantam; sem `redirects`
  levanta em test e responde em production; `Set-Cookie` no redirect;
  `SCRIPT_NAME` no `Location`; `redirects` com `events` recusado.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`, com e sem
  `RUBY_YJIT_ENABLE=1`; skill `benchmark` antes e depois (o
  `ResponseBuilder` está no caminho quente).
- **Depende de:** nada.

### 2. OpenAPI

- **Objetivo:** uma operação com `redirects` ganha a resposta `303` com o
  header `Location` (`string`) e `x-boto-redirect: true`.
- **Arquivos:** `gems/boto-rb/lib/boto/openapi/operation.rb`;
  `gems/boto-rb/test/boto/openapi/redirect_test.rb` (novo).
- **Testes:** a resposta 303 e o header; o endpoint sem `redirects` não muda.
- **Depende de:** 1.

### 3. `call_endpoint` recebe o `Redirect`

- **Objetivo:** o `InProcessCall#invoke` (usado pelo `call_endpoint`, pelo
  `source` e pelo `Builder#invoke`) devolve o `Boto::Endpoint::Redirect`
  sem seguir e sem serializar.
- **Arquivos:** `gems/boto-rb/lib/boto/http/app/in_process_call.rb`;
  o teste dele em `gems/boto-rb/test/` (ao lado do que já existe);
  um teste na `gems/boto-rb-web` com uma ação que chama um endpoint que
  redireciona e faz `browser.navigate(result.location)`.
- **Depende de:** 1.

### 4. Cliente TypeScript

- **Objetivo:** a operação com `x-boto-redirect` chama o `fetch` com
  `redirect: "manual"` e devolve `{ redirect: location }` quando a resposta é
  um redirect; o tipo de retorno é a união com o valor do `returns`, se
  houver.
- **Arquivos:** `gems/boto-rb-cli/lib/boto/cli/frontend/type_script_operation.rb`
  (e `type_script_types.rb`, se o tipo mora lá); os testes do cliente em
  `gems/boto-rb-cli/test/`.
- **Testes:** o cliente gerado de uma operação com e sem `redirects`.
- **Depende de:** 2.

### 5. Documentação e CHANGELOG (sem subagente)

- CHANGELOG em `Added` (`boto-rb`, `boto-rb-cli`).
- Site, nas duas línguas: `guide/endpoints.md` (seção "Redirect"),
  `guide/views.md` (o formulário com POST, redirect e GET e o `Redirect` no
  `call_endpoint`) e a referência que lista a DSL do endpoint; a prova do
  site.
- `CLAUDE.md` pela skill `sync-claude-context`; o plano como concluído.
- **Depende de:** 1 a 4.

## Ordem

1 → (2 → 4) e 3 → 5. A 2 e a 3 podem rodar em paralelo depois da 1: a 2 só
toca o OpenAPI e a 3 o `in_process_call.rb` e os testes da web.
