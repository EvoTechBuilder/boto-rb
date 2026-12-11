# 0069: formulários na view e kits de UI (`form`, helpers de campo, `content` e `model` nos componentes, componentes vindos de gems)

Status: aprovada

## Problema

Um formulário numa view do `boto-rb-web` hoje junta as peças à mão. A página
de novo pedido do `kitchen` (`views/orders/new.rb`) mostra o custo:

- **O schema é declarado duas vezes.** O `body` do endpoint já tem
  `table_number`, e a view declara `state :table_number` de novo, com o
  tipo copiado.
- **O corpo é montado à mão** (`order_body`), e a limpeza também
  (`clear_draft`).
- **Os erros perdem o campo.** O 422 do core já diz qual param falhou
  (`{ param: "table_number", message: "is required" }`, ou
  `items[0].quantity` num campo aninhado). O `EndpointError` guarda só as
  mensagens (`messages_of` descarta o `param`), então a view mostra todas
  num bloco e escolhe o foco no chute (`browser.focus("#table")`).
- **O navegador não valida nada.** O schema sabe que o campo é
  obrigatório, o tamanho máximo, o mínimo, as casas decimais e os valores
  de um enum, mas o `<input>` só ganha `required`, `maxlength`, `min` ou
  `step` se o autor os repetir no HTML.
- **O HTML do formulário é repetido.** Cada formulário escreve o
  `authenticity_token`, o `method`, o `action` com o prefixo do projeto, o
  `id` de cada campo, o `for` do label e o `aria-describedby` do erro.
- **Não há como reaproveitar um visual.** Para ter os campos, botões e cards
  de um design system (como o shadcn/ui) em vários projetos, hoje cada um
  copia as classes à mão. O `Boto::Web::Registry` só descobre componentes do
  próprio projeto (`<Projeto>::Components`), então uma gem não consegue
  entregar componentes.

## API pública

### A view

```ruby
class Kitchen::Views::Dishes::New < Boto::View
  # Um state para cada campo escalar do body de Dishes::Create, um
  # <campo>_error para cada um e dish_errors para o resto.
  form :dish, Kitchen::Dishes::Create

  def title = "Novo prato"

  action def save
    # call_endpoint(Dishes::Create, body: { name:, description:, ... }).
    # Num 422, preenche os *_error, foca o primeiro campo inválido e devolve nil.
    dish = submit(:dish)
    return unless dish

    browser.navigate("/dishes/#{dish[:id]}")
  end
end
```

O endpoint e o schema são Boto comum:

```ruby
class Kitchen::DishInputSchema < Boto::Schema
  field :name,           String,        max: 80
  field :description,    String,        max: 500, required: false
  field :station,        String,        enum: Kitchen::Dish::STATIONS
  field :price,          BigDecimal,    precision: 8, scale: 2, min: 0
  field :prep_minutes,   Integer,       min: 1, max: 120
  field :available,      Boto::Boolean, required: false
  field :available_from, Date,          required: false
end

class Kitchen::Dishes::Create < Boto::Endpoint
  post "/dishes"
  status 201
  body Kitchen::DishInputSchema, form: true
  errors 422
  returns Kitchen::DishSchema

  def call(body:) = Kitchen::Dishes::Register.call(**body.to_h)
end
```

### O template

```erb
<%= form :dish, submit: :save, class: "space-y-5" do |f| %>
  <%= f.errors class: "text-sm text-red-700" %>

  <%= f.label :name, "Nome" %>
  <%= f.input :name, class: "input" %>
  <%= f.error :name, class: "error" %>

  <%= f.label :description, "Descrição" %>
  <%= f.textarea :description, rows: 3, class: "input" %>

  <%= f.label :station, "Praça" %>
  <%= f.select :station, Kitchen::Dish::STATION_LABELS, prompt: "Escolha…", class: "input" %>
  <%= f.error :station, class: "error" %>

  <%= f.label :price, "Preço (R$)" %>
  <%= f.input :price, class: "input" %>
  <%= f.error :price, class: "error" %>

  <%= f.label :prep_minutes, "Preparo (min)" %>
  <%= f.input :prep_minutes, class: "input" %>
  <%= f.error :prep_minutes, class: "error" %>

  <%= f.checkbox :available, "Disponível no cardápio" %>

  <%= f.label :available_from, "Disponível a partir de" %>
  <%= f.input :available_from, class: "input" %>

  <%= f.submit "Salvar prato", class: "rounded bg-black px-4 py-2 text-white" %>
<% end %>
```

