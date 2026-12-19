# Plano: conformidade com o OpenID Connect Core 1.0

Proposta: [0077](../proposals/0077-oidc-core-conformance.md) (aprovada).
Status: concluído (2026-12-19), no Unreleased da 3.0, junto da 0073. Suíte completa verde com YJIT ligado e desligado; benchmark `db_auth`: 64 alocações por request antes e depois (allocations.rb). OpenID Conformance Suite rodado em 2026-12-19 (`docs/oidc-conformance/2026-12-19.md`: Basic, Config e Form Post RP passam, depois de corrigir a chave sem `kid` por `alg` e a leitura do JWKS na carga). Pendentes: os testes novos do Keycloak (`prompt=none`), que pulam sem `BOTO_TEST_KEYCLOAK_URL`; o step-up com `max_age` no Keycloak da task 12 não foi escrito (coberto contra o `FakeProvider`).

## Objetivo

Fechar as lacunas que a 0077 lista entre a `boto-rb-oauth2`/`boto-rb-oidc`
e o que o OpenID Connect Core 1.0 pede a um Relying Party: parâmetros por
pedido, `prompt=none`, validação completa do `id_token` (3.1.3.7), `HS*`
com o `client_secret`, parâmetro `claims`, `client_secret_jwt`, UserInfo em
JWT, `kid` ausente e `id_token` do refresh.

## Fora de escopo

Implicit e hybrid flows; request objects (`request`, `request_uri`); JWE
(só a recusa com mensagem); claims agregadas e distribuídas; Self-Issued
OP; registro dinâmico; logout por front-channel e back-channel. Os exemplos
de `examples/` não mudam.

## Regras para todas as tasks

