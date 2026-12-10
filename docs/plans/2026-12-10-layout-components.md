# Plano: componentes no layout e token CSRF no template

Status: concluído
Proposta: [0067](../proposals/0067-layout-components.md)

## Objetivo

O layout de um projeto web passa a renderizar componentes com snapshot e
ações, e a ler cookies. Os templates ganham `csrf_token`, e o state com
`store: :cookie` ganha `cookie:`. O cabeçalho do `kitchen` usa tudo isso.

## Fora de escopo

- O layout lendo o estado da view. Os inputs de um componente do layout são
  só literais.
- Um comando do `browser` para mexer no `<html>`. A troca de tema usa um
  hook.
- Mudanças no `boto check`, que já confere todos os componentes.
- O Redis do `:pubsub` do `kitchen` em produção, que é outra pendência da
  task 14 dos exemplos.

## Tasks

Comandos de teste, todos dentro de `gems/boto-rb-web`:

- Ruby: `bundle exec rake test`, com e sem `RUBY_YJIT_ENABLE=1`.
- JS: `npm test`.
- Tamanho: `node scripts/size.js`, com limite de 16 KB em gzip.
- E2E: `npm run e2e`.

### 1. `cookie:` no state com `store: :cookie`

- **Objetivo:**
  - `state :mode, String, store: :cookie, cookie: :kitchen_theme` grava e lê
    o cookie `kitchen_theme`;
  - sem `cookie:`, o nome continua o do `Store.cookie_name`;
  - na declaração, `cookie:` sem `store: :cookie` levanta `ArgumentError`.
- **Arquivos:**
  - `lib/boto/component.rb`, no método `state`;
  - `lib/boto/component/store.rb`;
  - `test/boto/component/cookies_test.rb`.
- **Testes:**
  - o nome dado é usado ao gravar e ao ler;
  - o default não muda;
  - `cookie:` sem `store: :cookie` é recusado;
  - um nome inválido para cookie é recusado.
- **Dependências:** nenhuma.

### 2. `csrf_token` nos templates

- **Objetivo:**
  - `csrf_token` funciona em todo template e no subconjunto do navegador;
  - no servidor, vem do `EndpointInvoker`;
  - no navegador, `R.csrf()` lê a `<meta name="csrf-token">`;
  - é `nil` sem `:sessions` ou sem o `:csrf`.
- **Arquivos:**
  - `lib/boto/web/endpoint_invoker.rb`:
    - `csrf_token` memorizado;
    - a regra sai do `PageDocument.csrf_token`;
  - `lib/boto/web/page_document.rb`: o `Head` usa o token do invoker, então
    a `<meta>` e o campo têm o mesmo valor;
  - `lib/boto/web/renderer/render_context.rb`: `csrf_token` pelo
    `@instance.invoker`, que é `nil` num teste sem app;
  - `lib/boto/web/compiler/expression/calls.rb`: nome sem argumento que
    compila para `R.csrf()`;
  - `assets/boto-web/template/ruby/core.js`: `csrf()`;
  - os testes:
    - `test/boto/web/endpoint_invoker_test.rb`;
    - `test/boto/web/compiler/expression_test.rb`;
    - `test/js/template/ruby.test.js`;
    - `test/boto/web/compiler/module_parity_test.rb`.
- **Testes:**
  - o token do invoker com e sem o plugin;
  - a mesma chamada devolve o mesmo valor;
  - `csrf_token` compila para `R.csrf()` e não vira bloco do servidor;
  - `R.csrf()` lê a meta e devolve `null` sem ela;
  - a paridade servidor e navegador de um `[attr.value]="csrf_token"`.
- **Dependências:** nenhuma. Roda em paralelo com a 1.

### 3. Componentes e `cookies` no layout

- **Objetivo:**
  - um seletor registrado no layout (`<kitchen-theme title="x"></kitchen-theme>`,
    com atributos literais como inputs) vira um componente renderizado no
    servidor, com snapshot, `data-path="<seletor>:<i>"` e `data-layout`;
  - o layout ganha `cookies` (o `RequestCookies` do invoker) e `csrf_token`;
  - a ação, o `refresh` e o `block` desse componente chegam pelo caminho
    `["_layout", "<seletor>:<i>"]`;
  - o `ChildPath` aceita um caminho só se o seletor está no layout da view.