O compilador reescreve cada chamada em HTML com as diretivas que já existem,
antes de ler o template. O trecho do nome vira:

```html
<form method="post" action="/kitchen/dishes" (submit.prevent)="save()" class="space-y-5">
  <input type="hidden" name="authenticity_token" [attr.value]="csrf_token">
  ...
  <label for="dish_name">Nome</label>
  <input name="name" id="dish_name" type="text" required maxlength="80"
         [(model)]="name"
         [attr.aria-invalid]="name_error ? 'true' : nil"
         aria-describedby="dish_name-error" class="input">
  <p id="dish_name-error" [hidden]="name_error.nil?" class="error"><%= name_error %></p>
  ...
</form>
```

### Os helpers

| Helper | Vira |
|---|---|
| `form :nome, submit: :acao, **attrs do \|f\|` | `<form method action (submit.prevent)>` com o `authenticity_token` |
| `f.input :campo, **attrs` | `<input>` com o `type` e as restrições do schema |
| `f.textarea :campo, **attrs` | `<textarea>` com `required` e `maxlength`, sem `type` |
| `f.select :campo, opcoes, prompt:, **attrs` | `<select required>` com as `<option>` |
| `f.checkbox :campo, "Rótulo", **attrs` | `<label><input type="checkbox"> Rótulo</label>`, nunca com `required` |
| `f.label :campo, "Texto", **attrs` | `<label for="nome_campo">` |
| `f.error :campo, **attrs` | `<p id="nome_campo-error" [hidden]>` com o erro do campo |
| `f.errors **attrs` | `<ul role="alert">` com os erros que não são de um campo |
| `f.submit "Texto", **attrs` | `<button type="submit">` |

- **O `form`:**
  - `method` e `action` vêm do verbo e da rota do endpoint do `form :nome` da
    view, com o `SCRIPT_NAME` na frente; o endpoint precisa ser `post`,
    `put`, `patch` ou `delete`;
  - `submit: :acao` liga o envio à ação da view; sem ele, o formulário é um
    POST nativo;
  - o `authenticity_token` entra sempre.
- **O que `f.input` tira do schema:**
  - `required` do campo obrigatório;
  - `type`: `number` para `Integer` e `BigDecimal`, `checkbox` para
    `Boto::Boolean`, `date` para `Date`, `datetime-local` para `Time`,
    `text` para o resto;
  - `min`/`max` do número, `minlength`/`maxlength` do texto, `pattern`;
  - `step` a partir do `scale:` do decimal (`0.01` com `scale: 2`).
- **As opções do `f.select`:**
  - um Hash ou um Array de pares (`[valor, rótulo]`), ou um Array de valores
    (o rótulo é o próprio valor);
  - uma constante (`Kitchen::Dish::STATION_LABELS`), lida no boot;
  - uma lista de um state com `value:` e `label:`
    (`f.select :dish_id, dishes, value: :id, label: :name`), que vira um
    `<% dishes.each %>` no template.
- **Atributos passados vencem os do schema.** `f.input :email, type: "email",
  placeholder: "..."` mantém o `type` e o `placeholder`; `required: false`
  tira o `required`.
- **Os `id`** levam o nome do form na frente (`dish_name`), então dois forms
  na mesma página não colidem.
- **Sem JavaScript:** os `name` fazem o mesmo formulário funcionar como POST
  nativo no endpoint com `form: true` (proposta 0066).

### Kits de UI: componentes vindos de gems

Um kit de UI é uma gem com componentes `Boto::Component` comuns, escritos
como num projeto web. Não há configuração no projeto: ele declara a gem no
próprio `Gemfile`, roda `boto bundle`, e os componentes da gem ficam
disponíveis nos templates pelo `selector` de cada um.

```ruby
# apps/painel/Gemfile
gem "boto-ui-acme"
```

Um componente do kit é igual a um componente do projeto:

```ruby
# boto-ui-acme/lib/boto/ui/acme/src/components/button.rb
class Boto::UI::Acme::Components::Button < Boto::Component
  selector "ui-button"
  prop :variant, String, default: "default"
  prop :disabled, Boto::Boolean, default: false
end
```

```erb
<%# boto-ui-acme/lib/boto/ui/acme/src/views/_components/button.html.erb %>
<button class="btn" [class]="{ 'btn-ghost' => variant == 'ghost', 'btn-outline' => variant == 'outline' }"
        [disabled]="disabled"><%= content %></button>
```

E é usado como qualquer componente:

```erb
<ui-card>
  <ui-badge variant="outline">Vegetariano</ui-badge>
  <ui-button variant="ghost" (click)="cancel">Cancelar</ui-button>
</ui-card>
```

