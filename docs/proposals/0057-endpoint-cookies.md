# 0057: cookies no `Boto::Endpoint` (`get_cookie`, `set_cookie`, `delete_cookie`)

Status: aprovada

## Problema

Um `Boto::Endpoint` não lê nem grava cookies. Só a página do template web
grava (`Boto::Web::PageCookies`, proposta 0052). Com isso, um webapi não
consegue guardar um refresh token num cookie `HttpOnly`, que é o jeito
seguro de manter a sessão de um spa: a alternativa é o `localStorage`, que
qualquer XSS lê. O exemplo `helpdesk` (proposta 0056) precisa disso, e a
proposta 0058 tira os cookies da view e os deixa só no endpoint.

## API pública

```ruby
# apps/tickets/src/endpoints/auth/refresh.rb
class Tickets::Auth::Refresh < Boto::Endpoint
  post "/auth/refresh"
  skip :auth
  returns TokenSchema
  cookie :refresh_token                                                # lido
  sets_cookie :refresh_token, path: "/auth", same_site: :strict        # gravado, com as opções fixas

  def call
    token = get_cookie(:refresh_token) or unauthorized
    pair = Tickets::Sessions::Rotate.call(token:).value!
    set_cookie :refresh_token, pair.refresh, expires: pair.refresh_expires_at
    { access_token: pair.access, expires_in: pair.access_ttl }
  end
end

# apps/tickets/src/endpoints/auth/logout.rb
class Tickets::Auth::Logout < Boto::Endpoint
  post "/auth/logout"
  skip :auth
  status 204
  cookie :refresh_token
  sets_cookie :refresh_token, path: "/auth", same_site: :strict

  def call
    Tickets::Sessions::Revoke.call(token: get_cookie(:refresh_token))
    delete_cookie :refresh_token
  end
end
```

- **`get_cookie(name)`:** o valor do cookie do request, ou `nil`. Aceita
  Symbol ou String.
- **`set_cookie(name, value, **opções)`:** grava o cookie na resposta.
  - **Padrões seguros:** `http_only: true`, `same_site: :lax`,
    `secure: true` fora de development (ou quando o request chegou por
    HTTPS, respeitando `X-Forwarded-Proto`) e `path: "/"`.
  - **Opções:** `path:`, `domain:`, `expires:` (Time), `max_age:`
    (segundos), `same_site:` (`:strict`, `:lax`, `:none`; `:none` exige
    `secure: true`), `http_only:` e `secure:`. Uma opção inválida levanta
    `ArgumentError` na chamada.
  - **Proteção:** recusa o nome do cookie do `:sessions`
    (`_<projeto>_session`), como a página já faz.
- **`delete_cookie(name)`:** expira o cookie, com o `path:` e o `domain:`
  do `sets_cookie`.

- **Declaração:** `cookie :nome` declara um cookie lido; `sets_cookie
  :nome, **opções` declara um gravado, com as opções fixas (`path:`,
  `domain:`, `same_site:`, `http_only:`, `secure:`), validadas no boot. O
  `set_cookie` mescla as opções da chamada (em geral só `expires:` ou
  `max_age:`) sobre as declaradas, e o `delete_cookie` usa o `path:` e o
  `domain:` declarados, que precisam ser os mesmos do `set_cookie`.
- **OpenAPI:** o documento descreve os cookies (`in: cookie` nos
  parâmetros, `Set-Cookie` nos headers da resposta). O cliente TypeScript
  gerado não pede o cookie como argumento: o `fetch` já manda os cookies
  da mesma origem.

`get_cookie` de um cookie não declarado e `set_cookie` de um não declarado
levantam `ArgumentError` no primeiro uso em development e test, e o
`boto check` avisa sobre eles, para o contrato não mentir.

## Estrutura

- `boto-rb` (core): `Boto::Endpoint::Cookies` (as opções e os padrões,
  extraídos de `Boto::Web::PageCookies`), incluído no `Boto::Endpoint`;
  DSL `cookie`/`sets_cookie` em `Endpoint::Dsl`; o OpenAPI e o
  `EndpointRunner` aplicam os `Set-Cookie` na resposta.
- `boto-rb-web`: `Boto::Web::PageCookies` passa a usar o
  `Boto::Endpoint::Cookies` (ou sai, com a 0058).
- `boto-rb-cli`: o cliente TypeScript manda as credenciais nas operações
  com cookie; o `boto check` avisa sobre cookie usado e não declarado.

## Fase do roadmap

2.0.0, com a 0058, antes dos exemplos (0056).

## Performance

- **Boot:** os cookies declarados viram uma lista congelada por endpoint.
- **Request:** sem cookie declarado, nada muda no caminho. Com cookie, o
  `Rack::Request#cookies` só é lido na primeira chamada de `get_cookie`, e
  os `Set-Cookie` são montados uma vez na resposta. O benchmark confirma.

## Segurança

- Padrões `HttpOnly`, `SameSite=Lax` e `Secure` fora de development.
- `SameSite=None` sem `Secure` é recusado, como fazem os navegadores.
- O cookie do `:sessions` não pode ser sobrescrito pelo endpoint.
- Valores de cookie nunca entram no log nem no trace do `:telemetry`
  (o filtro já mascara `cookie`).
- Um endpoint que lê cookie fica exposto a CSRF; o `boto check` avisa
  sobre um endpoint que lê cookie, altera estado e não tem `:csrf`, nem
  `SameSite=Strict` no cookie.

## Compatibilidade

Só acrescenta, mas sai na 2.0.0, junto com a 0058. CHANGELOG em `Added`.

## Testes planejados

- Padrões e cada opção; `same_site: :none` sem `secure` recusado; o cookie
  do `:sessions` recusado; `delete_cookie` expira com o mesmo path.
- `secure` automático por ambiente e por `X-Forwarded-Proto`.
- Ida e volta pela pilha Rack (`Rack::MockRequest`), com `skip :auth`.
- OpenAPI com `in: cookie` e `Set-Cookie`; o cliente com `credentials`.
- `boto check`: cookie não declarado; leitura de cookie sem proteção de CSRF.

## Alternativas descartadas

- **Refresh token no corpo:** o spa teria de guardá-lo onde o JavaScript
  lê.
- **Plugin `:cookies`:** cookie é parte do request e da resposta do
  endpoint, não uma proteção a ligar no projeto.
- **`cookies[:x]` como Hash:** esconde as opções de segurança atrás de uma
  atribuição; os três métodos deixam os padrões visíveis.
