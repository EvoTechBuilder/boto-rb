# 0065: redirect no endpoint

Status: aprovada

## Problema

Um endpoint não tem como responder com redirect (`303 See Other` com
`Location`). Num projeto `web`, o formulário que faz login, logout ou cria
algo segue o padrão POST, redirect e GET: o navegador envia o formulário e
volta com GET para a próxima página, sem reenviar o POST no reload. Hoje o
`POST /login` do exemplo `kitchen` (proposta 0064) só consegue responder JSON,
e quem faz login vê uma página de JSON.

O core já tem a peça interna: um endpoint que devolve um
`Boto::App::RackResponse` passa direto pelo `ResponseBuilder` (e pela view,
num projeto `web`), com os cookies aplicados. Falta a API pública, a
validação contra open redirect e o contrato no OpenAPI.

## API pública

```ruby
# apps/kitchen/src/endpoints/login/create.rb
class Kitchen::Login::Create < Boto::Endpoint
  post "/login"
  skip :auth
  body Kitchen::LoginInputSchema
  redirects

  def call(body:)
    result = Kitchen::Login::Authenticate.call(body, demo_enabled: Kitchen::Demo::Accounts.enabled?(app.env))
    return redirect_to("/login?failed=1") if result.failure?

    env["rack.session"][Kitchen::Middlewares::Auth::SessionUser::USER_KEY] = result.value.id
    redirect_to "/board"
  end
end
```

- **`redirects`** (DSL de classe, sem argumentos): declara que o endpoint
  pode responder com redirect. Entra no OpenAPI como a resposta `303` com o
  header `Location`. Combina com `returns` (o endpoint pode devolver o
  valor em um caso e o redirect em outro) e é recusado junto com `events`.
- **`redirect_to(path, status: 303)`** (método de instância): devolve a
  resposta de redirect, que o `call` retorna. Os `Set-Cookie` do endpoint
  (`set_cookie`, a sessão do `:sessions`) vão nela.
  - `status:` aceita `302`, `303`, `307` e `308`; outro valor levanta
    `ArgumentError`.
  - `path` precisa ser um caminho do mesmo site: começa com `/`, não com
    `//` nem `/\`, e não tem caractere de controle. Uma URL absoluta ou um
    caminho fora dessa regra levanta `ArgumentError` (é erro de programação,
    como o `browser.navigate` da proposta 0058 já faz).
  - Sem `redirects` na classe, chamar `redirect_to` levanta `ArgumentError`
    em development e test (com a linha `redirects` a acrescentar), como o
    cookie não declarado (proposta 0057); em produção, responde o redirect.
  - O `SCRIPT_NAME` (o prefixo do gateway, `/<projeto>`) entra no `Location`
    sozinho, como no `asset_path`: o endpoint escreve `/board`.

### Chamado no mesmo processo

O `call_endpoint` de uma view e o `Builder#invoke` recebem o redirect como
um valor `Boto::Endpoint::Redirect` (`location`, `status`), sem seguir. A
view decide o que fazer, por exemplo `browser.navigate(result.location)`.

### O cliente TypeScript

O `boto client` trata a resposta `303` como uma resposta sem corpo: a
operação devolve `{ redirect: location }` quando o servidor redireciona.
Um `fetch` segue o redirect sozinho, então o cliente pede
`redirect: "manual"` só nas operações com `redirects`.

## Estrutura

Na gem `boto-rb`:

- `lib/boto/endpoint/endpoint/dsl/responses.rb`: `redirects` e
  `redirects?`.
- `lib/boto/endpoint/endpoint/redirect.rb`: `Boto::Endpoint::Redirect`
  (`Data` com `location` e `status`), a validação do caminho e o
  `redirect_to`.
- `lib/boto/http/app/response_builder.rb`: um `Redirect` vira a tripla
  `[status, { "location" => ... }, []]`, com o `SCRIPT_NAME`.
- `lib/boto/openapi/operation.rb`: a resposta `303` com `Location` e
  `x-boto-redirect: true`.

Na gem `boto-rb-cli`: o gerador do cliente TypeScript (`redirect: "manual"`
e o tipo de retorno). Na `boto-rb-web`: o `call_endpoint` devolve o
`Redirect` sem seguir.

Site, nas duas línguas: `guide/endpoints.md` (seção nova "Redirect"),
`guide/views.md` (o formulário com POST, redirect e GET e o `Redirect` no
`call_endpoint`) e a referência do endpoint.

## Fase do roadmap

2.x. Desbloqueia o login do exemplo `kitchen` (proposta 0064), como a 0063
desbloqueou o admin da clinic-api.

## Performance

- **Boot:** `redirects` é um flag da classe, lido ao montar o OpenAPI e a
  validação.
- **Por request:** nada muda nos endpoints sem redirect. O `ResponseBuilder`
  ganha um `is_a?(Redirect)` ao lado do `is_a?(RackResponse)` que já existe.
  O endpoint que redireciona aloca um `Data` congelado e um Hash de header
  por resposta.

## Segurança

- **Open redirect:** a defesa é o caminho relativo obrigatório. Um
  `redirect_to(params[:return_to])` com `//evil.example` ou
  `https://evil.example` levanta em vez de mandar o usuário para fora do
  site. Redirect para outro host fica de fora (veja as alternativas).
- **Header injection:** caractere de controle (CR, LF) no caminho é
  recusado.
- **CSRF:** nada muda; o POST do formulário passa pelo `:csrf` como antes.
- **Cookies:** o redirect leva os `Set-Cookie` do endpoint e da sessão,
  pelo mesmo caminho do erro e do sucesso (`with_cookies`).

## Compatibilidade

Minor: API nova, nada removido. CHANGELOG em `Added`: `boto-rb`
(`redirects` e `redirect_to`), `boto-rb-cli` (o cliente com redirect) e
`boto-rb-web` (o `Redirect` no `call_endpoint`).

## Testes planejados

- `boto-rb`:
  - `redirect_to` responde 303 com `Location`, e cada status aceito;
  - status fora da lista, URL absoluta, `//host`, `/\host` e CR/LF levantam;
  - sem `redirects`, levanta em test e responde em production;
  - o `Set-Cookie` vai no redirect;
  - o `SCRIPT_NAME` entra no `Location`;
  - num endpoint com view e `Accept: text/html`, o redirect passa direto;
  - `redirects` com `events` é recusado;
  - o OpenAPI tem a resposta 303 com `Location`.
- `boto-rb-cli`: o cliente gerado de uma operação com `redirects`.
- `boto-rb-web`: o `call_endpoint` devolve o `Redirect`.
- Benchmark: o caminho de um endpoint sem redirect não muda.

## Alternativas descartadas

- **Documentar o `Boto::App::RackResponse` como API pública:** sem validação
  do caminho (open redirect) e sem contrato no OpenAPI.
- **Redirect por exceção (`raise Redirect`):** exceção no caminho normal, que
  a rule de performance proíbe.
- **Redirect para outro host com uma lista de hosts permitidos:** nenhum caso
  hoje; entra numa proposta própria quando aparecer.
- **O `call_endpoint` seguir o redirect sozinho com `browser.navigate`:** a
  view perde a decisão (por exemplo, mostrar uma mensagem antes de sair).
- **Login como ação da view:** a senha viraria `state`, que viaja no snapshot
  assinado e não cifrado, e o `boto check` avisa contra isso.