- **O nome da tag é o `selector`** que o autor escreveu, como já é hoje.
- **Prefixo opcional.** Se o autor quiser o mesmo prefixo em todos, declara no
  `ui.rb`, e um `selector "button"` vira a tag `<ui-button>`:

  ```ruby
  # boto-ui-acme/lib/boto/ui/acme/ui.rb
  Boto::Web::UI.define :acme, prefix: "ui"
  ```

  Sem `prefix:`, o `selector` é usado como está.
- **Só no projeto que declara a gem.** No `boto run` a solution inteira roda
  num processo, com as gems de todos os projetos carregadas. Mesmo assim, o
  kit só vale no projeto cujo `Gemfile` o declara, pela mesma leitura que o
  `boto check` já faz para as gems dos plugins
  (`Gemfiles::GemCheck#declared_gems`). A imagem do `boto deploy` só leva
  as gems do projeto.
- **Mais de um kit no mesmo projeto** é permitido. Dois componentes com o mesmo
  seletor (de dois kits, ou de um kit e do projeto) param o boot com as duas
  classes e as gems.

#### O que o componente ganha para um kit funcionar

Dois recursos entram no `Boto::Component`, para todos os componentes, de
kit ou do projeto. Sem eles, um kit não consegue fazer um card, um diálogo ou
um campo de formulário.

- **Conteúdo filho (`content`).** Hoje a tag de um componente precisa fechar
  logo depois de abrir (`check_child_closed!`). Passa a aceitar conteúdo, e o
  template do componente diz onde ele entra com `<%= content %>`:

  ```erb
  <%# o template do kit %>
  <section class="card"><%= content %></section>
  ```

  ```erb
  <%# o template da view %>
  <ui-card>
    <h2><%= dish.name %></h2>
    <ui-button (click)="edit">Editar</ui-button>
  </ui-card>
  ```

  O conteúdo pertence a quem o escreveu: o `dish.name` e o `(click)="edit"`
  acima leem e chamam a view, não o card. Um componente sem `<%= content %>`
  com conteúdo na tag é erro de compilação.
- **`model` no componente.** Um componente declara um valor que quem o usa liga
  com `[(model)]`, como um `<input>`:

  ```ruby
  class Boto::UI::Acme::Components::Input < Boto::Component
    selector "input"
    model :value, String
    prop :error, String, required: false
    prop :type, String, default: "text"
    prop :required, Boto::Boolean, default: false
    prop :maxlength, Integer, required: false
  end
  ```

  ```erb
  <%# o template do kit: o [(model)] interno grava o value %>
  <input [attr.type]="type" [(model)]="value" [required]="required"
         [attr.maxlength]="maxlength" class="h-9 w-full rounded-md border px-3 text-sm">
  <p [hidden]="error.nil?" class="text-sm text-destructive"><%= error %></p>
  ```

  ```erb
  <%# o template da view %>
  <ui-input [(model)]="name" [error]="name_error" required="true"></ui-input>
  ```

  Quando o componente grava o `value`, no navegador ou numa ação dele, o
  state `name` da view muda junto; quando a view muda o `name`, o componente
  recebe o valor, como uma `prop`. Um componente tem no máximo um `model`.

#### `input` vira `prop`

O que um componente recebe de quem o usa passa a se chamar `prop`, para todo
`Boto::Component`, de kit ou do projeto:

```ruby
class Storefront::Components::BuyButton < Boto::Component
  selector "boto-buy-button"
  prop :product_id, Integer
  state :message, String, default: ""
end
```

- **Por quê:** com os formulários, `input` passa a ter três sentidos no mesmo
  template: o elemento `<input>`, o helper `f.input` e o que o componente
  recebe. `prop` tira a ambiguidade, e é o nome que quem vem de React ou Vue
  já conhece.
- **Mesma assinatura e mesmo comportamento:** `prop name, type, required:,
  default:, **constraints`, só leitura no componente, coagida pelo tipo,
  guardada no snapshot.
- **`input` continua funcionando na 2.x**, como alias depreciado:
  - em development e test, avisa uma vez por classe, com o arquivo e a linha
    e a troca (`input :x` -> `prop :x`);
  - o `boto check` lista as declarações com `input` (`warnings/`);
  - sai na 3.0, com a entrada no CHANGELOG.
- **O que muda junto:**
  - o gerador `boto g component` escreve `prop`;
  - os exemplos (`store`, `kitchen`), o guia de views e o capítulo 9 do
    tutorial passam a `prop`, com o tutorial rodado de novo
    (`site/_tutorial/replay.sh`);
  - as mensagens de erro do compilador e do registro dizem `prop`.
