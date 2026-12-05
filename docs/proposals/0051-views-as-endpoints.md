# 0051: a página é um endpoint (`Boto::PageEndpoint`); `views/` só tem templates

Status: aprovada

## Problema

Na 0.34 (proposta 0050), uma página do template `web` tem dois arquivos
Ruby/ERB lado a lado em `src/views/`:

```
src/views/orders/index.rb          # Painel::Views::Orders::Index
src/views/orders/index.html.erb
```

A classe declara rota, params, `authorize` e `skip`, ou seja, faz o mesmo
papel de um endpoint. Mas ela mora fora de `endpoints/` e ganha um namespace
próprio (`Views`). Isso cria duas formas de declarar uma rota no mesmo
projeto e duas árvores para procurar onde fica `GET /orders`. O objetivo do
Boto é unificar, e não ter dois lugares para a mesma coisa.

A partir desta proposta, o código Ruby de uma página fica em `endpoints/`,
como qualquer endpoint. `views/` passa a guardar só templates (`.html.erb`) e
os estilos deles (`.css`), e espelha os endpoints:

```
src/endpoints/orders/index.rb      -> src/views/orders/index.html.erb
```

## API pública

### Página

```ruby
# apps/painel/src/endpoints/orders/index.rb
class Painel::Orders::Index < Boto::PageEndpoint
  get "/orders"
  authorize { |principal| principal.admin? }

  state :orders, [OrderSchema], default: []

  def mount
    self.orders = Painel::Orders.recent
  end

  action def archive(id:)
    Painel::Orders.archive(id)
    mount
  end
end
```

```erb
<%# apps/painel/src/views/orders/index.html.erb %>
<ul>
  <% orders.each do |order| %>
    <li [track]="order.id"><%= order.number %></li>
  <% end %>
</ul>
```

- A classe `Boto::View` passa a se chamar `Boto::PageEndpoint` (é o endpoint
  da página; a view é o template), com a mesma DSL (`get`, `param`,
  `layout`, `authorize`, `skip`, `state`, `computed`, `action def`,
  `subscribe`, `mount`). Muda só a pasta e o nome: `Painel::Orders::Index`,
  sem o `Views::`.
- **Template:** o caminho do `.rb` relativo à pasta de endpoints, com
  `.html.erb` no lugar de `.rb`, dentro de `views/`. O estilo escopado
  (`index.css`) fica ao lado do template, em `views/orders/`.
- Endpoints JSON e views convivem na mesma pasta e no mesmo namespace.
  `Painel::Orders::Index` (view) e `Painel::Orders::Show` (JSON) podem ficar
  lado a lado; dois arquivos com o mesmo nome são o mesmo arquivo, então não
  há colisão.

### Componente

```ruby
# apps/painel/src/components/cart.rb
class Painel::Components::Cart < Boto::Component
  selector "boto-cart"
  state :items, [ItemSchema], default: []
end
```

```
src/components/cart.rb             -> src/views/_components/cart.html.erb
```

- `src/components/` é uma pasta padrão nova (chave `components:` no
  `paths:` do Botofile), carregada sob `Painel::Components`.
- O template e o `.css` ficam em `views/_components/`.

### Layouts e helpers

Nada muda: `views/_layouts/*.html.erb` e `src/helpers/`.

### `views/` sem Ruby

Um `.rb` em qualquer lugar de `views/` levanta `Boto::PageEndpointsLayoutError` no
boot e no CLI, com o destino:

```
Boto::PageEndpointsLayoutError: views/ holds only templates; move the Ruby files:
  git mv src/views/orders/index.rb src/endpoints/orders/index.rb
  git mv src/views/_components/cart.rb src/components/cart.rb
```

Outros erros de boot:

- Uma view sem o template correspondente:
  `Painel::Orders::Index has no template: src/views/orders/index.html.erb`.
- Uma view em `endpoints/vN/` é recusada, porque versões são da API JSON. Sem
  essa regra, a página ganharia ou perderia o prefixo `/vN` em silêncio,
  conforme os outros endpoints.

### Geradores

```sh
boto g view painel orders/index        # src/endpoints/orders/index.rb
                                       # src/views/orders/index.html.erb
                                       # test/endpoints/orders/index_test.rb
boto g component painel cart           # src/components/cart.rb
                                       # src/views/_components/cart.html.erb
                                       # test/components/cart_test.rb
```

`boto g endpoint` gera sempre um `Boto::Endpoint` (JSON), também num
projeto `web`: webhook, upload ou rota chamada por script ficam ao lado das
views em `endpoints/`. `boto g view` gera o `Boto::PageEndpoint` e o template. Os dois
aceitam o mesmo `[<verbo> <rota>]` e recusam, sem `--force`, um `.rb` que já
existe, então uma view e um endpoint nunca têm o mesmo nome.

`boto add web` gera:

- `src/endpoints/home/index.rb`;
- `src/views/home/index.html.erb`;
- `src/views/_layouts/application.html.erb`;
- `src/components/.keep`;
- `test/endpoints/home/index_test.rb`.

### `boto check`

- **Sai** o aviso "`components/` no topo", porque essa passa a ser a pasta
  certa.
- **Entra** o aviso de template órfão: um `.html.erb` em `views/` (fora de
  `_layouts/` e `_components/`) que nenhuma view usa.
- Os avisos que leem o template continuam: leitura que roda no servidor,
  Tailwind com ERB, state com nome de segredo e `subscribe` sem `:pubsub`.
  Eles passam a achar a página pela classe (`< Boto::PageEndpoint`) e o template pelo
  espelho.