As da 0073 seguem valendo (plano `2026-12-14-oidc`, "Regras para todas as
tasks"), em resumo:

- **Async:** todo HTTP pelo `Boto::OAuth2::HttpClient`; nada bloqueante.
- **Bearer sem HTTP e sem alocação nova:** o
  `gems/boto-rb-oidc/test/boto/oidc/key_set_allocation_test.rb` e o
  `test/boto/authentication/oidc_allocation_test.rb` seguem passando sem
  mudar os limites.
- **Boot resolve tudo:** opções validadas e congeladas no `configure`;
  segredos em lambda lidos no `start`.
- **Mensagens de erro** nunca levam segredo, token, corpo do provedor nem
  o `client_secret`.
- **Cripto** só com a gem `jwt`, `OpenSSL` e `Rack::Utils.secure_compare`.
- **Testes** contra o `Boto::OAuth2::Testing::FakeServer` e o
  `Boto::Oidc::Testing::FakeProvider`, nunca contra provedor real (exceto a
  task 12).
- `.claude/rules/clean-code.md` (arquivo acima de ~250 linhas divide, teste
  acima de ~400 divide por assunto) e `.claude/rules/ruby-code.md`
  (`frozen_string_literal`, RuboCop nos arquivos tocados).
- Cada task termina com um commit (skill `commit`), scope `oauth2`, `oidc`
  ou `cli`.

## Tasks

### 1. Servidores falsos com os casos novos

- **Objetivo:** o `FakeProvider` e o `FakeServer` passam a produzir, sob
  pedido, o que as outras tasks testam: `id_token` com `aud` extra, com
  `acr`, `amr` e `auth_time` dados, sem `kid` (JWKS com uma ou duas chaves),
  assinado com `HS256`/`HS384`/`HS512` pelo `client_secret`, com `at_hash`
  certo ou errado, e um token "cifrado" de 5 partes; resposta do token com
  `token_type` dado; erro de autorização (`error=login_required` com o
  `state`, sem `code`); UserInfo em `application/jwt` (assinado, com `iss`
  e `aud` dados); refresh que devolve um `id_token` (com `sub`/`auth_time`
  dados). Os parâmetros recebidos na autorização ficam legíveis no teste
  (`last_authorization_params`).
- **Arquivos:** `gems/boto-rb-oidc/lib/boto/oidc/testing/fake_provider.rb`,
  `gems/boto-rb-oauth2/lib/boto/oauth2/testing/fake_server.rb` e os testes
  `test/boto/oidc/testing/fake_provider_test.rb` e
  `test/boto/oauth2/testing/fake_server_test.rb`.
- **Testes:** cada caso novo gera o que promete (decodifica o token e
  confere a claim ou o header).
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb-oidc && bundle exec rake test` e
  `cd gems/boto-rb-oauth2 && bundle exec rake test`.

### 2. `kid` ausente com uma só chave (10.1)

- **Objetivo:** o `KeySet` guarda chaves de assinatura sem `kid` e responde
  `single_key` quando o JWKS tem exatamente uma chave de assinatura (`nil`
  com mais de uma). Token sem `kid`: o `IdToken#signing_key` e a estratégia
  bearer (`authentication/oidc.rb`, perto da linha 131) usam a chave única;
  com mais de uma, recusa. A chave única é calculada na renovação, nunca
  por request.
- **Arquivos:** `gems/boto-rb-oidc/lib/boto/oidc/key_set.rb`,
  `lib/boto/oidc/id_token.rb` (só o `signing_key`),
  `lib/boto/authentication/oidc.rb` e os testes `key_set_test.rb`,
  `id_token_test.rb`, `authentication/oidc_test.rb`.
- **Testes:** JWKS com uma chave sem `kid` aceita token sem `kid`; com duas,
  recusa; token com `kid` desconhecido segue renovando; os dois testes de
  alocação passam sem mudar o limite.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb-oidc && bundle exec rake test`.

### 3. `IdToken`: passos da 3.1.3.7

- **Objetivo:** o `IdToken` segue a lista da Core na ordem, um método por
  passo:
  - token de 5 partes recusado ("encrypted id_token is not supported");
  - `trusted_audiences:` (Array, padrão `[]`): audiência extra fora da
    lista recusa;
  - `sub` String de 1 a 255 caracteres ASCII imprimíveis;
  - `verify(token, nonce:, auth_time_required: false, max_age: nil,
    acr_values: nil, access_token: nil)`: `max_age` do pedido vence o do
    construtor e exige `auth_time`; `acr_values` exige `acr` entre os
    valores; `access_token` com `at_hash` presente confere (novo
    `lib/boto/oidc/id_token/at_hash.rb`: metade esquerda do digest do `alg`,
    SHA-256/384/512, base64url sem padding, `secure_compare`).
  Se o arquivo passar de ~250 linhas, as checagens de claim vão para
  `lib/boto/oidc/id_token/claim_checks.rb`.
- **Arquivos:** `gems/boto-rb-oidc/lib/boto/oidc/id_token.rb`,
  `lib/boto/oidc/id_token/at_hash.rb` e os testes (dividir
  `id_token_test.rb` em `test/boto/oidc/id_token/` por assunto se passar
  de ~400 linhas).
- **Testes:** cada passo com um token certo e um errado; `at_hash` certo,
  errado e ausente (ausente passa); `acr` ausente e fora da lista;
  `max_age` do pedido sem `auth_time`.
- **Depende de:** 2 (mesmo arquivo).
- **Comando:** `cd gems/boto-rb-oidc && bundle exec rake test`.

### 4. `IdToken`: `HS*` com o `client_secret`

- **Objetivo:** `client_secret:` opcional no `IdToken`. `HS256`, `HS384` e
  `HS512` passam a ser aceitos nos `algorithms` só com `client_secret`, e
  o segredo tem de ter pelo menos 32, 48 e 64 bytes (`ArgumentError` com a
  mensagem, sem o segredo). Com `alg` `HS*`, a chave é o `client_secret`
  em octetos UTF-8, nunca do `KeySet`. `none` segue recusado. A constante
  `ASYMMETRIC_ALGORITHM` segue sendo a regra da estratégia bearer, que não
  muda.
- **Arquivos:** `gems/boto-rb-oidc/lib/boto/oidc/id_token.rb` e o teste.
- **Testes:** `HS256` com o segredo certo passa e com outro falha; `HS*`
  sem `client_secret` ou com segredo curto levanta; um JWKS com chave `oct`
  não é usado; bearer segue recusando `HS*`.
- **Depende de:** 3 (mesmo arquivo).
- **Comando:** `cd gems/boto-rb-oidc && bundle exec rake test`.

### 5. Pedido de autorização (oauth2)

- **Objetivo:** novo `Boto::OAuth2::AuthorizationRequest`, imutável, que
  valida e monta os parâmetros por pedido: `scopes`, `prompt` (String ou
  Array de `none`, `login`, `consent`, `select_account`; `none` com outro
  valor recusado), `max_age` (Integer >= 0), `login_hint`, `acr_values`
  (Array), `id_token_hint`, `ui_locales`, `claims_locales`, `display`
  (`page`, `popup`, `touch`, `wap`) e `claims` (Hash, vai como JSON). Chave
  desconhecida: `ArgumentError`. `offline_access` em `scopes` sem `prompt`
  acrescenta `consent`. `Authorization#start(session, return_to:, request:
  nil)` junta os parâmetros à URL (vencem os `params:` do provedor) e guarda
  no estado do fluxo o que o callback precisa conferir (`max_age`,
  `acr_values`, `claims`). O erro do provedor no `complete` passa a levantar
  `Boto::OAuth2::ProviderError < LoginError`, com `code` (o código válido ou
  `nil`) e o `return_to` do estado já conferido; o `state` segue conferido
  antes.
- **Arquivos:** `gems/boto-rb-oauth2/lib/boto/oauth2/authorization_request.rb`,
  `lib/boto/oauth2/authorization.rb`, `lib/boto/oauth2/errors.rb` e os
  testes `authorization_request_test.rb` e `authorization_test.rb`.
- **Testes:** cada parâmetro na URL; chave desconhecida; `prompt` com
  `none` e `login`; `offline_access`; valor do pedido vence `params:`;
  `ProviderError` com `code` e `return_to`; erro com `state` errado segue
  `LoginError` comum; o estado guarda os requisitos.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb-oauth2 && bundle exec rake test`.

