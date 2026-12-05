# 0052: o filho criado no navegador monta, e a página lê o request

Status: aprovada

Esta proposta tem duas partes, que mexem nas mesmas peças (o `Dispatcher` e
a `PageRoute`):

1. o componente filho que o render do navegador cria passa a montar;
2. a `Boto::PageEndpoint` passa a ter o request do navegador (cookies,
   headers, sessão, principal), como o `Boto::Endpoint`.

## Problema

### O filho criado no navegador não monta

Um componente filho só monta com um snapshot assinado, e o snapshot só vem
do servidor. Quando o render do navegador cria uma linha nova com um filho
(um `each` que ganha um item), o template compilado escreve só a casca:

```html
<stock-badge data-component="Painel::Components::StockBadge"
             data-path="stock-badge:7" data-inputs='{"product_id":7,"stock":12}'></stock-badge>
```

Sem `data-snapshot`, o runtime não monta o filho, que fica vazio até a
página ser recarregada. Foi o que aconteceu no spike `loja`: ao cadastrar um
produto, a linha nova aparece, mas o selo de estoque não. A proposta 0050 não
trata o filho criado depois da primeira renderização.

### A página não enxerga o request

Um `Boto::Endpoint` tem `env`, `request` (um `Rack::Request`) e
`principal`. A página é um endpoint (proposta 0051), roda na mesma pilha de
plugins e recebe os mesmos cookies, mas a instância não tem nada disso. Por
isso, o `mount` e as ações não conseguem:

- saber quem é o usuário logado;
- ler a sessão do `:sessions`, como o carrinho de quem não fez login;
- ler um cookie de preferência, como o tema ou a moeda;
- gravar um cookie.

Hoje, a saída é passar tudo por param ou guardar no `state`, o que vai para
o navegador.

## API pública

### Parte 1: nada muda para quem escreve a aplicação

O mesmo template passa a funcionar:

```erb
<%# src/views/products/index.html.erb %>
<% products.each do |product| %>
  <tr>
    <td><%= product.name %></td>
    <td><stock-badge [product_id]="product.id" [stock]="product.stock"></stock-badge></td>
  </tr>
<% end %>
```

Uma linha criada no navegador monta o seu `stock-badge` com o `mount` do
componente rodando no servidor, como na primeira renderização.

### Parte 2: request, principal, sessão e cookies na página

```ruby
# src/endpoints/cart/show.rb
class Loja::Cart::Show < Boto::PageEndpoint
  get "/cart"

  state :items, [CartItemSchema], readonly: true
  state :currency, String

  def mount
    self.currency = request.cookies.fetch("currency", "BRL")
    self.items = Loja::CartRepository.for(cart_id)
  end

  arg :code, String, max: 3
  action def change_currency(code:)
    set_cookie "currency", code, max_age: 365 * 24 * 3600
    self.currency = code
  end

  action def checkout
    Loja::Checkout.call(cart_id:, buyer: principal)
    request.session.delete("cart_id")
  end

  private

  def cart_id = request.session["cart_id"] ||= Loja::CartRepository.open.id
end
```

As mesmas assinaturas do `Boto::Endpoint`, mais duas para gravar cookie:

- **`env`:** o env Rack do request em curso.
- **`request`:** o `Rack::Request` desse env, criado só quando é lido. Dele
  saem `request.cookies`, `request.get_header`, `request.ip` e
  `request.session` (a do `:sessions`, quando o plugin está ligado).
- **`principal`:** o que o `:auth` autenticou, ou `nil`.
- **`set_cookie(name, value, **options)` e `delete_cookie(name, **options)`:**
  a resposta leva o `Set-Cookie`. As opções são as do
  `Rack::Utils.set_cookie_header` (`max_age:`, `expires:`, `path:`,
  `domain:`, `same_site:`, `http_only:`, `secure:`). Os padrões são os
  seguros: `http_only: true`, `same_site: :lax`, `path: "/"` e `secure:`
  igual ao `request.ssl?`, que respeita o `X-Forwarded-Proto`.

**Onde vale o request:**

| Momento | Request |
|---|---|
| `mount` na primeira renderização | o `GET` da página |
| ação, `refresh` e bloco do servidor | o `POST <base>/_boto/web` |
| `refresh` ao vivo (`subscribe`) | o `POST` que o navegador manda ao receber o evento |

Nos três casos, o request vem do mesmo navegador, com os mesmos cookies, e
passa pela pilha de plugins da página.

**Nos testes**, o `build` aceita o env:

