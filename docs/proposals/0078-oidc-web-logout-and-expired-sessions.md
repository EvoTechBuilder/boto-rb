# 0078: Logout e sessão expirada no projeto web com OIDC

Status: aprovada (2026-12-19). Plano: [2026-12-19-oidc-web-logout-and-expired-sessions](../plans/2026-12-19-oidc-web-logout-and-expired-sessions.md). Emenda a [0073](0073-oidc.md) e a
[0077](0077-oidc-core-conformance.md), e toca a [0065](0065-endpoint-redirect.md)
(redirect) e a [0050](0050-components-and-web-template.md) (runtime da
`boto-rb-web`).

## Problema

Um spike (fora do git) montou um projeto `web` com o `:oidc` contra um
Keycloak local, seguindo o guia: `boto new`, `boto add web painel`,
`boto g oidc-login painel corp`, `:auth, strategy: :oidc`, um componente no
layout com o usuário vindo de `/me` e um botão de sair. O login, a sessão e
as ações da view funcionam. Quatro coisas quebram, todas com a configuração
padrão do template `web`:

1. **O usuário não consegue sair.** O logout é um formulário `POST /logout`
   (com o `authenticity_token`), e o endpoint responde 303 para o
   `end_session_endpoint` do provedor. O `form-action 'self'` do
   `:secure_headers` vale também para o redirect de um envio de formulário:
   o navegador bloqueia a navegação (`Sending form data to ... violates the
   following Content Security Policy directive: "form-action 'self'"`). A
   sessão local até é limpa, mas a do provedor não: a próxima visita vai a
   `/login/corp`, o provedor loga de novo sem pedir senha, e o usuário volta
   logado.
2. **Uma ação com a sessão expirada fica muda.** O guia promete `401` com
   `X-Boto-Login`, que o runtime segue até o login. Mas o token CSRF da
   página pertence à sessão antiga, e o `:csrf` (global, antes do roteamento)
   recusa antes do `:auth`: a resposta é
   `403 {"detail":"invalid CSRF token"}`, sem `X-Boto-Login`, e o clique não
   faz nada visível. Vale para qualquer login por sessão (o `kitchen` tem o
   mesmo caminho), não só para o OIDC.
3. **O logout gerado não pode ser chamado por um formulário.** O
   `boto g oidc-login` escreve `delete "/logout"`. Um formulário HTML só manda
   `GET` e `POST`, e o Boto não tem `_method`: o botão de sair responde `405`.
4. **`boto check` falha num projeto que segue o guia.** O guia lê `issuer`,
   `client_id` e `redirect_uri` com `plugin.env.fetch("...")`. O check avalia
   a configuração de `production` (para conferir as gems dos plugins e os
   `weakened_options`), que não lê o `.env.development.local`, e para com
   `apps/painel/config could not be evaluated: key not found: "CORP_ISSUER"`.
   Só os segredos aceitam lambda, e o mesmo acontece com qualquer plugin cuja
   opção leia o env ao configurar. Na CI de uma aplicação real, as variáveis
   de produção não existem.

## API pública

Nada muda no código que o usuário escreve para os itens 1 e 2. O item 3 muda
o que o gerador escreve; o item 4, o que o `boto check` faz.

### 1. Redirect externo depois de um formulário

`redirect_to` com um objeto externo (`Boto::OAuth2::ExternalUrl`, o que o
`oidc.sign_out` devolve) num request que altera estado (`POST`, `PUT`,
`PATCH`, `DELETE`) e prefere HTML (`Boto::App::HtmlPreference`) responde uma
página de saída no lugar do 303:

```text
HTTP/1.1 200 OK
content-type: text/html; charset=utf-8
cache-control: no-store
set-cookie: _painel_session=...      (os do endpoint seguem aqui, como no 303)

<!DOCTYPE html>
<meta http-equiv="refresh" content="0; url=https://sso.loja.com/.../logout?client_id=...">
<a href="https://sso.loja.com/.../logout?client_id=...">Continue</a>
```

O `meta refresh` é uma navegação comum, que o `form-action` não governa, e
não precisa de script (vale com o `script-src 'self'` do padrão). O endpoint
gerado não muda:

```ruby
class Painel::Sessions::Destroy < Boto::Endpoint
  post "/logout"
  redirects

  def call = redirect_to oidc.sign_out(provider: principal&.fetch(:provider, nil), return_to: "/")
end
```
{: data-file="apps/painel/src/endpoints/sessions/destroy.rb" }

- `GET`, `HEAD`, um request que prefere JSON e o redirect para um caminho do
  site seguem com o status de sempre (303, 302...).
- A URL vem do objeto, que já decidiu que ela é permitida; a página só a
  escapa (`CGI.escapeHTML`) no atributo e no link.
- O OpenAPI não muda: o `303` com `x-boto-redirect` continua descrevendo o
  endpoint. O `200` da página de saída é uma resposta ao navegador, como a
  `Boto::Web::ErrorPage`.