### 6. Resposta do token e `client_secret_jwt` (oauth2)

- **Objetivo:** `TokenRequest` confere `token_type` igual a `bearer` sem
  diferenciar maiúsculas (falta ou outro valor: `InvalidBody` com
  mensagem curta); `:client_secret_jwt` entra em `TOKEN_AUTHS`: assertion
  `HS256` assinada com o `client_secret` (mínimo de 32 bytes), com `iss` e
  `sub` = `client_id`, `aud` = `token_endpoint`, `jti` aleatório
  (`Boto::Security::Token.random`) e `exp` de 60 s, como o
  `private_key_jwt` já faz. Se o arquivo passar de ~250 linhas, a
  autenticação do cliente vai para `lib/boto/oauth2/client_auth.rb`.
- **Arquivos:** `gems/boto-rb-oauth2/lib/boto/oauth2/token_request.rb` (e
  `client_auth.rb` se dividir) e o teste.
- **Testes:** `Bearer`, `bearer` aceitos; `mac` e ausente recusados;
  assertion com as claims da Core 9 verificada com o segredo; segredo curto
  recusado; o `:oauth2_clients` aceita `token_auth: :client_secret_jwt`.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb-oauth2 && bundle exec rake test`.

### 7. `ClaimsRequest` (5.5)

- **Objetivo:** novo `Boto::Oidc::ClaimsRequest`, puro e imutável: valida
  o formato (só `id_token` e `userinfo`; cada claim `nil` ou Hash com
  `essential` booleano, `value` ou `values` Array), devolve o JSON do
  parâmetro e os requisitos que a Core manda conferir: `acr_values`
  (do `acr` essencial com `value`/`values`) e `auth_time_required` (do
  `auth_time` essencial). Chaves Symbol ou String.
- **Arquivos:** `gems/boto-rb-oidc/lib/boto/oidc/claims_request.rb` e o
  teste.
- **Testes:** formato inválido com mensagem; JSON gerado; requisitos de
  `acr` e `auth_time`; claims não essenciais não geram requisito.
- **Depende de:** nada.
- **Comando:** `cd gems/boto-rb-oidc && bundle exec rake test`.

### 8. `ProviderConfig`: opções novas

- **Objetivo:** opções `trusted_audiences` (Array de String, padrão `[]`)
  e `claims_request` (validada pelo `ClaimsRequest`); `token_auth` aceita
  `:client_secret_jwt` (e o discovery pode anunciá-lo); `algorithms` aceita
  `HS*`: o boot recusa sem `client_secret` ou com segredo curto, e
  `weakened_options` passa a listar `HS*` (o aviso do boot e o
  `boto check` leem essa lista). O `IdToken.new` em `provider_config.rb`
  (perto da linha 117) recebe `trusted_audiences` e `client_secret` (já
  resolvido no `start`).
- **Arquivos:** `gems/boto-rb-oidc/lib/boto/oidc/provider_config.rb`,
  `lib/boto/oidc/provider_config/options.rb`, `checks.rb`, `weakening.rb`
  e os testes em `test/boto/oidc/provider_config/`.
- **Testes:** padrão e valor trocado de cada opção nova; recusas do `HS*`;
  `weakened_options` com `HS256`; o `IdToken` recebe as opções.
- **Depende de:** 4, 6, 7.
- **Comando:** `cd gems/boto-rb-oidc && bundle exec rake test`.

### 9. Login: pedido, requisitos e `InteractionRequired`

- **Objetivo:**
  - `oidc.authorization_url(provider, return_to:, **pedido)`
    (`Session`, `Login`, `OidcFlow`, `ProfileFlow`) monta um
    `AuthorizationRequest`; `claims:` do pedido substitui o
    `claims_request` do provedor; `id_token_hint: :session` lê o `id_token`
    guardado do mesmo provedor (sem `keep_tokens`, `ArgumentError`).
  - O `OidcFlow#complete` passa ao `IdToken#verify` o `max_age`, os
    `acr_values` e o `auth_time_required` do estado do fluxo (pedido e
    `ClaimsRequest`) e o `access_token` (para o `at_hash`).
  - `ProviderError` com `login_required`, `interaction_required`,
    `consent_required` ou `account_selection_required` vira
    `Boto::Oidc::InteractionRequired < Boto::OAuth2::LoginError`, com
    `code` e `return_to` (em `lib/boto/oidc/errors.rb`).
  - `Boto::OAuth2::Identity` ganha `acr`, `amr` (Array) e `auth_time`
    (`Time`), lidos das claims, `nil` quando faltam.