```ruby
env = Rack::MockRequest.env_for("/cart", "HTTP_COOKIE" => "currency=USD")
page = Loja::Cart::Show.build(env:)
assert_equal "USD", page.currency
```

Sem o `env:`, o request é vazio: não tem cookies nem sessão, e o
`principal` é `nil`.

**Fora de escopo:**

- **Componentes (`Boto::Component`):** continuam sem request. O que um
  componente precisa saber do usuário chega como input, vindo da página.
  Assim, um componente continua testável e reutilizável sem um request.
- **`set_cookie` no `Boto::Endpoint`:** fica para outra proposta, se fizer
  falta. Hoje, o endpoint grava estado de sessão pelo `request.session`.

## Protocolo (parte 1)

Um tipo novo de envelope, `mount`, no `POST <base>/_boto/web`:

```json
{ "kind": "mount", "view": "<snapshot da página>",
  "path": ["stock-badge:7"], "inputs": { "product_id": 7, "stock": 12 } }
```

- **No servidor (`Dispatcher`):**
  1. carrega a página pelo snapshot dela;
  2. acha a classe do filho por `ChildPath#class_at`, que só aceita uma tag
     do template de cima e uma classe do registry;
  3. converte os `inputs` pelos tipos declarados, ignorando as chaves que o
     componente não declara;
  4. monta com o `Renderer#render_child` que a primeira renderização já usa.
- **A resposta** traz o HTML do filho com o `data-snapshot` assinado.
- **No navegador:**
  - depois de cada morph, o runtime procura os filhos diretos sem
    `data-snapshot` e manda um `mount` por filho;
  - troca a casca pelo HTML recebido e monta o filho como os outros
    (`runtime.mount`);
  - cliques feitos na casca antes disso ficam guardados, como no `1f6f5cf`.

## Estrutura

- **`gems/boto-rb-web/lib/boto/page_endpoint.rb`:**
  - `env`, `request`, `principal`, `set_cookie` e `delete_cookie`;
  - `build(**attrs, env: EMPTY_ENV)` grava o env antes do `mount`;
  - um param ou state chamado `env` é recusado na declaração.
- **`gems/boto-rb-web/lib/boto/web/page_cookies.rb`:** guarda as gravações
  da página no request e as aplica aos headers da resposta, com
  `Rack::Utils.set_cookie_header` e `delete_cookie_header!`, sem escrever
  cookie à mão.
- **`gems/boto-rb-web/lib/boto/web/page_route.rb`:**
  - passa o `env` ao `build` e ao `Dispatcher`;
  - junta os `Set-Cookie` da página à resposta, tanto a HTML quanto a JSON.
- **`gems/boto-rb-web/lib/boto/web/dispatcher.rb`:**
  - `call(envelope, env:)` entrega o env à página carregada do snapshot (os
    filhos não recebem);
  - o caso `mount`, com a conversão dos inputs num método pequeno.
- **`gems/boto-rb-web/lib/boto/web/snapshot.rb`:** `load(..., env:)` grava o
  env só numa `PageEndpoint`. O env nunca entra no snapshot, que guarda só
  os states.
- **`gems/boto-rb-web/lib/boto/web/protocol.rb`:** o tipo `mount` aceito,
  com `path` não vazio.
- **`assets/boto-web/net/protocol.js`:** `mountEnvelope`.
- **`assets/boto-web/runtime/component.js` e `runtime/runtime.js`:**
  `mountNewChildren(root)`, chamado no mesmo microtask do
  `syncChildInputs`.
- **`boto-rb-cli`:**
  - o teste gerado pelo `g view` passa o `env:` ao `build` só quando a
    página precisa (ou seja, não muda);
  - o guia do site ganha a seção "Request, sessão e cookies".

## Fase do roadmap

Fase 3 (template `web`), na 0.35.0, ainda experimental.

## Performance

- **No boot:** nada muda.
- **Por request:**
  - a parte 2 grava uma variável de instância (o env) na página já criada;
  - o `Rack::Request` e o buffer de cookies só são criados quando a página
    os usa;
  - sem `set_cookie`, a resposta não muda.
- **Parte 1:**
  - é uma ida ao servidor por filho novo, só quando o render do navegador
    cria um;
  - um `each` que ganha N linhas manda N envelopes, em paralelo, porque cada
    filho tem a própria fila de trocas;
  - nos caminhos atuais, nada muda.
- **Runtime:** a parte 1 cabe no orçamento de 15 KB (`scripts/size.js`).
- **Benchmark:** antes e depois, `web_page` e `web_action`.