### 2. Sessão sem token CSRF

Quando a sessão não tem token CSRF (expirou, foi limpa noutra aba ou é nova),
o `403` do `:csrf` passa a levar `X-Boto-Csrf: session`:

```text
HTTP/1.1 403 Forbidden
content-type: application/problem+json
x-boto-csrf: session

{"type":"about:blank","title":"Forbidden","status":403,"detail":"invalid CSRF token"}
```

O runtime da `boto-rb-web` trata esse `403` numa ação (`POST <base>/_boto/web`)
como uma página vencida: recarrega a página (`location.reload()`). O `GET` da
página passa pelo `:auth`; sem login, ele dá o 303 para
`login_path?return_to=<a página>`, como na primeira visita. Com login (a
sessão é nova, mas válida), a página volta com um token novo.

- Um token errado numa sessão que tem token segue `403` sem o header: é o
  caso do ataque, e nada muda para ele.
- O runtime só recarrega uma página carregada há mais de 10 s
  (`performance.now()`): uma página nova já recebeu o token, então perdê-lo
  logo depois é um navegador que recusa o cookie da sessão, e a ação falha
  como hoje, sem laço. (Na implementação, o limite por `sessionStorage` do
  primeiro desenho estourou o orçamento do runtime, que subiu de 16 KB para
  17 KB para caber esta versão.)
- O header não revela nada novo: quem mandou o request sabe que não mandou
  cookie de sessão válido.

### 3. Logout gerado com `POST`

O `boto g oidc-login` passa a escrever `post "/logout"` (exemplo acima), e o
teste gerado chama a rota com `POST`. O guia mostra o botão de sair:

```erb
<form method="post" action="/logout">
  <input type="hidden" name="authenticity_token" [attr.value]="csrf_token">
  <button type="submit">Sair</button>
</form>
```
{: data-file="apps/painel/src/views/_components/current_user.html.erb" }

O `:csrf` confere o `POST` como conferia o `DELETE`.

### 4. `boto check` sem as variáveis de produção

O check avalia a configuração de `production` com um env que completa as
chaves ausentes com as dos arquivos `.env*` de `development` do projeto.
Quando uma chave só existe lá, ele avisa, sem falhar, um arquivo por aviso em
`warnings/`, como os outros:

```text
warning: apps/painel/config reads CORP_ISSUER, CORP_CLIENT_ID, CORP_REDIRECT_URI, which production does not set
here; checked with the values of development's .env files.
```

Uma chave que não existe em nenhum dos dois segue falhando, com uma dica:

```text
apps/painel/config could not be evaluated: key not found: "CORP_ISSUER". Set it, or read it in a lambda
(-> { plugin.env.fetch("CORP_ISSUER") }) where the option accepts one.
```

O `boto openapi` e o `boto client` não mudam: já montam o app em
`development` sem subir os plugins.

## Estrutura

- `gems/boto-rb/lib/boto/http/app/response_builder.rb`: `redirect_response`
  escolhe entre o 303 e a página de saída.
- `gems/boto-rb/lib/boto/http/app/exit_page.rb` (novo):
  `Boto::App::ExitPage.response(url, headers)`, o HTML e os headers da
  página de saída (constantes congeladas; só a URL escapada é montada).
- `gems/boto-rb-security/lib/boto/plugins/csrf.rb`: o `forbidden` do token
  acrescenta `x-boto-csrf: session` quando `session_token(env)` é `nil`.
- `gems/boto-rb-web/assets/boto-web/net/transport.js`: no `send`, depois
  do `leaveForLogin`: o 403 com o header recarrega a página e a recusa segue
  o caminho de sempre (`ProtocolError`). O orçamento em gzip
  (`scripts/size.js`) passou a 17 KB.
- `gems/boto-rb-cli/lib/boto/cli/generators/oidc_login_blueprint.rb` e o
  template do `destroy` e do teste: `post`.
- `gems/boto-rb-cli/lib/boto/cli/gemfiles/gem_check.rb` e
  `commands/check.rb`: a avaliação de `production` com o env completado
  (`Boto::Boot#configuration` ganha `env:`, um `Boto::Env` injetável; hoje
  ele monta o env pelo `env_name`) e o aviso `warnings/env_fallback.rb`.
- `site/guide/oidc.md` e `site/pt-BR/guide/oidc.md`: o botão de sair, o
  `post`, o que acontece numa ação com a sessão expirada e o check.
  `site/guide/views.md` (e o pt-BR): o `403` com `X-Boto-Csrf: session`.

## Fase do roadmap

3.x, como correção da 0073/0077 que o beta precisa antes de um serviço real
com login: 3.1.0.

## Performance