- **Arquivos:**
  - `lib/boto/web/layouts/template.rb`: troca as tags dos seletores
    registrados por `<%== __boto_component("seletor", { inputs }, índice) %>`;
  - `lib/boto/web/layouts.rb`:
    - `load(registry:)`;
    - `tag_names(name)`, guardado no boot;
  - `lib/boto/web/layouts/context.rb`:
    - recebe `invoker:` e `renderer:`;
    - ganha `cookies`, `csrf_token` e `__boto_component`;
  - `lib/boto/web/page_document.rb`: passa o invoker;
  - `lib/boto/web/page_responder.rb`: entrega o invoker ao
    `PageDocument.render`;
  - `lib/boto/web/child_path.rb`: o segmento `_layout` parte das tags do
    layout da view;
  - `lib/boto/web/runtime.rb` e `lib/boto/web/dispatcher.rb`: os layouts
    chegam ao `ChildPath`;
  - os testes:
    - `test/boto/web/layouts_test.rb`;
    - `test/boto/web/child_path_test.rb`;
    - `test/boto/web/dispatcher_test.rb`, ou um arquivo novo
      `dispatcher/layout_test.rb` se passar de 400 linhas.
- **Testes:**
  - um layout sem componentes gera o mesmo HTML de hoje;
  - um componente no layout sai com snapshot, `data-path` e `data-layout`,
    e com os inputs literais coagidos;
  - `cookies[:x]` lê o cookie, recusa o do `:sessions` e escapa o valor;
  - a ação pelo caminho `_layout` muda o state;
  - um seletor fora do layout da view é recusado (400);
  - uma tag que não é componente registrado fica como está.
- **Dependências:** a task 2, porque as duas mexem no `page_document.rb`.

### 4. Runtime do navegador

- **Objetivo:**
  - o `pathOf` põe `"_layout"` na frente quando a raiz tem `data-layout`;
  - o `runtime.start` monta também os `[data-layout][data-component]`;
  - a navegação tira os componentes do layout antes do morph, como já faz
    com o `boto-view`, e eles voltam com os snapshots novos da página.
- **Arquivos:**
  - `assets/boto-web/runtime/component.js`;
  - `assets/boto-web/runtime/runtime.js`;
  - `assets/boto-web/dom/navigation.js`;
  - os testes JS em `test/js/runtime/`;
  - o e2e `test/e2e/layout.spec.js`, com o fixture em `test/e2e/fixture/`.
- **Testes:**
  - o `pathOf` de uma raiz do layout;
  - a montagem no `start`;
  - a navegação monta de novo;
  - no e2e:
    - o tema troca e sobrevive ao reload, com o `data-theme` já no HTML;
    - um formulário nativo com `csrf_token` faz POST sem 403;
  - o runtime continua abaixo de 16 KB em gzip.
- **Dependências:** a task 3.

### 5. Site, CHANGELOG e benchmark

- **Objetivo:** documentar e medir.
- **Arquivos:**
  - `site/guide/views.md` e `site/pt-BR/guide/views.md`:
    - "Components in the layout" / "Componentes no layout";
    - `csrf_token` na lista do subconjunto e em "Forms without JavaScript";
    - `cookie:` no `store: :cookie`;
  - `CHANGELOG.md`, em `Added`;
  - `benchmarks/`: um cenário `web_layout`, a página do `web_page` com um
    componente no layout, e a linha no `benchmarks/README.md`.
- **Testes:**
  - a prova do site (build, htmlproofer e `check_coverage.rb`);
  - o `web_page` sem nenhuma alocação a mais por request.
- **Dependências:** a task 4.

### 6. Cabeçalho do kitchen

- **Objetivo:**
  - o layout do `kitchen` tem `<kitchen-current-user>`, com o logout em
    formulário nativo, e `<kitchen-theme>`;
  - o `data-theme` vem do cookie;
  - o login usa um layout sem cabeçalho;
  - saem os contornos que as correções de hoje tornaram desnecessários: a
    `computed` que monta hashes para o `dish_picker` e o `waiting` só no
    servidor, que volta a ser `client def`.
- **Arquivos:**
  - em `examples/kitchen/apps/kitchen/src/`:
    - `views/_layouts/application.html.erb` e um layout `bare`;
    - `components/current_user.rb` e `components/theme.rb`, com os
      templates;
    - `views/orders/new.rb`;
    - `helpers/clock.rb`;
    - um hook de tema em `assets/hooks/`;
  - os testes do projeto.
- **Testes:**
  - `bin/boto test` passa;
  - `bin/boto check` sai com 0, sem o aviso do `waiting`;
  - uma conferência no navegador: login, cabeçalho, tema, logout e quadro.
- **Dependências:** as tasks 1 a 4, com as gems reinstaladas no ambiente de
  rascunho.

## Ordem

1. As tasks 1 e 2 rodam em paralelo.
2. Depois a 3, a 4 e a 5, uma de cada vez.
3. A 6 vem por último.

Um commit por task, depois a `sync-claude-context`.
