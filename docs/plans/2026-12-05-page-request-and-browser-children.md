# Plano: o filho criado no navegador monta, e a página lê o request (proposta 0052)

Status: concluído

Proposta: [0052](../proposals/0052-mount-children-rendered-in-the-browser.md).

## Objetivo

Duas mudanças na gem `boto-rb-web`:

- Um componente filho que o render do navegador cria passa a montar, pelo
  envelope `mount`.
- A `Boto::PageEndpoint` ganha `env`, `request`, `principal`,
  `set_cookie` e `delete_cookie`, e o `build` passa a aceitar `env:`.

## Fora de escopo

- Request nos componentes (`Boto::Component`).
- `set_cookie` no `Boto::Endpoint`.
- O transporte WebSocket.

## Formato do `mount` (fixo para as tasks 3 e 4)

- **Pedido:**
  ```json
  { "v": 1, "kind": "mount", "view": "<snapshot>", "changed": {},
    "path": ["stock-badge:7"], "inputs": { "product_id": 7, "stock": 12 } }
  ```
  - `path` não pode ser vazio;
  - não tem `component`;
  - `inputs` é obrigatório.
- **Resposta:**
  ```json
  { "v": 1, "kind": "mounted", "html": "<stock-badge data-component=… data-path=… data-snapshot=… data-inputs=…>…</stock-badge>" }
  ```
  É o `Renderer#render_child` do filho, com a mesma tag, o mesmo
  `data-path` e os atributos que a casca não tem.
- **Erros:** os do protocolo:
  - 400 `invalid_snapshot` para um caminho que o template não tem;
  - 422 `invalid_input` para um input com tipo errado.

## Tasks

### 1. A página com o request (unidade)

- **Objetivo:**
  - Na `Boto::PageEndpoint`:
    - `env` (o padrão é um Hash vazio congelado);
    - `request`, um `Rack::Request` criado só na primeira leitura;
    - `principal` (`env[Boto::Endpoint::PRINCIPAL_KEY]`);
    - `set_cookie(name, value, **options)` e `delete_cookie(name, **options)`.
  - O método interno `attach_request(env)` grava o env e devolve `self`.
  - `build(env: EMPTY_ENV, **attrs)` grava o env antes do `mount`.
  - `param`/`state` chamado `env` dá `ArgumentError` na declaração.
  - `Boto::Web::PageCookies`:
    - guarda as gravações no próprio env (chave `boto.web.cookies`), para a
      resposta lê-las;
    - `PageCookies.apply(env, headers)` escreve os `set-cookie` com
      `Rack::Utils.set_cookie_header!` e `delete_cookie_header!`;
    - padrões: `http_only: true`, `same_site: :lax`, `path: "/"` e
      `secure: Rack::Request.new(env).ssl?`;
    - recusa o nome do cookie do `:sessions` do projeto. O nome sai de
      `_<projeto>_session`; quando o plugin está ligado, a chave do plugin
      vence.
- **Arquivos:**
  - `gems/boto-rb-web/lib/boto/page_endpoint.rb`;
  - `gems/boto-rb-web/lib/boto/web/page_cookies.rb`;
  - `gems/boto-rb-web/test/boto/page_endpoint_test.rb`;
  - `gems/boto-rb-web/test/boto/web/page_cookies_test.rb`.
- **Testes:**
  - `build(env:)` com cookie lido no `mount`;
  - sem `env:`, o request vem vazio e o `principal` é `nil`;
  - `principal` lido do env;
  - os padrões do cookie, com e sem HTTPS;
  - `delete_cookie` expira o cookie;
  - o nome da sessão é recusado;
  - `env` como param ou state é recusado.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb-web && bundle exec rake test`.

### 2. O request pela pilha (GET da página e ações)

- **Objetivo:**
  - `PageRoute#page_response` chama `build(env:, **args)` e aplica o
    `PageCookies` aos headers da resposta HTML.
  - `action_response` chama `dispatcher.call(envelope, env:)` e aplica o
    `PageCookies` à resposta JSON.
  - `Dispatcher#call(envelope, env: EMPTY_ENV)`:
    - grava o env só na página (`attach_request`), depois do `ViewLoader`;
    - os filhos não recebem o env.
  - O snapshot não guarda o env.
- **Arquivos:**
  - `gems/boto-rb-web/lib/boto/web/page_route.rb`;
  - `gems/boto-rb-web/lib/boto/web/dispatcher.rb`;
  - `gems/boto-rb-web/test/boto/web/dispatcher_test.rb`;
  - um teste de pilha novo, `gems/boto-rb-web/test/boto/web/page_request_test.rb`,
    no estilo do `app_test.rb`, com `Rack::MockRequest`.
- **Testes:**
  - o `mount` lê um cookie no GET;
  - com `:sessions`, uma ação grava na sessão e a página seguinte a lê;
  - `set_cookie` sai no `set-cookie` do HTML e do JSON;
  - um filho do dispatcher não tem env;
  - o snapshot é igual com e sem env.
- **Dependências:** 1.
- **Comando:** `cd gems/boto-rb-web && bundle exec rake test`.

### 3. O envelope `mount` no servidor

