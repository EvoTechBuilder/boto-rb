# 0067: componentes no layout e token CSRF no template

Status: aprovada

## Problema

O exemplo `kitchen` (proposta 0064) quer o usuário logado, o botão de sair e
a troca de tema no cabeçalho de todas as páginas. Hoje a `boto-rb-web` não
deixa fazer isso:

1. **O layout não renderiza componentes.** O `Boto::Web::Layouts::Context`
   só tem `title`, `boto_head` e `asset_path`. Um `<kitchen-current-user>`
   escrito no layout sai como HTML literal, sem snapshot e sem ações. Repetir
   o componente no template de cada view funciona, mas é cópia em toda página
   e some na página com `layout false`.
2. **O tema pisca.** O `<html>` fica no layout, que não lê cookie. O tema
   guardado com `store: :cookie` só chega ao documento depois que o runtime
   sobe, então a página aparece com o tema errado por um instante.
3. **O componente não tem o token CSRF.** Um formulário de logout que faz
   POST sem JavaScript precisa do campo `authenticity_token`. O token vem de
   `Boto::Plugins::Csrf.token(env)`, e o componente não tem `env`.

## API pública

### Componente no layout

O layout usa o seletor do componente como qualquer template:

```erb
<!-- apps/kitchen/src/views/_layouts/application.html.erb -->
<!DOCTYPE html>
<html data-theme="<%= cookies[:kitchen_theme] || "light" %>">
<head>
  <meta charset="utf-8">
  <title><%= title %></title>
  <%== boto_head %>
</head>
<body>
  <header>
    <kitchen-current-user></kitchen-current-user>
    <kitchen-theme></kitchen-theme>
  </header>
  <%== yield %>
</body>
</html>
```

- O componente do layout é renderizado no servidor com o próprio snapshot,
  como um filho da view. Tem `state`, `action`, `source`, `subscribe` e
  `call_endpoint`, e a ação passa pela pilha do endpoint espelhado da página
  (o `:auth`, o `:csrf` e o `authorize` dele).
- Os inputs são literais do layout (`title="Cozinha"`). Ele não lê o estado
  da view, que fica dentro do `yield`.
- Só a parte do componente é reativa. O resto do layout continua HTML
  estático, renderizado uma vez por página.

### Cookie no layout

`cookies` no layout lê um cookie do request, só para leitura, pelo mesmo
`RequestCookies` do invoker. O cookie do `:sessions` continua recusado.

```ruby
# apps/kitchen/src/components/theme.rb
class Kitchen::Components::Theme < Boto::Component
  state :mode, String, default: "light", store: :cookie, cookie: :kitchen_theme

  action def toggle(_event)
    self.mode = mode == "light" ? "dark" : "light"
  end
end
```

- **`cookie:` (novo):** dá nome ao cookie de um state com `store: :cookie`,
  para o layout ler. Sem ele, o nome continua o derivado da classe (o
  `Store.cookie_name` de hoje).
- **No primeiro desenho:** o `data-theme` já vem no HTML, lido do cookie.
- **Na troca:** um hook de `src/assets/hooks/` atualiza o `data-theme`. A
  proposta não cria um comando novo do `browser` para mexer no `<html>`.

### Token CSRF no template

`csrf_token` existe em todo template (view, componente e layout). Ele devolve
`nil` sem o `:csrf`.

```erb
<!-- apps/kitchen/src/views/_components/current_user.html.erb -->
<form method="post" [attr.action]="logout_path">
  <input type="hidden" name="authenticity_token" [attr.value]="csrf_token">
  <button>Sair</button>
</form>
```

- **No servidor**, ele vem do `EndpointInvoker` do request, com
  `Boto::Plugins::Csrf.token(env)`. É o mesmo token mascarado que o
  `boto_head` já põe na `<meta name="csrf-token">`.
- **No navegador**, o template compilado lê a mesma `<meta>`. Assim
  `csrf_token` faz parte do subconjunto do navegador e não força um bloco
  renderizado no servidor.

## Estrutura

Tudo na `boto-rb-web`:

- `lib/boto/web/layouts/context.rb`:
  - o `Context` recebe o invoker e o renderer;
  - ganha `cookies`, `csrf_token` e o render dos componentes do layout.
- `lib/boto/web/layouts/template.rb`:
  - o template do layout passa pela mesma análise de tags do template de
    componente;
  - um seletor registrado vira um render de raiz, e o resto continua ERB.
- `lib/boto/web/child_path.rb`:
  - um caminho que começa pelo segmento `_layout` parte das tags do layout da
    view, e não do template dela;
  - a classe continua vindo só do registry e da lista de tags, então o
    navegador não escolhe classe.
- `lib/boto/web/page_document.rb`: passa o invoker e o caminho
  `_layout/<seletor>:<i>` ao contexto do layout.