- **Arquivos:** `gems/boto-rb-oidc/lib/boto/oidc/session.rb`, `login.rb`,
  `login/oidc_flow.rb`, `login/profile_flow.rb`, `login/flow.rb`,
  `errors.rb`, `gems/boto-rb-oauth2/lib/boto/oauth2/identity.rb` e os
  testes `login_test.rb`, `plugins/oidc_app_test.rb`,
  `oauth2/identity_test.rb`.
- **Testes:** contra o `FakeProvider`: parâmetros chegam ao provedor
  (`last_authorization_params`); step-up com `max_age` e `acr_values`
  aceito e recusado; `claims` essencial de `acr`; `at_hash` errado recusa;
  `prompt: "none"` com `login_required` levanta `InteractionRequired` com o
  `return_to`; `id_token_hint: :session`; `Identity#acr`/`amr`/`auth_time`.
- **Depende de:** 1, 3, 5, 7, 8.
- **Comando:** `cd gems/boto-rb-oidc && bundle exec rake test` e
  `cd gems/boto-rb-oauth2 && bundle exec rake test`.

### 10. UserInfo em JWT (5.3.2)

- **Objetivo:** o `HttpClient` devolve o corpo cru (String) para
  `application/jwt`; o `Login::Userinfo` verifica esse corpo como JWS: chave
  pelo `kid` no `KeySet` (ou única, task 2) ou o `client_secret` com `HS*`,
  `alg` dos `algorithms` do provedor; `iss` igual ao emissor e `aud` com o
  `client_id` quando presentes; 5 partes recusado. O `sub` segue conferido
  e as claims do `id_token` seguem vencendo. A verificação reaproveita a
  escolha de chave do `IdToken` (extrair para um método de classe ou um
  `lib/boto/oidc/jws_key.rb` pequeno, se precisar).
- **Arquivos:** `gems/boto-rb-oauth2/lib/boto/oauth2/http_client.rb`,
  `gems/boto-rb-oidc/lib/boto/oidc/login/userinfo.rb`,
  `login/oidc_flow.rb` (só o `build_userinfo`) e os testes
  `http_client_test.rb`, `login/userinfo_test.rb`.
- **Testes:** JSON segue; JWT assinado aceito; `iss` errado, `aud` de
  outro cliente, assinatura errada e 5 partes recusados; `sub` diferente
  recusado.
- **Depende de:** 1, 4, 9 (mesmo `oidc_flow.rb`).
- **Comando:** `cd gems/boto-rb-oidc && bundle exec rake test` e
  `cd gems/boto-rb-oauth2 && bundle exec rake test`.

### 11. `id_token` do refresh (12.2)

- **Objetivo:** novo `Boto::Oidc::IdToken::RefreshCheck`: valida o
  `id_token` de um refresh pelo `IdToken` (assinatura, `exp`, `iat`, sem
  `nonce` esperado) e compara com o guardado: `iss`, `sub`, `aud` e `azp`
  iguais, `auth_time` igual quando o original tinha, `nonce` (se vier)
  igual ao original. O `Session#refresh` usa o check quando o provedor
  manda `id_token`; passando, substitui o `id_token` guardado; falhando,
  levanta `Boto::Oidc::RefreshError` e a sessão não muda. Tira o
  comentário "is not checked here".