## Segurança

- **Inputs do `mount` (parte 1):**
  - têm a mesma confiança dos inputs do `refresh`, que já vêm do navegador;
  - são convertidos pelos tipos e passam pelo `mount` do componente, que é
    quem decide o que carregar;
  - um componente que lê dado sensível pelo `id` de um input já está exposto
    hoje pelo `refresh`.
- **Classe (parte 1):** nunca vem de um nome mandado pelo navegador. O
  caminho é conferido contra os templates, e a classe sai do registry.
- **Origem:** os envelopes levam o snapshot assinado da página e passam pela
  pilha dela (`:sessions`, `:csrf`, `authorize`), como as ações. O CSRF
  continua valendo para toda ação que grava cookie ou sessão.
- **State não é segredo (parte 2):**
  - o snapshot é assinado, mas não é criptografado, e o navegador lê os
    states;
  - o que vem da sessão ou de um cookie `http_only` e vai para um `state`
    passa a ser visível no navegador;
  - o guia diz isso, e o aviso do `boto check` sobre state com nome de
    segredo continua valendo;
  - para guardar do lado do servidor, use `request.session`, que é
    criptografada.
- **Cookies (parte 2):**
  - os padrões são `http_only`, `same_site: :lax` e `secure` em HTTPS;
  - o nome do cookie da sessão (`_<projeto>_session`) é recusado no
    `set_cookie`, para a página não sobrescrever a sessão por fora do
    `:sessions`.
- **`principal` (parte 2):** é o mesmo do endpoint, só existe depois do
  `:auth`. Numa ação, ele vem do `POST`, não do `GET` que montou a página;
  um logout entre os dois aparece na ação seguinte.

## Compatibilidade

- Nenhuma quebra: é um tipo novo de envelope e métodos novos na
  `PageEndpoint`.
- Um param ou state chamado `env` passa a ser recusado. É improvável, e a
  `PageEndpoint` é experimental até a 1.0.
- Um servidor antigo responde 400 a um `mount`, e o filho fica vazio, como
  hoje.
- No CHANGELOG:
  - `Added`: `env`, `request`, `principal`, `set_cookie` e `delete_cookie`
    na `Boto::PageEndpoint`, e o `build(env:)`;
  - `Fixed`: o filho criado no navegador passa a montar.

## Testes planejados

- **Ruby, parte 1:**
  - o `Dispatcher` monta o filho de um caminho válido e devolve o HTML com
    snapshot;
  - recusa um caminho que o template não tem e um seletor fora do registry;
  - ignora input não declarado e responde 422 a input com tipo errado.
- **Ruby, parte 2:**
  - o `mount` lê um cookie e a sessão no `GET`, pela pilha
    (`Rack::MockRequest`), com `:sessions`;
  - uma ação lê o `principal` do `POST` com `:auth`;
  - `set_cookie` numa ação sai no `Set-Cookie` da resposta JSON, e no
    `mount` sai na resposta HTML, com os padrões seguros;
  - `delete_cookie` expira o cookie;
  - o nome da sessão é recusado;
  - `build(env:)` sem pilha;
  - um componente filho não recebe o env;
  - o snapshot não muda com o env.
- **JS:**
  - o runtime manda um `mount` por filho sem snapshot depois do morph;
  - não manda nada para um filho que já tem snapshot.
- **E2e, na fixture `shop`:**
  - adicionar um item cria a linha com o componente filho montado e
    clicável;
  - uma ação grava um cookie que o `mount` lê depois de recarregar a página.

## Alternativas descartadas

- **Mandar o snapshot do filho junto com a resposta da ação do pai:** o
  servidor não sabe quais filhos o render do navegador vai criar, porque o
  template roda lá.
- **Recarregar o bloco da linha inteira no servidor:** obrigaria a marcar o
  `each` como bloco do servidor e perderia o render no navegador.
- **Filho sem snapshot, só com os inputs:** o filho perderia `state` próprio
  e ações, que dependem do snapshot assinado.
- **Request também nos componentes:** um componente deixaria de ser
  testável e reutilizável sem request, e o mesmo dado chegaria por dois
  caminhos (input e request).
- **Um objeto `cookies` com leitura e escrita (estilo Rails):** duplica o
  `request.cookies` do Rack. Leitura pelo Rack e escrita por dois métodos
  basta.
- **Guardar o env no snapshot:** iria para o navegador e envelheceria. O env
  é sempre o do request em curso.