- **Objetivo:**
  - `Protocol`:
    - o `KINDS` ganha `mount`;
    - o `mount` exige `path` não vazio e `inputs` como objeto, e dispensa o
      `component`;
    - entra `Protocol.mounted(html)`;
    - o comentário do topo descreve o pedido e a resposta.
  - `Dispatcher`, no caso `mount`:
    1. carrega a página pelo `ViewLoader`;
    2. acha a classe por `ChildPath#class_at`;
    3. converte os inputs com `Snapshot::Inputs.coerce`, ignorando as chaves
       não declaradas;
    4. devolve `[200, Protocol.mounted(renderer.render_child(...))]`, com a
       tag e o `data-path` do último segmento.
  - Confira a assinatura de `render_child` e de onde vem a tag
    (`segment.rpartition(":").first`).
- **Arquivos:**
  - `gems/boto-rb-web/lib/boto/web/protocol.rb`;
  - `gems/boto-rb-web/lib/boto/web/dispatcher.rb`;
  - `gems/boto-rb-web/test/boto/web/protocol_test.rb`;
  - `gems/boto-rb-web/test/boto/web/dispatcher_test.rb`.
- **Testes:**
  - o filho monta com snapshot que carrega de volta;
  - um caminho fora do template dá 400;
  - um seletor fora do registry dá 400;
  - um input não declarado é ignorado;
  - um input com tipo errado dá 422;
  - `path` vazio dá 400.
- **Dependências:** 2, porque mexe no mesmo `dispatcher.rb`.
- **Comando:** `cd gems/boto-rb-web && bundle exec rake test`.

### 4. O runtime monta a casca

- **Objetivo:**
  - Em `net/protocol.js`, `mountEnvelope({ view, path, inputs })`.
  - Em `runtime/component.js`, `mountNewChildren(root, runtime)`, no mesmo
    microtask do `syncChildInputs`. Para cada filho direto
    (`ownerOf(el) === root`) com `data-component` e sem `data-snapshot`, que
    ainda não foi pedido (marcar num `WeakSet`):
    - manda o envelope `mount` pela `runtime.send`, com o token da view;
    - troca a casca pelo `html` recebido (template + `replaceWith`);
    - chama `runtime.mount(novo)`.
  - Os cliques guardados antes do mount (`holdEarlyEvents`) precisam seguir
    valendo para o elemento novo. Confira em `events.js` como o `earlyTarget`
    acha a raiz.
  - O tamanho cabe no `scripts/size.js` (15 KB em gzip).
- **Arquivos:**
  - `gems/boto-rb-web/assets/boto-web/net/protocol.js`;
  - `gems/boto-rb-web/assets/boto-web/runtime/component.js`, e o
    `runtime.js` se precisar;
  - `gems/boto-rb-web/test/js/runtime/new_children.test.js`.
- **Testes (node --test, com o transporte falso dos testes existentes):**
  - uma casca sem snapshot gera um `mount` e é trocada e montada;
  - um filho com snapshot não gera nada;
  - dois morphs seguidos não pedem a mesma casca duas vezes.
- **Dependências:** nenhuma de código, porque o formato está acima. Pode rodar
  junto com a 1.
- **Comando:** `cd gems/boto-rb-web && npm test && node scripts/size.js`.

### 5. E2e, site, CHANGELOG e spike

- **Objetivo:**
  - Fixture `shop`:
    - uma página em que adicionar um item cria uma linha com um filho, que
      monta e responde a um clique;
    - uma ação que grava um cookie, lido pelo `mount` depois do reload.
  - Duas specs do Playwright.
  - O guia de views, nas duas línguas: a seção "Request, sessão e cookies",
    o aviso de que state não é segredo e o filho criado no navegador.
  - O CHANGELOG em `Added` e `Fixed`.
  - No spike `loja`, o selo de estoque da linha nova aparece.
- **Dependências:** 2, 3 e 4.
- **Comando:**
  - `cd gems/boto-rb-web && npx playwright test`;
  - a prova do site.

## Fechamento

- Suíte da gem web com e sem YJIT, `npm test` e o e2e.
- Os benchmarks `web_page` e `web_action` contra o `main` de antes.
- O `sync-claude-context`.

## Notas da execução

- **Casca preenchida no lugar:** o runtime não troca a casca por um
  elemento novo. Ele grava o `data-snapshot` e o conteúdo na própria casca,
  e assim os atributos que o pai renderizou e os cliques guardados ficam com
  ela. Os filhos novos vão em paralelo (`Promise.all`).
- **Input obrigatório no `mount`:** um input faltando ou com `null` dá 422
  `invalid_input`, e não o `ArgumentError` do `build`.
- **Nome do cookie da sessão:** o `:sessions` grava o nome em
  `env["boto.session.cookie"]`, e o `PageCookies` o recusa no `set` e no
  `delete`.
- **Benchmark contra o `375a947`, com YJIT e 3 rodadas:**

  | Cenário | Métrica | Antes | Depois |
  |---|---|---|---|
  | `web_page` | req/s | 19.718,9 | 19.806,5 |
  | `web_page` | p99 | 4,42 ms | 4,35 ms |
  | `web_page` | alocações | 173,0 | 173,0 |
  | `web_action` | req/s | 12.192,2 | 12.220,5 |
  | `web_action` | p99 | 7,01 ms | 6,95 ms |
  | `web_action` | alocações | 283,0 | 283,01 |

  O 283,01 é ruído de medição: é um objeto em cem requests.
- **Spike `loja`:** um produto cadastrado no navegador mostra o selo de
  estoque, e o `+5` dele funciona.