- **Arquivos:** `gems/boto-rb-oidc/lib/boto/oidc/id_token/refresh_check.rb`,
  `lib/boto/oidc/session.rb` e os testes (`test/boto/oidc/id_token/
  refresh_check_test.rb` e o teste do refresh existente).
- **Testes:** `sub` diferente, `auth_time` diferente e assinatura errada
  recusam sem mudar a sessão; válido substitui; refresh sem `id_token`
  segue como hoje.
- **Depende de:** 1, 4, 9 (mesmo `session.rb`).
- **Comando:** `cd gems/boto-rb-oidc && bundle exec rake test`.

### 12. Gerador, aviso e Keycloak

- **Objetivo:** o callback do `boto g oidc-login` ganha `param :code,
  String, required: false`, `param :error, String, required: false`, passa
  `error:` ao `oidc.complete` e tem o `rescue Boto::Oidc::InteractionRequired`
  que redireciona ao `oidc.authorization_url(provider, return_to:
  e.return_to)`; o teste gerado cobre o `rescue`. O aviso
  `oidc_options` do `boto check` já lê `weakened_options`: conferir que o
  `HS*` aparece com uma mensagem própria. O teste com Keycloak ganha
  `prompt: "none"` sem sessão no Keycloak (vira `InteractionRequired`) e um
  step-up com `max_age`.
- **Arquivos:** `gems/boto-rb-cli/templates/generate/oidc_login/callback.rb.erb`,
  `callback_test.rb.erb`, `gems/boto-rb-cli/lib/boto/cli/warnings/oidc_options.rb`
  (só se a mensagem precisar), os testes
  `gems/boto-rb-cli/test/boto/cli/commands/generate/oidc_login_test.rb`,
  `test/boto/cli/warnings/oidc_options_test.rb` e
  `gems/boto-rb-oidc/test/integration/keycloak_test.rb`.
- **Testes:** gerador escreve o callback novo e o teste gerado passa; aviso
  do `HS256`; Keycloak (roda onde a 0073 já roda).
- **Depende de:** 8, 9.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test` e, com o
  Keycloak no ar, o comando do `keycloak_test.rb`.

### 13. Site, CHANGELOG e roteiro de conformance

- **Objetivo:** o guia `site/guide/oidc.md` e `site/pt-BR/guide/oidc.md`
  ganham: parâmetros por pedido, step-up com `acr`/`max_age`, login
  silencioso com `prompt=none` e o callback novo, o parâmetro `claims`,
  `trusted_audiences`, `HS*` com o `client_secret`, `client_secret_jwt`,
  UserInfo em JWT e a tabela "O que o Boto confere" da 3.1.3.7 (seguir
  `.claude/rules/docs-site.md`). As linhas do Unreleased da 0073 no
  `CHANGELOG.md` são reescritas para incluir o que a 0077 acrescenta (sem
  linha nova de "Changed"). Novo `docs/oidc-conformance.md`: como rodar o
  OpenID Conformance Suite em contêiner contra um app de teste nos perfis
  Basic RP, Config RP e Form Post RP, e onde guardar o relatório.
- **Arquivos:** os dois guias, `CHANGELOG.md`, `docs/oidc-conformance.md`.
- **Testes:** o build do site sem erro.
- **Depende de:** 9, 10, 11, 12.
- **Comando:** `cd site && rm -rf _site && bundle exec jekyll build --strict_front_matter`.

### 14. Fechar

Suíte completa com YJIT ligado e desligado; skill `benchmark` no cenário
`db_auth` (a task 2 toca a estratégia bearer); rodar o conformance suite
(com o usuário, porque precisa de contêiner e rede) e guardar o relatório;
plano concluído e proposta implementada; skill `sync-claude-context`
(CLAUDE.md: a linha da `boto-rb-oidc` e da estratégia `:oidc`).

## Paralelismo

- Primeira leva: 1, 2, 5, 6 e 7 (sem dependência e sem arquivo em comum).
- 3 depois de 2; 4 depois de 3; 8 depois de 4, 6 e 7.
- 9 depois de 1, 3, 5, 7 e 8.
- 10, 11 e 12 depois de 9, em paralelo (arquivos diferentes: 10 só toca o
  `build_userinfo` do `oidc_flow.rb`, que 11 e 12 não tocam).
- 13 depois de 10, 11 e 12; 14 por último.