- **Redirect:** o caminho de sempre ganha uma comparação (`redirect.external`,
  que já existe) antes do método e do `Accept`, que só são lidos num redirect
  externo. A página de saída aloca a URL escapada e o corpo; ela acontece
  uma vez por logout, fora do caminho quente.
- **CSRF:** só a resposta `403` muda; o request aceito não aloca nada a mais.
- **Runtime:** nada por ação aceita; o relógio só é lido num 403 com o
  header.
- **Check:** um `Boto::Env` a mais por projeto, no CLI.
- Testes de alocação: o redirect interno e o externo de um `GET` mantêm a
  contagem de hoje.

## Segurança

- **Página de saída:** não abre redirect novo. Só um objeto com
  `boto_redirect_location` chega lá (o `ExternalUrl`, que já confere a URL),
  e uma String externa segue recusada pelo `redirect_to`. A URL é escapada no
  HTML; a página tem `cache-control: no-store` e os headers do
  `:secure_headers` (o CSP padrão não bloqueia o `meta refresh`). O
  `form-action 'self'` continua no padrão, sem abrir a origem do provedor.
- **CSRF:** a decisão não muda (sem token na sessão, recusa). O header só
  muda o que o runtime faz depois da recusa: um `GET` da mesma página, que
  não altera estado.
- **Check:** os valores de `development` só servem para avaliar a
  configuração no CLI; nada é gravado e o aviso cita só os nomes das chaves,
  nunca os valores.

## Compatibilidade

- Minor (3.1.0). Um teste de aplicação que espera `303` de um `POST` com
  redirect externo e `Accept: text/html` passa a receber `200`; com
  `Accept: application/json` ou sem `text/html`, nada muda.
- Projetos já gerados mantêm o `delete "/logout"`: o CHANGELOG diz como
  trocar para `post` (a rota e o teste).
- CHANGELOG, seção `Unreleased`:
  - Changed: redirect externo depois de um formulário vira a página de saída;
    `boto g oidc-login` gera o logout com `POST`.
  - Added: `X-Boto-Csrf: session` no 403 do `:csrf` e o recarregamento do
    runtime; o aviso do check sobre variáveis só de development.
  - Fixed: o logout com `end_session_endpoint` num projeto web com
    `:secure_headers`; `boto check` num projeto que lê o env ao configurar.

## Testes planejados

- **Core:** `redirect_to(ExternalUrl)` num `POST` com `Accept: text/html` dá
  200 com o `meta refresh` e o link escapados, `no-store` e os `Set-Cookie`
  do endpoint; num `GET`, num `POST` que prefere JSON e para um caminho do
  site, o 303 de sempre; uma URL com `"`, `<` e `&` sai escapada; alocação
  do redirect de um `GET` igual à de hoje.
- **CSRF:** sessão sem token dá 403 com `x-boto-csrf: session`; sessão com
  token e token errado dá 403 sem o header; `Origin` divergente sem o header.
- **Runtime (JS):** 403 com o header recarrega; numa página carregada há
  10 s ou menos não recarrega; 403 sem o header e 401 com `X-Boto-Login`
  seguem como hoje. E2E com Playwright: sessão limpa, clique numa ação, a
  página vai para o login.
- **Gerador:** o `destroy` gerado tem `post "/logout"` e o teste usa `POST`.
- **Check:** chave só no `.env.development.local` avisa, cita a chave sem o
  valor e não falha; chave ausente em todos falha com a dica; projeto sem
  `plugin.env` não avisa.
- **Integração (Keycloak da CI):** login, `POST /logout` com o
  `end_session_endpoint`, e o próximo `GET /` pede a senha de novo.

## Fora de escopo

- `_method` (method override) para formulários HTML.
- Logout por *front-channel* ou *back-channel* (OIDC Front-Channel e
  Back-Channel Logout).
- `id_token_hint` sem `keep_tokens` (guardar só o `id_token` na sessão): sem
  ele, o Keycloak pede confirmação do logout, como o guia já diz.

## Alternativas descartadas

- **Pôr a origem do provedor no `form-action`:** acopla o `:secure_headers`
  ao `:oidc`, a origem do `end_session_endpoint` só existe depois do
  discovery, e o CSP fica mais aberto.
- **Logout por `GET` (um link):** qualquer página ou imagem poderia deslogar
  o usuário.
- **Ação da view com `browser.navigate` para a URL do provedor:** só serve à
  `boto-rb-web`, e o `navigate` aceita apenas caminhos do site.
- **`:csrf` deixar passar o request sem token na sessão para o `:auth`
  decidir:** um endpoint com `skip :auth` ficaria sem CSRF.
- **Lambda em `issuer`, `client_id` e `redirect_uri` do `:oidc`:** resolve só
  o `:oidc`; o `ProviderConfig` usa essas opções ao configurar (issuer,
  `weakened_options`), e o check deixaria de vê-las.
- **O check avaliar só `development`:** perderia os plugins que só o
  `config/environments/production/plugins.rb` declara.
