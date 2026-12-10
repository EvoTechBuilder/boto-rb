# 0068: o caminho do cookie segue o prefixo do projeto

Status: aprovada

## Problema

Um endpoint declara o caminho do cookie pela rota que ele enxerga. O refresh
token do `helpdesk` é um exemplo:

```ruby
sets_cookie :refresh_token, path: "/auth", same_site: :strict
```

Só que o navegador nem sempre chama o projeto pela raiz:

- **Gateway:** o gateway monta o projeto em `/<projeto>` e passa esse
  prefixo no `SCRIPT_NAME`. O navegador chama `/tickets/auth/refresh`.
- **Proxy do Vite** (`boto run` com um spa): o proxy tira o prefixo
  `/<ref>` antes de repassar. O projeto nunca vê o prefixo, mas o navegador
  chamou `/tickets/auth/refresh`.

Nos dois casos, o cookie sai com `path=/auth`, e o navegador não o manda para
`/tickets/auth/refresh`. O console do `helpdesk` perde a sessão a cada reload
e quando o access token expira.

O `redirect_to` (proposta 0065) já resolve o mesmo problema para o
`Location`: o `ResponseBuilder` põe o `SCRIPT_NAME` na frente. Os cookies
ficaram de fora.

## API pública

Nada muda na declaração. O endpoint continua escrevendo o caminho que ele
enxerga:

```ruby
# examples/helpdesk/apps/tickets/src/endpoints/auth/login.rb
sets_cookie :refresh_token, path: "/auth", same_site: :strict, http_only: true
```

O que muda é o `Set-Cookie`:

| Quem chama | `SCRIPT_NAME` | `Set-Cookie` |
|---|---|---|
| Direto no projeto | `""` | `path=/auth` (como hoje) |
| Pelo gateway | `/tickets` | `path=/tickets/auth` |
| Pelo proxy do Vite | `""` no projeto | `path=/auth`, que o proxy reescreve para `/tickets/auth` |

- **No core:** o `path` de um cookie do endpoint (`set_cookie` e
  `delete_cookie`) ganha o `SCRIPT_NAME` na frente, como o `Location` do
  redirect. O caminho padrão `/` vira `/<prefixo>/`.
- **No `vite.config.ts` gerado do spa:** o proxy de cada ref acrescenta o
  prefixo ao `path` dos `Set-Cookie` da resposta, pelo evento `proxyRes`. Um
  `path=/` vira `path=/tickets/`, e um `path=/auth` vira `path=/tickets/auth`.

## Estrutura

- **`boto-rb`:**
  - `lib/boto/endpoint/endpoint/cookies.rb`: o `Cookies.apply(env, headers)`
    prefixa o `path` com o `SCRIPT_NAME` do request ao escrever;
  - a fila não muda, e as opções declaradas continuam como foram escritas.
- **`boto-rb-cli`:**
  - `templates/spa/vite.config.ts`: um `configure` no proxy de cada prefixo
    reescreve o `path=` dos `set-cookie`;
  - os spas já gerados recebem a mudança à mão. O CHANGELOG mostra o trecho.
- **`examples/helpdesk`:** o `vite.config.ts` do `console` com o trecho
  novo.
- **Fora daqui:** o cookie do `:sessions` (`boto-rb-security`) e o
  `RequestCookies` da `boto-rb-web`. Os dois usam `path=/`, e uma sessão
  inteira por domínio é o que se espera deles. Ficam como estão.

## Fase do roadmap

2.x, puxada pelos exemplos (proposta 0056), como a 0065, a 0066 e a 0067.

## Performance

- Só um request que escreve cookie paga a mudança: uma concatenação de
  string por cookie.
- Sem `SCRIPT_NAME`, nada é alocado a mais.
- O caminho de um request sem cookie não muda.

## Segurança

- **Mais restrito, não menos:** um cookie com `path=/auth` atrás do gateway
  passa a valer só em `/tickets/auth`, e não em todo o domínio. Hoje ele
  simplesmente não funciona; quem o contornasse com `path: "/"` o mandaria a
  todos os projetos do domínio.
- **Origem do prefixo:** o `SCRIPT_NAME` vem do servidor e do gateway, nunca
  do cliente.
- **Proxy do Vite:** ele só existe em development, e só reescreve o `path`;
  `HttpOnly`, `Secure` e `SameSite` ficam como vieram.

## Compatibilidade

- **Semver:** minor.
- **O que muda:**
  - um projeto servido atrás de um gateway que hoje grava cookie com `path`
    sem o prefixo passa a gravar com ele;
  - um cookie antigo, com o caminho velho, continua no navegador até expirar.
- **CHANGELOG:**
  - em `Changed`, o `path` do `Set-Cookie` com o `SCRIPT_NAME`;
  - em `Added`, o proxy do spa reescreve o caminho, com o trecho para spas já
    gerados.

## Testes planejados

- **`boto-rb`:**
  - sem `SCRIPT_NAME`, o `Set-Cookie` sai como hoje;
  - com `/tickets`, `path=/tickets/auth`;
  - o caminho padrão sai como `/tickets/`;
  - o `delete_cookie` usa o mesmo caminho do `set_cookie`;
  - um redirect com cookie leva os dois prefixados.
- **`boto-rb-cli`:**
  - o `vite.config.ts` gerado tem o `configure` que reescreve o `path`;
  - o comportamento do proxy é conferido com `curl` no `helpdesk` (abaixo),
    porque o `vite.config.ts` não carrega fora do Vite.
- **`helpdesk`:** pelo proxy do console, o login grava `path=/tickets/auth`
  e o refresh responde 200; no navegador, o console mantém a sessão depois
  do reload, com `boto run`.

## Alternativas descartadas

- **`path: "/"` no exemplo:** funciona, mas manda o refresh token a todo
  projeto do domínio, e o exemplo deixa de mostrar o recorte por caminho.
- **`cookiePathRewrite` do http-proxy:** só troca caminhos exatos ou todos
  por um valor fixo; não prefixa.
- **O proxy do Vite passar o prefixo como `SCRIPT_NAME`:** o projeto teria de
  entender o prefixo também nas rotas, e o proxy deixaria de ser
  transparente.
- **Prefixar o cookie do `:sessions`:** uma sessão por domínio é o
  comportamento esperado do plugin, e mudar isso trocaria a sessão de quem já
  está logado.
