# Plano: a página é um endpoint (proposta 0051)

Status: concluído

Proposta: [0051](../proposals/0051-views-as-endpoints.md).

## Objetivo

A classe da página sai de `src/views/` e vai para `src/endpoints/`:
`Boto::View` passa a se chamar `Boto::PageEndpoint`, e o namespace perde o
`Views::`. `src/views/` fica só com templates (`.html.erb`) e estilos
(`.css`), espelhando os endpoints. Os componentes vão para `src/components/`,
com o template em `src/views/_components/`. É um corte seco, na 0.35.0.

## Fora de escopo

- Transição com os dois layouts aceitos ao mesmo tempo.
- Alias `Boto::View`.
- Mudanças no runtime JS.
- `Boto::Endpoint` com uma macro `view`.

## Tasks

### 1. Core: layout, loader e erro de views

- **Objetivo:**
  - Em `Project::DEFAULT_PATHS`, entra `components: "components"`.
  - Em `ProjectLayout`:
    - `CODE_KINDS` exclui `:views`, além de `:migrations`.
    - `components_root` passa a ser `absolute(folder(:components))`.
    - `views_root` vai para `ignored`.
    - `private_view_dirs` sai.
    - `misplaced_view_files` passa a listar todo `.rb` em `views/`.
    - Entra `template_path_for(source_file)`, que espelha os arquivos:
      `<endpoints>/a/b.rb` vira `<views>/a/b.html.erb`, e
      `<components>/c.rb` vira `<views>/_components/c.html.erb`. Para
      qualquer outro arquivo, devolve `nil`.
  - No `ProjectLoader`, sai o `Views` e o `Components` vai para a raiz nova.
  - `ViewsLayoutError` passa a listar um `git mv` por arquivo:
    `views/x.rb` vai para `endpoints/x.rb`, e `views/_components/x.rb` vai
    para `components/x.rb`. Os outros arquivos só aparecem na lista.
- **Arquivos:**
  - `gems/boto-rb/lib/boto/solution/{project.rb,project_layout.rb,project_loader.rb,layout.rb,views_layout_error.rb}`.
  - Os testes `gems/boto-rb/test/boto/solution/{project_loader_views_test.rb,layout_test.rb,project_layout_test.rb}`.
- **Testes:**
  - O espelho, com e sem `src/` e com `paths:`.
  - O erro com os `git mv`.
  - `components/` carregando sob `Components`.
  - `views/` fora do Zeitwerk.
- **Dependências:** nenhuma.
- **Comando:** `cd gems/boto-rb && bundle exec rake test`.

### 2. Gem web: `PageEndpoint`, registry e templates

- **Objetivo:**
  - `Boto::View` vira `Boto::PageEndpoint`, em `lib/boto/page_endpoint.rb`.
  - A classe interna `Boto::Web::PageEndpoint` vira `Boto::Web::PageRoute`.
  - Entra `Boto::Web::TemplateLocator.new(layout = nil)`, com
    `template(klass)` e `css(klass)`. Ele usa
    `layout.template_path_for(Object.const_source_location(...))`; sem
    layout, ou com `nil`, procura ao lado do `.rb`.
  - O `Registry`:
    - recebe o `locator:`;
    - coleta as views no namespace inteiro, como subclasses de
      `PageEndpoint` com rota;
    - recusa uma view sem template, com o caminho esperado;
    - recusa uma view com versão (`ApiVersion.of`);
    - expõe `template_path(klass)`.
  - Passam a usar o registry, no lugar de `Template.path_for`: `Analysis`,
    `ScopedCss`, `Runtime.build(layout:)`, `AppExtension` e `Stylesheet`.
  - `TemplatePreview` acha o layout subindo as pastas desde o arquivo da
    classe até o `Botofile`.
  - As fixtures de `test/support` só trocam a classe base.
- **Arquivos:** `gems/boto-rb-web/lib/**` e `gems/boto-rb-web/test/**`, fora
  `test/e2e`.
- **Testes:**
  - A suíte da gem.
  - Os casos novos do registry: view fora de `Views`, view sem template,
    view versionada e o espelho com layout.
- **Dependências:** 1.
- **Comando:** `cd gems/boto-rb-web && bundle exec rake test`.

### 3. Fixture e2e e benchmark no layout novo

- **Objetivo:**
  - Mover as páginas e os componentes da fixture
    `test/e2e/fixture/apps/shop` e do app `benchmarks/apps/boto/web`.
  - Renomear as classes (sem `Views::`, base `Boto::PageEndpoint`).
- **Testes:**
  - `npx playwright test` na gem web.
  - O cenário `web_page` do benchmark sobe.
- **Dependências:** 2.

### 4. CLI: template, geradores e avisos

- **Objetivo:**
  - Template `web`:
    - `src/endpoints/home/index.rb`;
    - `src/views/home/index.html.erb`;
    - `src/components/.keep`;
    - `test/endpoints/home/index_test.rb`.
  - Geradores:
    - `g view` gera `endpoints/<f>/<a>.rb`, `views/<f>/<a>.html.erb` e
      `test/endpoints/...`;
    - `g component` gera `components/<n>.rb`,
      `views/_components/<n>.html.erb` e `test/components/...`.
  - Avisos:
    - `view_source` e `view_route` acham a página pela classe e o template
      pelo espelho;
    - sai o `components_folder`;
    - entra o `orphan_template`;
    - `server_reads` usa o registry.
  - O reload continua vigiando `views/` para `.erb` e `.css`.
- **Arquivos:**
  - `gems/boto-rb-cli/templates/{web,generate/view,generate/component}`;
  - `lib/boto/cli/generators/{view_blueprint,component_blueprint,blueprint}.rb`;
  - `lib/boto/cli/warnings/*`, `commands/check.rb` e os testes.
- **Dependências:** 2.
- **Comando:** `cd gems/boto-rb-cli && bundle exec rake test`.

### 5. Site, tutorial, CHANGELOG e CLAUDE.md

- **Objetivo:**
  - O guia de views, a referência do CLI e o capítulo 12, nas duas línguas,
    com o replay do capítulo.
  - O CHANGELOG em `Changed`, com **BREAKING** e os passos de migração.
  - O `CLAUDE.md`.
- **Dependências:** 3 e 4.
- **Prova:** a da `.claude/rules/docs-site.md`.

## Fechamento

- Suítes de todas as gems, com e sem YJIT.
- O e2e.
- Os benchmarks `web_page` e `web_action` contra a 0.34.1.
- Release 0.35.0 pela skill `release`, só se o usuário pedir.

## Notas da execução

- **Task 2 assumida:** o subagente caiu por timeout da API e depois parou;
  terminei a task. As fixtures de `test/support/app` da gem web viraram um
  projeto no layout novo (`endpoints/`, `views/_components/`), e três páginas
  de teste ganharam template.
- **Template órfão (task 4):** lê as páginas pelos arquivos de `endpoints/`
  (Prism), sem carregar código; o template de uma página sem rota não conta
  como órfão.
- **`git mv` do erro de boot:** os caminhos partem da raiz da solution.
- **Pendências para depois:**
  - um clique antes do mount do componente se perde (o e2e do carrinho falha
    1 vez em 6 com YJIT, igual na 0.34.1; a CI roda o e2e sem YJIT);
  - no replay do tutorial, o `curl` do `/storefront/` do capítulo 10 não tem
    `--retry` e pode pegar o Vite ainda subindo (502).