- **O que não muda:** a forma de passar na tag (`[variant]="..."` ou
  `variant="..."`) e os nomes internos do snapshot.

#### Componentes de kit nos formulários

Os helpers do `<%= form %>` aceitam um componente no lugar do elemento
nativo com `as:`:

```erb
<%= form :dish, submit: :save do |f| %>
  <%= f.input :name, as: "ui-input" %>
  <%= f.select :station, Kitchen::Dish::STATION_LABELS, as: "ui-select" %>
  <%= f.checkbox :available, "Disponível no cardápio", as: "ui-checkbox" %>
  <%= f.submit "Salvar prato", as: "ui-button" %>
<% end %>
```

A reescrita gera a tag do componente com o `[(model)]` no state do campo e
passa, como `prop`, só o que o componente declara entre `name`, `id`,
`type`, `required`, `min`, `max`, `minlength`, `maxlength`, `step`,
`pattern`, `options` e `error`. Um `as:` de um componente sem `model` (fora o
`f.submit`, que usa o conteúdo) é erro de compilação.

O `<form>` em si continua do `<%= form %>`, com o token, o `method` e o
`action`. Um kit que queira um visual próprio para o formulário entrega um
componente com `<%= content %>` para ir dentro dele.

#### Campos agrupados, como o `Field` do shadcn/ui

Um kit monta o agrupamento de campos (`Field`, `FieldSet`, `FieldGroup` no
shadcn/ui) com componentes que só têm `content`. Os `f.*` vão dentro deles:

```erb
<%= form :dish, submit: :save do |f| %>
  <ui-field-set legend="Prato">
    <ui-field description="Em reais">
      <%= f.label :price, "Preço" %>
      <%= f.input :price, as: "ui-input" %>
      <%= f.error :price, class: "text-sm text-destructive" %>
    </ui-field>
  </ui-field-set>
<% end %>
```

```erb
<%# o template do ui-field %>
<div class="field grid gap-2"><%= content %>
  <p [hidden]="description.nil?" class="text-sm text-muted-foreground"><%= description %></p>
</div>
```

```css
/* o CSS do ui-field: o estado de inválido vem do aria-invalid do f.input */
.field:has([aria-invalid="true"]) { color: var(--destructive); }
```

- **`f.*` dentro do conteúdo de um componente vale.** O bloco do `form` é
  textual: a reescrita roda antes da compilação, e o conteúdo é da view.
- **O inválido vem do `aria-invalid`** que o `f.input` já escreve, então o
  `ui-field` não recebe o erro como `prop`.
- **O label e o erro ficam com os helpers.** O `aria-describedby` do
  `f.input` aponta para o `id` que o `f.error` cria; um `ui-field` que
  desenhasse o erro quebraria esse vínculo.
- **A legenda é uma `prop` de texto**, porque não há slots com nome nesta
  versão.

#### Criar um kit

```sh
boto plugin new boto-ui-acme --ui acme [--prefix ui]
```

O gerador cria a mesma estrutura de um projeto web, dentro da gem:

```
boto-ui-acme/
├── lib/boto/ui/acme/ui.rb                    # Boto::Web::UI.define :acme, prefix: "ui"
├── lib/boto/ui/acme/src/components/          # Boto::UI::Acme::Components::*
├── lib/boto/ui/acme/src/views/_components/   # os templates (.html.erb e .css)
├── lib/boto/ui/acme/src/assets/hooks/        # hooks de JS
├── lib/boto/ui/acme/src/assets/application.css # tokens (@theme) e CSS base
└── test/                                     # testes com Boto::Component.render, sem app
```

- **O `ui.rb`** é o marcador que o Boto procura nas gems
  (`boto/ui/*/ui.rb`, como o `boto/templates/*/template.rb` dos templates de
  terceiros), com o nome e o prefixo opcional.
- **Os componentes** carregam sob `Boto::UI::<Nome>::Components`, então o nome
  do kit não entra no namespace de nenhum projeto.
- **Os hooks** são servidos em `/boto-web/hooks/<nome do kit>/`.
- **O CSS do kit** entra no CSS do projeto.
  - Com Tailwind, depois do `@import "tailwindcss"`, e a pasta do kit entra
    como `@source`, sem caminho escrito à mão.
  - Sem Tailwind, entra como CSS comum. Um kit que usa classes do Tailwind,
    instalado num projeto sem a `tailwindcss-ruby`, para o boot com a
    mensagem de como ligar.
  - O CSS com escopo de cada componente (`.css` ao lado do template) vale
    como no projeto.