- `assets/boto-web/runtime/component.js`:
  - um componente fora do `<boto-view>` monta o caminho com o `_layout` e
    manda o snapshot da view da página, que é uma só por documento;
  - o resto do protocolo não muda.
- `lib/boto/web/compiler/`: `csrf_token` entra nos nomes conhecidos do
  subconjunto e compila para `R.csrf()`.
- `assets/boto-web/template/ruby/core.js`: `R.csrf()` lê a
  `<meta name="csrf-token">`.
- `lib/boto/web/render_context.rb`: `csrf_token` no servidor, pelo invoker.
- `lib/boto/component.rb` e `component/store.rb`: a opção `cookie:` do
  state. O boot recusa `cookie:` sem `store: :cookie` e nomes repetidos entre
  componentes.
- `boto-rb-cli`: nada muda. O `boto check` já confere todos os `.rb` de
  `src/components/` (camadas e `subscribe` sem `:pubsub`), seja qual for o
  template que usa o componente.

## Fase do roadmap

2.x, puxada pelos exemplos (proposta 0056), como a 0065 e a 0066. É uma
versão minor: só acrescenta.

## Performance

- **No boot:**
  - os layouts são analisados uma vez;
  - a lista de tags de cada layout fica guardada, como a do template de
    componente;
  - o `CodeClass` do layout continua montado uma vez por projeto.
- **Por request:**
  - um layout sem componentes renderiza como hoje, sem alocação a mais;
  - com componentes, cada um custa o mesmo que um filho da view (um build,
    um snapshot e um render);
  - o `cookies` do layout reaproveita o `RequestCookies` que o invoker já
    criou;
  - `csrf_token` reaproveita o token que o `boto_head` já calculou no mesmo
    request.
- **Benchmark:** o `web_page` não muda, porque o layout dele não tem
  componentes. Um cenário com um componente no layout entra no
  `benchmarks/`.

## Segurança

- **Ações de um componente do layout:**
  - passam pela pilha do endpoint espelhado da página, com o mesmo `:auth`,
    `:csrf` e `authorize`;
  - o snapshot é assinado como o de um filho;
  - o `ChildPath` confere que o seletor está no layout da view, então um
    caminho `_layout` com um componente que o layout não usa é recusado
    (400).
- **`cookies` no layout:**
  - só lê;
  - recusa o cookie do `:sessions`, como no invoker;
  - o valor passa pelo escape do ERB (`<%= %>`).
- **`csrf_token`:**
  - é o token mascarado por request, o mesmo da `<meta>`;
  - expor no HTML de um formulário é o uso previsto do `:csrf`;
  - sem `:sessions` ou sem `:csrf`, é `nil` e o campo sai vazio.

## Compatibilidade

- **Semver:** minor.
- **Sem quebra:**
  - um layout que hoje tem um seletor de componente escrito à mão passa a
    renderizar o componente;
  - um layout com uma tag de mesmo nome que não é componente registrado não
    muda.
- **CHANGELOG, em `Added`:** componentes no layout, `cookies` no layout,
  `cookie:` no state com `store: :cookie` e `csrf_token` nos templates.

## Testes planejados

- **`boto-rb-web`:**
  - **Layout:**
    - um componente no layout sai com snapshot e caminho `_layout/...`;
    - o mesmo layout sem componentes sai igual ao de hoje.
  - **Ação:**
    - a ação de um componente do layout roda pela pilha do endpoint
      espelhado: 401 sem login e 403 pelo `CSRF` sem token;
    - o `ChildPath` recusa um seletor que não está no layout da view.
  - **`cookies` no layout:** lê um cookie e recusa o do `:sessions`.
  - **`cookie:` no state:**
    - grava e lê com o nome dado;
    - o boot recusa `cookie:` sem `store: :cookie`.
  - **`csrf_token`:**
    - no servidor, com e sem o `:csrf`;
    - a paridade do módulo do navegador (`module_parity_test`) com a
      `<meta>`.
  - **E2E com Playwright:**
    - o tema troca e sobrevive ao reload sem piscar (o `data-theme` já vem no
      HTML);
    - o logout por formulário nativo funciona.
- **`kitchen`:** o cabeçalho com o usuário, o logout e o tema em todas as
  páginas, menos o login, que usa outro layout.

## Alternativas descartadas

- **Repetir o componente em cada view:** é cópia em toda página e não
  resolve o tema piscando.
- **O layout como um componente** (com `state` e ações): confunde as duas
  camadas, e o `yield` da view teria de virar input.
- **`csrf_token` só no servidor:** o template viraria bloco do servidor só
  por causa do token, e um formulário montado no navegador ficaria sem ele.
- **Um comando `browser.set_theme`, ou um genérico no `<html>`:** é
  específico demais. Um hook já resolve.
- **Ler o estado `store: :cookie` do componente no layout:** liga o layout a
  um componente. O `cookies[:nome]` é explícito.
