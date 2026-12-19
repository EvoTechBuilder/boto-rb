# 0077: Conformidade com o OpenID Connect Core 1.0

Status: implementada (2026-12-19). Plano: [2026-12-19-oidc-core-conformance](../plans/2026-12-19-oidc-core-conformance.md). Emenda a [0073](0073-oidc.md) (`boto-rb-oidc` e
`boto-rb-oauth2`), implementada em 2026-12-18 e no Unreleased da 3.0, ainda
sem versão publicada. Revisada contra o código da `main` em `679e24c4`.

## Problema

A 0073 entregou o login por *authorization code* e a estratégia `:oidc`, mas
seguiu as boas práticas de OAuth 2.0 mais do que a especificação
[OpenID Connect Core 1.0](https://openid.net/specs/openid-connect-core-1_0.html).

### O que a 0073 já cumpre

Conferido no código, sem mudança nesta proposta:

- **Pedido (3.1.2.1):** `response_type=code`, `openid` sempre em `scope`
  (`ProviderConfig#scopes`), `state`, `nonce`, `redirect_uri` declarado,
  `max_age` fixo do provedor, `response_mode` `query` ou `form_post`.
- **Resposta (3.1.2.5 a 3.1.2.7):** o `state` é conferido (uso único,
  validade, provedor) antes de ler o `error` (`Authorization#complete`); o
  `iss` da resposta (RFC 9207) antes da troca do `code`; o código de erro do
  provedor só entra na mensagem se for um código válido.
- **Token (3.1.3.5):** o fluxo OIDC exige `id_token` na resposta; um `code`
  recusado vira `LoginError` (401).
- **id_token (3.1.3.7):** `iss` idêntico (ou `issuer_template`), `aud` com o
  `client_id`, `azp` com mais de uma audiência ou quando presente, `alg` só
  da lista (sem `none`), `exp`, `iat` e `nbf` com `leeway`, `nonce` em tempo
  constante, `auth_time` com o `max_age` do provedor, `sub` presente.
- **UserInfo (5.3.2):** o `sub` tem de ser o do `id_token`; as claims do
  `id_token` vencem no merge.
- **Chaves (10.1.1):** JWKS só com `use` `sig` (ou sem `use`), renovado por
  `kid` desconhecido no máximo uma vez por intervalo, sem trocar as chaves
  boas por um JWKS quebrado.
- **Autenticação do cliente (9):** `client_secret_basic`,
  `client_secret_post`, `private_key_jwt` e `none`.

### O que falta

Comparando o código com o que a Core pede a um Relying Party (RP):

| Seção da Core | O que a Core pede | Hoje |
|---|---|---|
| 3.1.2.1 | `prompt`, `max_age`, `login_hint`, `acr_values`, `id_token_hint`, `ui_locales`, `claims_locales`, `display` por pedido | só fixos no provedor (`params:`); `authorization_url` só aceita `return_to:` |
| 3.1.2.6 | resposta de erro sem `code`; `login_required`, `interaction_required`, `consent_required`, `account_selection_required` (do `prompt=none`) | o callback do `boto g oidc-login` declara `param :code` obrigatório, então um erro do provedor vira 422 antes do `oidc.complete`; e não há erro próprio para cair no login interativo |
| 3.1.3.3 | `token_type` igual a `Bearer` (sem diferenciar maiúsculas) | não conferido |
| 3.1.3.7 passo 3 | recusar `aud` com audiências extras em que o cliente não confia | aceita qualquer extra quando o `azp` bate |
| 3.1.3.7 passo 8, 10.1 | `HS256`/`HS384`/`HS512` com o `client_secret` como chave | recusado sempre |
| 3.1.3.7 passo 12 | conferir o `acr` quando foi pedido | não conferido |
| 3.1.3.7 passo 13 | `auth_time` quando o `max_age` do pedido ou o `claims` o exige | só com `max_age` fixo no provedor |
| 3.1.3.8 | `at_hash`, quando presente, confere com o access token | ignorado |
| 2 | `sub` com no máximo 255 caracteres ASCII | só confere que não é vazio |
| 5.3.2 | UserInfo pode responder um JWT assinado (`application/jwt`), com `iss` e `aud` | só JSON |
| 5.5 | parâmetro `claims` (claims essenciais, `value`, `values`) | sem suporte |
| 9 | autenticação `client_secret_jwt` | falta (há `basic`, `post`, `private_key_jwt`, `none`) |
| 10.1 | `kid` pode faltar quando o JWKS tem uma só chave de assinatura | chave e token sem `kid` são recusados |
| 11 | `offline_access` exige `prompt=consent` | não acrescenta |
| 12.2 | `id_token` de um refresh: mesmo `iss`, `sub`, `aud`, `azp` e `auth_time`, assinatura válida | não conferido (comentário no `Session#refresh`) |

O alvo é passar nos perfis de certificação de RP da OpenID Foundation que
cobrem o que o Boto faz: **Basic RP** (code flow), **Config RP** (discovery e
rotação de chaves) e **Form Post RP** (`response_mode: :form_post`).

## API pública

### Parâmetros por pedido (3.1.2.1)

```ruby
class Painel::Sessions::Start < Boto::Endpoint
  get "/login/:provider"
  param :provider, String
  param :return_to, String, required: false
  param :login_hint, String, required: false
  skip :auth
  redirects

  def call(provider:, return_to: "/", login_hint: nil)
    redirect_to oidc.authorization_url(provider, return_to:, login_hint:, prompt: "select_account")
  end
end

# step-up antes de uma ação sensível: login recente e MFA
redirect_to oidc.authorization_url(:corp, return_to: "/pagamentos", max_age: 300,
                                          acr_values: %w[urn:loja:mfa], prompt: "login")
```

- **`oidc.authorization_url(provider, return_to:, **pedido)`** aceita
  `scopes:`, `prompt:` (String ou Array de `none`, `login`, `consent`,
  `select_account`), `max_age:`, `login_hint:`, `acr_values:`,
  `id_token_hint:`, `ui_locales:`, `claims_locales:`, `display:` e `claims:`.
  Chave desconhecida levanta `ArgumentError`. O valor do pedido vence o
  `params:` do provedor.
- **`prompt: "none"` junto com outro valor** é recusado (3.1.2.1).
- **`id_token_hint: :session`** usa o `id_token` guardado na sessão (só com
  `keep_tokens: true`; sem ele, `ArgumentError`).
- **O que o pedido exige fica no estado do fluxo** (na sessão, ao lado de
  `state` e `nonce`) e é conferido no `complete`: `max_age` exige `auth_time`
  e a idade do login; `acr_values` exige `acr` entre os pedidos (veja
  "Validação do id_token").
- **`offline_access`** em `scopes` acrescenta `prompt=consent` quando o
  pedido não traz `prompt` (11).

### Parâmetro `claims` (5.5)

```ruby
plugin.use :oidc, providers: {
  corp: {
    issuer: "https://sso.loja.com/realms/corp",
    claims_request: {
      id_token: { acr: { essential: true, values: %w[urn:loja:mfa] }, auth_time: { essential: true } },
      userinfo: { email: { essential: true }, phone_number: nil }
    },
    # ...
  }
}

oidc.authorization_url(:corp, return_to:, claims: { id_token: { acr: { essential: true, value: "urn:loja:mfa" } } })
```

- **`claims_request:`** no provedor (o nome `claims:` já é o mapa de campos do
  `Identity`, proposta 0073) e **`claims:`** no pedido, que o substitui.
  Vai na URL como JSON. Formato conferido no boot (só `id_token` e
  `userinfo`, cada claim `nil` ou Hash com `essential`, `value`, `values`).
- **Conferido no `complete`** só o que a Core manda o RP conferir: `acr`
  essencial (com `value`/`values`) e `auth_time` essencial. As outras claims
  pedidas podem faltar: o provedor decide (5.5.1), e o guia diz isso.

### Erros do provedor e `prompt=none` (3.1.2.6)

```ruby
class Painel::Sessions::Callback < Boto::Endpoint
  get "/login/:provider/callback"
  param :provider, String
  param :state, String
  param :code, String, required: false
  param :iss, String, required: false
  param :error, String, required: false
  skip :auth
  redirects

  def call(provider:, state:, code: nil, iss: nil, error: nil)
    identity = oidc.complete(provider, code:, state:, iss:, error:)
    # ...
  rescue Boto::Oidc::InteractionRequired => e
    redirect_to oidc.authorization_url(provider, return_to: e.return_to)  # login silencioso falhou: interativo
  end
end
```

- O `state` segue conferido antes do `error`, como hoje: um erro sem `state`
  válido é `LoginError` ("state does not match"), não o erro do provedor.
- **`code` opcional no callback:** com `error`, o provedor não manda `code`.
  O `oidc.complete` já recusa a falta dos dois ("callback has no
  authorization code"); o que muda é o endpoint gerado.
- **`Boto::Oidc::InteractionRequired < Boto::OAuth2::LoginError`**, com
  `code` (`login_required`, `interaction_required`, `consent_required` ou
  `account_selection_required`) e `return_to` (do estado do fluxo, já
  conferido). Sem `rescue`, vira 401 como qualquer `LoginError`.
- O `boto g oidc-login` passa a gerar o callback acima
  (`templates/generate/oidc_login/callback.rb.erb` e o teste), com `code`
  opcional, `error` e o `rescue`.

### `Identity` com o contexto da autenticação

`Boto::OAuth2::Identity` ganha `acr`, `amr` (Array) e `auth_time` (`Time`),
lidos do `id_token`, `nil` quando faltam. Servem ao step-up: o projeto grava
no `oidc.sign_in` e confere no `authorize`.

### Opções novas

**Provedor OIDC:**

| Opção | Padrão | O que faz |
|---|---|---|
| `claims_request` | `nil` | parâmetro `claims` (5.5) de todo pedido |
| `trusted_audiences` | `[]` | audiências extras aceitas no `aud` do `id_token`, além do `client_id` |
| `token_auth` | como hoje | ganha `:client_secret_jwt` |
| `algorithms` | como hoje | aceita `HS256`, `HS384` e `HS512` (veja "Segurança") |

**Estratégia `:oidc` do `:auth`:** sem opção nova; ganha só o `kid` ausente
(10.1).

## Validação do id_token (3.1.3.7), passo a passo

O `Boto::Oidc::IdToken` passa a seguir a lista da Core na ordem dela; cada
passo é um método e um teste:

1. **Cifrado (JWE, 5 partes):** recusado com a mensagem "encrypted id_token
   is not supported" (veja "Fora de escopo").
2. **`iss`** idêntico ao emissor (ou ao `issuer_template`): como hoje.
3. **`aud`** contém o `client_id`; **toda audiência extra tem de estar em
   `trusted_audiences`**, senão recusa.
4. e 5. **`azp`:** obrigatório com mais de uma audiência; quando presente,
   igual ao `client_id`. Como hoje (`check_azp`).
6. e 7. **`alg`** da lista (`algorithms`, ou o anunciado no discovery, ou
   `RS256` quando o discovery não anuncia).
8. **`HS*`:** a chave é o `client_secret` em octetos (UTF-8), nunca uma
   chave do JWKS.
9. **`exp`** no futuro, com o `leeway`: como hoje.
10. **`iat`** presente e não no futuro: como hoje.
11. **`nonce`** igual ao enviado: como hoje.
12. **`acr`:** com `acr_values` no pedido ou `acr` essencial no `claims`,
    tem de estar presente e entre os valores pedidos.
13. **`auth_time`:** com `max_age` (do provedor ou do pedido) ou `auth_time`
    essencial, tem de estar presente; com `max_age`, a idade é conferida.

E fora da lista numerada, mas na Core:

- **`sub`** é String de 1 a 255 caracteres ASCII (2).
- **`at_hash`**, quando presente: a metade esquerda do hash do access token
  (o hash do `alg` do `id_token`), em base64url, comparada em tempo
  constante (3.1.3.8).
- **Token sem `kid`:** aceito só quando o JWKS tem exatamente uma chave de
  assinatura para o `alg` do token (uma RSA para `RS*`/`PS*`, uma da curva
  para `ES*`); com mais de uma, recusa (10.1). Vale também para o bearer da
  estratégia `:oidc`. *Ajuste de 2026-12-19, depois do conformance suite:*
  a `kid-absent-single-jwks` publica uma chave por família e espera o
  aceite; e o JWKS passa a ser lido na carga do provedor, sem contar para o
  intervalo de renovação, que só limita as leituras causadas por `kid`
  desconhecido (a suíte troca a chave menos de 1 s depois da carga).

## Resposta do token, UserInfo e refresh

- **Token (3.1.3.3):** `token_type` tem de ser `Bearer` (sem diferenciar
  maiúsculas); o fluxo OIDC exige `id_token` na resposta.
- **UserInfo (5.3.2):** resposta `application/jwt` é verificada como um JWS
  pelo JWKS do provedor (ou `HS*` com o `client_secret`), com `iss` igual ao
  emissor e `aud` com o `client_id` quando presentes; o `sub` segue
  conferido com o do `id_token`. JWT cifrado é recusado. As claims do
  `id_token` seguem vencendo as do UserInfo no merge.
- **Refresh (12.2):** o `id_token` de um `oidc.refresh` é validado
  (assinatura, `exp`, `iat`) e comparado com o do login: `iss`, `sub`, `aud`
  e `azp` iguais, `auth_time` igual quando o original tinha; `nonce`, se
  vier, igual ao original. Passando, substitui o `id_token` guardado; falhando,
  levanta `Boto::Oidc::RefreshError` e a sessão não muda.

## Estrutura

Tudo dentro das gems da 0073, sem gem nem dependência nova (a `jwt` já faz
HMAC; o `at_hash` usa `OpenSSL::Digest`).

```
gems/boto-rb-oauth2/lib/boto/oauth2/
├── authorization.rb          # parâmetros por pedido no estado do fluxo; InteractionRequired pelo código do erro
├── authorization_request.rb  # novo: valida e monta prompt, max_age, acr_values, claims...
├── token_request.rb          # token_type Bearer; client_secret_jwt
└── identity.rb               # acr, amr, auth_time

gems/boto-rb-oidc/lib/boto/oidc/
├── id_token.rb               # passos da 3.1.3.7 na ordem; HS* com o client_secret; acr; aud confiáveis
├── id_token/at_hash.rb       # novo
├── id_token/refresh_check.rb # novo: comparação do 12.2
├── claims_request.rb         # novo: formato do parâmetro claims e o que conferir dele
├── key_set.rb                # chave única sem kid
├── errors.rb                 # InteractionRequired
├── login/oidc_flow.rb        # requisitos do pedido -> IdToken; offline_access
├── login/userinfo.rb         # application/jwt
└── session.rb                # refresh valida o id_token; id_token_hint: :session
```

No CLI: o `boto g oidc-login` gera o callback com `code` opcional, `error`
e o `rescue` do `InteractionRequired`; o `boto check` (os avisos de opção
que enfraquece o login, da 0073) passa a listar `HS*` nos `algorithms` (veja
"Segurança").

## Fase do roadmap

3.0, antes do lançamento. A 0073 entrou no Unreleased da 3.0 (decisão
registrada no plano `2026-12-14-oidc`); esta emenda entra no mesmo
Unreleased, para que a primeira versão publicada das duas gems já saia
conforme. Depois do lançamento, o `aud` estrito e o `token_type` viram
quebra e esperariam a 4.0.

## Performance

- **Boot:** o `claims_request` e as opções novas são conferidos e
  congelados uma vez por provedor.
- **Login (callback):** um HMAC ou um SHA a mais (`at_hash`), uma busca por
  chave a mais (`acr`, `auth_time`); nenhum HTTP novo. Não é caminho quente.
- **Bearer da estratégia `:oidc`:** o único efeito é o `kid` ausente, que lê
  a chave única guardada no `KeySet` na hora da renovação (sem alocar). O
  teste de alocação por request segue igual ao do `:jwt`.
- **Refresh:** uma validação de `id_token` quando o provedor manda um.

## Segurança

- **`HS*` (10.1):** aceito só quando os `algorithms` o listam (o padrão
  segue só assimétrico) e só com o `client_secret` como chave: um `kid` ou
  uma chave `oct` do JWKS nunca entra, então a confusão "chave pública como
  segredo HMAC" que a 0073 evitava segue impossível. O boot recusa `HS*`
  sem `client_secret` e com um segredo menor que o hash (32 bytes para
  `HS256`, 48 e 64 para os outros; 16.19). O boot avisa e o `boto check`
  lista: quem tem o segredo (o provedor e o próprio RP) pode forjar o token.
- **`aud` estrito:** um `id_token` emitido para várias APIs não entra mais
  sem `trusted_audiences`; é o passo 3 da Core.
- **`code` opcional no callback:** não abre nada; o `state` segue
  obrigatório e conferido antes do `error`, como na 0073.
- **`prompt=none`:** o `InteractionRequired` só traz o `return_to` já
  conferido (caminho do mesmo site).
- **`client_secret_jwt`:** assertion com `jti` aleatório,
  `exp` de 60 s e `aud` no `token_endpoint` (9), assinada com o
  `client_secret`; mesma regra de tamanho do segredo do `HS*`.
- **`id_token_hint`** vai na URL do provedor; com `:session`, só o token do
  próprio provedor, nunca o de outro.
- **Refresh:** um `id_token` de outro usuário (`sub` diferente) num refresh
  derruba o refresh e não troca nada na sessão.

## Compatibilidade

As duas gems estão no Unreleased da 3.0, sem versão publicada, então não há
impacto em semver: as linhas do CHANGELOG da 0073 (`boto-rb-oauth2`,
`boto-rb-oidc`, `boto g oidc-login`, avisos do `boto check`) são
reescritas para incluir o que esta proposta acrescenta, sem linha de
"Changed". Mudam, em relação ao código da `main`:

- `aud` com audiência extra não confiável passa a ser recusado.
- O callback gerado ganha `code` opcional e `param :error`; um callback já
  gerado segue funcionando, mas o erro do provedor continua sendo um 422 do
  `code` que falta até ganhar as duas linhas (o guia mostra).
- `token_type` diferente de `Bearer` passa a falhar.

O guia que a 0073 escreveu (`site/guide/oidc.md` e
`site/pt-BR/guide/oidc.md`) ganha: parâmetros por pedido, step-up com
`acr`/`max_age`, login silencioso com `prompt=none`, o parâmetro `claims`,
`HS*` com o `client_secret` e a tabela "O que o Boto confere" da 3.1.3.7.

## Testes planejados

- **Um teste por passo da 3.1.3.7**, com o `FakeProvider` emitindo o token
  errado sob pedido: JWE, `iss` diferente, sem `aud`, `aud` extra não
  confiável (e aceito com `trusted_audiences`), `azp` errado, `alg` fora da
  lista, `none`, `HS256` com o segredo certo e errado, `HS256` com uma chave
  `oct` no JWKS (recusado), expirado, sem `iat`, `nonce` errado, `acr` fora
  dos pedidos, sem `auth_time` com `max_age`, login velho demais.
- `sub` com 256 caracteres e não ASCII; `at_hash` certo, errado e ausente.
- `kid` ausente com uma chave (aceito) e com duas (recusado), no login e no
  bearer.
- Pedido: cada parâmetro na URL; chave desconhecida; `prompt: %w[none
  login]` recusado; `offline_access` acrescenta `consent`; o valor do pedido
  vence o `params:`; `id_token_hint: :session` sem `keep_tokens`.
- Erro: `login_required` com `state` válido levanta `InteractionRequired`
  com o `return_to`; com `state` inválido, `LoginError`. O callback gerado
  recebe `error=login_required` sem `code` e redireciona ao login
  interativo (teste do gerador e e2e com Keycloak).
- Token: `token_type` `bearer` aceito, `mac` recusado; `client_secret_jwt`
  com as claims da 9.
- UserInfo: JSON, JWT assinado, JWT com `iss` errado, JWT cifrado, `sub`
  diferente.
- Refresh: `id_token` com `sub` diferente, `auth_time` diferente e válido
  (substitui o guardado).
- Boot: `claims_request` malformado, `HS*` sem segredo ou com segredo curto.
- **Conformance:** um roteiro (fora da CI, como o benchmark do ORM) que roda
  o login contra o *OpenID Conformance Suite* da OpenID Foundation em
  contêiner, nos perfis Basic RP, Config RP e Form Post RP, e guarda o
  relatório em `docs/`. O e2e com Keycloak da 0073 segue na CI.

## Fora de escopo

- **Implicit e hybrid flows (3.2 e 3.3):** o OAuth 2.0 Security BCP (RFC
  9700) os desaconselha; o Boto segue só com `response_type=code` e não
  certifica os perfis Implicit RP e Hybrid RP.
- **Request objects (6: `request` e `request_uri`):** ficam para uma
  proposta de JAR e PAR (RFC 9101 e 9126), que os substituem na prática.
- **JWE (10.2):** `id_token` e UserInfo cifrados pedem uma dependência
  nova (a `jwt` não decifra); recusados com mensagem clara.
- **Claims agregadas e distribuídas (5.6.2):** `_claim_names` e
  `_claim_sources` ficam no `claims` cru, sem buscar as fontes.
- **Self-Issued OP (7), registro dinâmico e `sector_identifier_uri`
  (8.1):** são de outras especificações ou de provedores.
- **Logout por front-channel e back-channel:** especificações à parte (a
  0073 já deixava de fora).

## Alternativas descartadas

- **Seguir recusando `HS*`:** deixa o Boto fora do Basic RP e de provedores
  que só assinam com o segredo do cliente; com a chave vinda só do
  `client_secret`, o risco que motivou a recusa não existe.
- **Aceitar qualquer audiência extra quando o `azp` bate:** é o que a Core
  manda recusar (3.1.3.7, passo 3).
- **Usar a opção `claims:` para o parâmetro `claims`:** o nome já é o mapa de
  campos do `Identity`; trocar quebraria a 0073 e misturaria duas coisas.
- **`prompt=none` resolvido pelo plugin (refazer o login sozinho):** esconde
  um redirect a mais; o projeto decide no `rescue`.
- **Conformance suite na CI:** a suíte precisa de rede e de um servidor
  próprio pesado; um roteiro com relatório guardado, como o benchmark do
  ORM, basta.