### Na view

```ruby
form name, Endpoint, store: nil
submit(name, **extra) # => o retorno do endpoint, ou nil num 422
reset(name)           # volta os campos ao default e limpa os erros

# Boto::View::EndpointError ganha:
error.errors # => { "name" => ["is required"], "items[0].quantity" => [...] }
```

- **`form`** lê o `body` do endpoint no boot:
  - cada campo escalar do primeiro nível vira um `state` com o tipo, o
    `required: false` e as restrições do campo;
  - cada campo também ganha um `state :<campo>_error, String, required:
    false`;
  - o form ganha um `state :<nome>_errors, [String]` para os erros que não
    são de um campo do form (`items[0].quantity`, ou um 422 sem param),
    com o caminho na frente da mensagem;
  - `store:` vale para os campos, nunca para os erros;
  - listas e schemas aninhados ficam de fora: a view os passa no `submit`.
- **`submit`** limpa os erros e chama `call_endpoint(Endpoint, body:)` com os
  campos e o `extra`. Num 422, distribui os erros, chama
  `browser.focus("#<nome>_<primeiro campo inválido>")` e devolve `nil`. Os
  outros erros sobem como `EndpointError`, como hoje.

### Atualização no navegador

Os helpers não rodam no request: são reescritos no boot em HTML com
`[(model)]`, e tudo o que vem depois é o caminho de hoje.

- **Análise:** o `[(model)]="name"` passa pela checagem de que `name` é um
  state, que o `form` declarou.
- **Primeiro desenho:** o servidor escreve o `value` atual do state.
- **No navegador:** a cada digitação, o `assignModel` do runtime grava o state
  pelo tipo, e tudo o que lê o campo no template é redesenhado.
- **Na ação:** o `submit` lê os states, que já têm o que foi digitado.

Os campos são states comuns. Um `computed` ou um trecho do template que lê
`price` muda a cada tecla, sem ida ao servidor. Um `<input [(model)]>`
escrito à mão no mesmo template continua valendo.

### Erros de compilação

Levantam no boot, com arquivo e linha, e o `boto check` os mostra:

- `form :nome` sem um `form :nome` na view;
- campo que não está no form, como `f.input :foo`;
- argumento que não é literal, constante ou state, como uma chamada de
  método ou variável local;
- `f.*` fora do bloco do `form`, ou um `form` dentro de outro (um `f.*` no
  conteúdo de um componente dentro do bloco está dentro do `form`);
- um `[(model)]` escrito à mão no mesmo campo que um `f.*`;
- um `Boto::Helper` do projeto com o nome `form`;
- `as:` com um seletor que não é componente, ou com um componente sem
  `model`;
- conteúdo na tag de um componente sem `<%= content %>`;
- `[(model)]` na tag de um componente sem `model`.

## Estrutura

Na gem `boto-rb-web`, exceto onde indicado.

**Formulários:**

- `lib/boto/view/form.rb` (`Boto::View::Form`): lê o schema do endpoint,
  declara os states e guarda os campos, montado uma vez no `form`.
- `lib/boto/view/form_submission.rb`: o `submit`, o `reset` e a
  distribuição dos erros.
- `lib/boto/view.rb`: o `form`, o `submit`, o `reset` e o
  `EndpointError#errors`.
- `lib/boto/component.rb`: o `messages_of` passa a guardar o `param` junto.
- `lib/boto/web/compiler/form_helpers.rb`: a passagem que reescreve o
  `form` e os `f.*` em HTML antes do `Template.parse`.
  - Lê cada chamada com o Prism.
  - Mantém o número de linhas do trecho original, para os erros seguintes
    apontarem a linha certa.
- `lib/boto/web/compiler/form_helpers/attributes.rb`: os atributos HTML a
  partir do campo e das `Boto::Types::Constraints`, e as `prop` de um
  componente do `as:`.
- `lib/boto/web/compiler/form_helpers/options.rb`: as `<option>` de um
  Hash, Array, constante ou state.

**Componentes (para todos, de kit ou do projeto):**

- `lib/boto/component.rb` e `lib/boto/component/definition.rb`: o `model`, a
  `prop` e o `input` como alias depreciado.
- `boto-rb-cli`: o gerador `component` escreve `prop`, e o `boto check` avisa
  sobre `input` (`warnings/deprecated_input.rb`).