## Estrutura

- **Core `boto-rb`:**
  - `ProjectLayout`:
    - `views` sai de `CODE_KINDS`, porque deixa de ser raiz do Zeitwerk;
    - `components` entra, com o namespace `Components`;
    - `views_root`, `layouts_root` e o novo `template_path_for(source_file)`
      fazem o espelho de endpoints e componentes para views;
    - `misplaced_view_files` passa a ser "todo `.rb` em `views/`".
  - `ProjectLoader`: tira o `Views` e põe `Components` na raiz nova.
  - `ViewsLayoutError`: mensagem nova, com os `git mv`.
- **`boto-rb-web`:**
  - `Boto::View` vira `Boto::PageEndpoint` (`lib/boto/page_endpoint.rb`); a
    classe interna `Boto::Web::PageEndpoint` (a rota GET gerada por página)
    vira `Boto::Web::PageRoute`;
  - `Boto::Web::TemplateLocator` acha o template e o `.css` de uma classe pelo
    espelho do `ProjectLayout` (sem layout, nos testes da gem, ao lado do `.rb`);
  - `Registry.from_namespace` coleta as views no namespace inteiro (toda
    subclasse de `Boto::PageEndpoint` com rota) e os componentes em `Components`;
  - `Compiler::Template.path_for` e `ScopedCss` recebem o layout e usam o
    espelho no lugar de "ao lado do `.rb`";
  - `Runtime.build` recebe o layout;
  - os erros de template ausente e de view versionada ficam aqui;
  - `TemplatePreview` acha o layout pelo projeto da classe.
- **`boto-rb-cli`:**
  - template `web`, `ViewBlueprint` e `ComponentBlueprint`;
  - avisos `view_source`, `view_route` e `web_project`, mais o
    `orphan_template` novo; sai o `components_folder`;
  - o reload continua vigiando `.erb` e `.css` em `views/` (agora os `.css`
    ficam todos lá).
- **Testes, fixtures, benchmark e site:**
  - a fixture e2e, `test/support` da gem web e o app `benchmarks/apps/boto/web`
    passam para o layout novo;
  - o guia de views e o capítulo 12 do tutorial, nas duas línguas, com o
    replay do capítulo;
  - o `CLAUDE.md`.

## Fase do roadmap

Fase 4, como correção do template `web` (experimental) antes da 1.0.

## Performance

- **Boot:** a busca das views percorre o namespace do projeto uma vez, como o
  `EndpointCatalog` já faz. O espelho do template é uma troca de prefixo de
  caminho, por classe, também no boot.
- **Request:** nada muda. Templates continuam compilados uma vez
  (`CodeClass`), e o roteamento e o render seguem iguais.

## Segurança

Sem superfície nova. O caminho do template vem do arquivo da classe, no boot,
nunca do request. O nome no `data-component` e no snapshot muda (perde o
`Views::`). O snapshot continua assinado e só aceita subclasses de
`Boto::Component` do registry.

## Compatibilidade

- **`Boto::View` deixa de existir**: o nome novo é `Boto::PageEndpoint`.
- **Quebra, com corte seco, na 0.35.0** (minor antes da 1.0): projetos `web`
  da 0.34 não sobem até mover os `.rb`. O erro diz o `git mv` de cada
  arquivo.
- **Snapshots** emitidos pela 0.34 deixam de valer (o nome da classe muda). A
  página aberta recarrega com o erro de protocolo de sempre.
- **CHANGELOG:** `Changed` com **BREAKING** e os passos de migração:
  - mover as páginas para `endpoints/` e os componentes para `components/`;
  - trocar `Views::` nos nomes das classes e dos testes;
  - mover os testes para `test/endpoints/` e `test/components/`.

## Testes planejados

- **Core:**
  - `ProjectLayout`: espelho de endpoints e componentes para views, com e sem
    `src/` e com `paths:`;
  - `ViewsLayoutError` para `.rb` em `views/` e em `views/_components/`;
  - loader: `components/` sob `Components` e `views/` fora do Zeitwerk.
- **Web:**
  - `Registry` acha views fora de `Views` e recusa uma view em `vN`;
  - template ausente é erro;
  - o `.css` escopado sai de `views/`;
  - `TemplatePreview` funciona com o layout novo;
  - toda a suíte e o e2e no layout novo.
- **CLI:**
  - `boto add web`, `g view` e `g component` geram os caminhos novos;
  - `boto check` com template órfão, sem o aviso de `components/` e com os
    avisos de template achando a página pela classe;
  - o reload de `.erb` e `.css`.
- **Benchmarks** `web_page` e `web_action` sem regressão.

## Alternativas descartadas

- **`Boto::Endpoint` com uma macro `view`:** a página seria renderizada uma
  vez, e o state e as ações só existiriam em componentes; a página inteira
  não poderia ser interativa.
- **Manter o nome `Boto::View`:** a classe faz o papel de endpoint
  (repository -> operation -> endpoint -> view); o nome induzia a achar que
  ela era a view.
- **DSL `template "orders/index"` em cada view:** repete o que o caminho já
  diz.
- **Template pelo nome da constante:** quebra com `paths:` e com pastas
  livres; o espelho de caminho cobre os dois.
- **Componentes `.rb` em `views/_components/`:** manteria Ruby em `views/`.
- **Período de transição com os dois layouts:** a gem é experimental e saiu
  na 0.34; o corte seco evita código de compatibilidade.