- `lib/boto/web/compiler/analysis/walker.rb`: aceita conteúdo na tag de um
  componente com `<%= content %>`, analisado no escopo de quem o escreveu, e
  `[(model)]` na tag de um componente com `model`.
- `assets/boto-web/runtime/`: o conteúdo filho redesenhado pelo dono, e a
  escrita do `model` do filho levada ao state do pai.

**Kits de UI:**

- `lib/boto/web/ui.rb` (`Boto::Web::UI`): o `define`, a descoberta em
  `boto/ui/*/ui.rb` das gems do bundle e o filtro pelas gems que o projeto
  declara.
- `boto-rb` (core): o boot passa ao `Boto::Web::AppExtension` os nomes das
  gems que o `Gemfile` do projeto declara, lidos pelo CLI.
- `lib/boto/web/registry.rb`: os componentes dos kits do projeto entram no
  registro, com o prefixo; o `TemplateLocator` acha os templates na pasta
  da gem.
- `lib/boto/web/hooks.rb`: serve os hooks de cada kit em
  `/boto-web/hooks/<kit>/`.
- `lib/boto/web/stylesheet.rb`: o CSS e o `@source` de cada kit no CSS do
  projeto.

**`boto-rb-cli`:**

- `boto plugin new <gem> --ui <nome> [--prefix p]` gera o esqueleto do kit,
  com um componente de exemplo e o teste dele;
- o `boto check`:
  - lista os kits ativos em cada projeto web;
  - mostra os erros de compilação acima;
- o aviso de state com nome de segredo (`warnings/secret_state.rb`) passa a
  valer também para os campos de um `form`.

**Exemplos:**

- a página de novo pedido do `kitchen` passa a usar o `form` (o campo da
  mesa) e o `submit` com os itens no `extra`;
- o `kitchen` ganha a página de cadastro de prato, que mostra os tipos de
  campo.

**Kit de teste:** um kit mínimo nos testes da `boto-rb-web`, com um card
(`content`), um input (`model`), um hook e um CSS, usado pelos testes e pelo
e2e. Um kit oficial, inspirado no shadcn/ui, é outra proposta.

**Site:** o guia do template web (en e pt-BR) ganha as seções de
formulários, de conteúdo e `model` nos componentes e de kits de UI (com o
exemplo de campos agrupados, como o `Field` do shadcn/ui); a
referência ganha os helpers, o `content`, o `model`, o `Boto::Web::UI` e o
`--ui` do `boto plugin new`.

## Fase do roadmap

2.x, junto da proposta 0056 (exemplos): a necessidade veio do `kitchen`.

## Performance

- **No boot:**
  - o `form` lê o schema uma vez e declara states comuns;
  - a reescrita dos helpers roda uma vez por template, antes da compilação
    que já existe;
  - os kits são descobertos uma vez, e os componentes deles entram no
    registro como os do projeto.
- **Por request:**
  - nada de novo no caminho de quem não usa `form`, `content` nem `model`;
  - um componente de kit custa o mesmo que um componente do projeto;
  - um `submit` monta um Hash com os campos e, num 422, uma escrita de state
    por campo com erro, como o código à mão de hoje.
- **Runtime JS:**
  - os formulários com elementos nativos não somam bytes: a reescrita só usa
    `[(model)]`, `[attr.*]`, `[hidden]` e `(submit)`;
  - o `content` e o `model` somam bytes ao runtime, que hoje está em 15,9 KB
    de 16 KB (`scripts/size.js`);
  - os hooks dos kits são arquivos à parte, como os do projeto, e não contam.

### Ponto em aberto: o orçamento do runtime

O `content` e o `model` mexem no runtime, e sobram cerca de 450 bytes no
orçamento. A primeira task do plano mede o custo real. Se não couber, as
saídas são, nessa ordem:

1. enxugar o runtime atual para abrir espaço;
2. pôr o `content` e o `model` num arquivo à parte (`boto-web/components.js`),
   baixado só pelas páginas que usam um componente com eles;
3. subir o orçamento, com o número medido e a justificativa no CHANGELOG.

## Segurança

- **Os campos são states, então vão no snapshot.**
  - O snapshot é assinado, mas não cifrado.
  - Por isso o `form` recusa no boot um campo com nome de segredo
    (`password`, `token`, `secret`...), pela mesma regra do aviso que o
    `boto check` já dá para states.
  - Login continua sendo um formulário nativo, como no `kitchen`.
- **CSRF:**
  - o `form` sempre põe o `authenticity_token`, então o POST nativo passa no
    `:csrf`;
  - o `submit` passa pelo `call_endpoint`, que já roda a pilha do endpoint.
- **Validação continua no servidor.** Os atributos HTML são conforto: o
  endpoint valida o body como hoje, e o 422 é a fonte dos erros.
- **Escape:**
  - rótulos, `prompt:`, opções e mensagens de erro saem escapados;
  - os atributos passados são escapados como os de qualquer tag.
- **Só literais na reescrita:** os argumentos são lidos no boot como literal,
  constante ou state, então nenhum código do template roda durante a
  compilação.
- **Um kit é código de uma gem**, com a mesma confiança de qualquer gem do
  `Gemfile`. O que ele traz passa pelas mesmas regras do projeto:
  - os componentes passam pela checagem de camada (`Boto::ViewLayer`) e pelo
    subconjunto do compilador;
  - os hooks são servidos com `nosniff`, como os do projeto.
- **O `model` só escreve no state ligado.** O filho grava o próprio `model`, e
  o runtime o leva ao state que a view ligou com `[(model)]`; o filho não
  alcança nenhum outro state da view. O valor passa pela coerção do tipo do
  state da view, como hoje num `<input>`.

## Compatibilidade

- **Semver:** minor. Tudo é novo; o `EndpointError#messages` continua igual, e
  um componente sem `content` nem `model` funciona como hoje.
- **`input` depreciado, não removido:** os componentes de hoje sobem sem
  mudança, com um aviso em development e test; a remoção fica para a 3.0.
- **Nome reservado:** `form` passa a ser reservado nos templates do
  `boto-rb-web`. Um `Boto::Helper` do projeto com esse nome para o boot com a
  mensagem de troca. Os exemplos e os testes não têm esse helper.
- **Seletores:** um seletor repetido entre o projeto e um kit, ou entre dois
  kits, para o boot. Instalar um kit nunca troca um componente do projeto em
  silêncio.
- **Remover um kit** faz o boot parar com cada tag que deixou de existir, com
  arquivo e linha.
- **CHANGELOG (Deprecated):** `input` no `Boto::Component`, trocado por
  `prop`; sai na 3.0.
- **CHANGELOG (Added):** `form`, `submit` e `reset` na `Boto::View`, os
  helpers de formulário nos templates, o `content`, o `model` e a `prop` nos
  componentes, os kits de UI (`Boto::Web::UI.define` e o
  `boto plugin new --ui`) e o `EndpointError#errors`.

## Testes planejados

- **`form` na view:**
  - declara um state por campo escalar, com tipo e restrições do schema, e os
    states de erro;
  - ignora listas e schemas aninhados;
  - passa o `store:` para os campos;
  - recusa um campo com nome de segredo e um endpoint sem `body`.
- **`submit`:**
  - no sucesso, devolve o retorno do endpoint;
  - num 422, distribui os erros por campo, põe os outros em
    `<nome>_errors`, foca o primeiro campo inválido e devolve `nil`;
  - um 409 sobe como `EndpointError`.
- **`reset`:** volta os defaults e limpa os erros.
- **`EndpointError#errors`:** agrupa por `param`.
- **Reescrita dos helpers:**
  - o `form`, com `method`, `action` com prefixo, token e `(submit.prevent)`;
    sem `submit:`, sem o `(submit.prevent)`;
  - `f.input` para cada tipo (`Integer`, `BigDecimal` com `scale:`,
    `Boolean`, `Date`, `Time`, `String` com `max:` e `pattern:`);
  - `f.textarea`, `f.checkbox` (sem `required`), `f.label`, `f.error`,
    `f.errors` e `f.submit`;
  - `f.select` com Hash, Array de pares, Array de valores, constante e state;
  - atributo passado vence o do schema;
  - os `id` com o nome do form;
  - `as:` gera a tag do componente com o `[(model)]` e só as `prop` que ele
    declara;
  - o número de linhas do template se mantém;
  - cada erro de compilação da lista acima, com arquivo e linha.
- **`content`:**
  - o conteúdo entra onde está o `<%= content %>`, no servidor e no
    navegador;
  - um state da view lido no conteúdo atualiza sem redesenhar o filho, e uma
    ação no conteúdo chama a view;
  - um componente sem `<%= content %>` com conteúdo na tag é erro de
    compilação;
  - `f.input` e `f.error` no conteúdo de um componente dentro do `form`
    geram os mesmos atributos, com o `[(model)]` no state da view.
- **`model`:**
  - o filho grava o `value` e o state da view muda, no navegador e numa ação
    do filho;
  - a view muda o state e o filho recebe;
  - o valor passa pela coerção do state da view;
  - `[(model)]` num componente sem `model`, e dois `model` no mesmo
    componente, são erros.
- **`prop`:**
  - declara, coage, tem default e é só leitura, como o `input` de hoje;
  - o `input` continua funcionando e avisa uma vez por classe em development
    e test, com arquivo e linha;
  - o `boto check` lista as declarações com `input`;
  - o gerador `component` escreve `prop`.
- **Kits de UI:**
  - `Boto::Web::UI` acha o kit de teste numa gem do bundle;
  - o kit vale no projeto cujo `Gemfile` declara a gem e não vale em outro
    projeto da mesma solution, no mesmo processo;
  - o `prefix:` vira parte do seletor; sem ele, o seletor fica como está;
  - seletor repetido entre o projeto e um kit, ou entre dois kits, para o
    boot;
  - os componentes do kit renderizam com os templates e o CSS com escopo da
    gem;
  - os hooks do kit são servidos em `/boto-web/hooks/<kit>/`;
  - o CSS e o `@source` entram no CSS com Tailwind; um kit com classes do
    Tailwind num projeto sem a gem para o boot;
  - o `boto plugin new --ui` gera um kit que passa nos próprios testes e
    sobe num projeto web gerado.
- **Orçamento:** o `scripts/size.js` mede o runtime com o `content` e o
  `model` (veja o ponto em aberto).
- **Ponta a ponta (Playwright):**
  - no cadastro de prato do `kitchen`, um preço com três casas mostra o erro
    ao lado do campo, com o foco nele;
  - o campo digitado atualiza um trecho do template que o lê;
  - na página de novo pedido, a mesa vazia é barrada pelo navegador;
  - com o kit de teste, um `f.input ..., as:` grava o state da view e um card
    com conteúdo chama a ação da view.

## Fora de escopo

- **Erros sem JavaScript:** um POST nativo com 422 segue caindo na
  `Boto::Web::ErrorPage`. Renderizar a view de novo com os erros é outra
  proposta.
- **Campos aninhados e listas** (`items[0].quantity` ao lado da linha): ficam
  em `<nome>_errors` nesta versão.
- **Upload (`Boto::FormFile`):** pede `multipart/form-data`, que o `form:
  true` recusa.
- **Grupo de radio para enum:** o `f.select` cobre o enum nesta versão.
- **Gerador:** o `boto g view` não gera formulário.
- **Um kit oficial:** o kit inspirado no shadcn/ui é outra proposta; esta só
  cria o mecanismo e o kit de teste.
- **Vários pontos de conteúdo (slots com nome):** um componente tem um
  `content` só nesta versão.
- **Copiar o kit para o projeto**, como o `npx shadcn add`: fica para quando
  um kit oficial existir.

## Alternativas descartadas

- **Diretivas `[field]` e `[error]` no HTML:** a primeira versão desta
  proposta. Não trazem o token, o `action` nem o `label`, e o `select` e o
  `textarea` ficavam por conta do autor.
- **Helpers Ruby comuns, que rodam no request e devolvem HTML:** a string
  não tem `[(model)]`, então o campo não atualizaria no navegador.
- **Um `Boto::Component` de formulário que guarda os campos:** o estado
  ficaria isolado no filho; o `model` resolve isso campo a campo, com o
  estado na view.
- **Campos de kit declarados no `ui.rb` (`ui.field :input, class: ...`)**, uma
  versão anterior desta proposta: um segundo jeito de escrever UI, ao lado
  dos componentes. Com `content` e `model`, um componente comum faz o mesmo.
- **Ligar o kit no `config/app.rb` (`app.web ui: :acme`):** uma linha a mais
  sem ganho; a gem no `Gemfile` já diz o que o projeto usa, e o filtro por
  projeto mantém o isolamento.
- **Atributos padrão no `config/app.rb` (`app.web form_defaults:`):** dava o
  visual dos campos, mas não entregava componentes, hooks nem CSS.
- **Prefixo obrigatório no kit:** o `selector` já é o nome da tag, e a
  colisão de seletores para o boot; o prefixo fica como conveniência.
- **Erros num state `Hash`:** o `f.error` precisaria de uma busca no
  navegador, com bytes de runtime que o orçamento não tem.
- **`[(model)]="dish.name"` com caminho:** pede código novo no runtime e passa
  do orçamento de 16 KB.
- **Capturar o bloco do `form` em tempo de execução, como o `form_with` do
  Rails:** o template roda no navegador, onde não há ERB; a reescrita no boot
  dá o mesmo resultado sem isso.
