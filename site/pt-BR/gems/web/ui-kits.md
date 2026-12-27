---
title: Criando kits de UI
parent: Web
grand_parent: Gems
lang: pt-BR
permalink: /gems/web/ui-kits/
nav_order: 10
---

# Criando kits de UI

Um kit de UI é uma gem com componentes, templates, hooks e CSS, escritos como num projeto web. Um projeto usa o kit declarando a gem no próprio `Gemfile` e rodando `boto bundle`; os componentes do kit passam a funcionar nos templates do projeto pelas tags. O kit só vale no projeto que declara a gem, mesmo no `boto run`, em que a solution inteira roda num processo, e a imagem do `boto deploy` leva só as gems do projeto:

```ruby
gem "boto-ui-acme"
```
{: data-file="apps/painel/Gemfile" }

```erb
<ui-button variant="outline" (click)="cancel">Cancelar</ui-button>
```
{: data-file="apps/painel/src/views/orders/index.html.erb" }

- **A tag:** o `selector` do kit com o prefixo do kit na frente, quando ele declara um (`Boto::Web::UI.define :acme, prefix: "ui"`): o seletor `button` vira `<ui-button>`. Sem prefixo, o seletor é a própria tag.
- **Hooks:** o hook de um kit leva o nome do kit na frente, `hook="acme/autosize"`, e o módulo é servido em `/boto-web/hooks/acme/autosize.js`. Na gem, o arquivo é `src/assets/hooks/autosize.js`. Os hooks do projeto mantêm o nome simples.
- **CSS:** o `application.css` do kit entra no CSS do projeto. Sem Tailwind, vem primeiro, então as regras do projeto o sobrescrevem; com Tailwind, vem depois do `@import "tailwindcss"`, e a pasta do kit entra como `@source`. Um kit que usa classes do Tailwind num projeto sem a `tailwindcss-ruby` para o boot, com o jeito de ligá-la.
- **Colisão:** dois componentes com a mesma tag, de dois kits ou de um kit e do projeto, param o boot, com as duas classes e as duas gems nomeadas. O `boto check` mostra os kits de cada projeto web numa linha (`ui kits: acme (boto-ui-acme, prefix ui)`) e falha numa colisão.

## Campos agrupados com um kit

Um kit pode agrupar campos de formulário como o `Field` do shadcn/ui: os componentes dele só têm `content`, e os helpers `f.*` ficam dentro deles. O rótulo e o erro ficam com os helpers, porque o `aria-describedby` do `f.input` aponta para o `id` que o `f.error` cria:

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
{: data-file="apps/painel/src/views/dishes/new.html.erb" }

```erb
<div class="field grid gap-2"><%= content %>
  <p [hidden]="description.nil?" class="text-sm text-muted-foreground"><%= description %></p>
</div>
```
{: data-file="boto-ui-acme/lib/boto/ui/acme/src/views/_components/field.html.erb" }

```css
/* o estado de inválido vem do aria-invalid que o f.input escreve */
.field:has([aria-invalid="true"]) { color: var(--destructive); }
```
{: data-file="boto-ui-acme/lib/boto/ui/acme/src/views/_components/field.css" }

- **Os `f.*` dentro do conteúdo de um componente funcionam:** o form é reescrito antes da compilação, e o conteúdo é da view.
- **O inválido vem do `aria-invalid`** que o `f.input` já escreve, então o `ui-field` não recebe o erro como `prop`.
- **A legenda é uma `prop` de texto,** porque esta versão não tem slots com nome.
- **Um componente pode desenhar um campo de duas formas:** com um `model`, ligado pelo `f.input :c, as:`, ou envolvendo o campo com `content`, como acima. Veja [Formulários]({{ '/gems/web/forms/' | relative_url }}).

## Criar um kit

```sh
boto plugin new boto-ui-acme --ui acme --prefix ui
```

O gerador cria o kit dentro da gem: o `ui.rb` (o marcador que o `Boto::Web::UI` procura), um componente `button` com o template e o CSS, a pasta `hooks/`, o `application.css` e um teste que renderiza o componente sem app. Os componentes carregam sob `Boto::UI::Acme::Components`, então o nome do kit fica fora do namespace de todo projeto.

```
boto-ui-acme/
├── lib/boto/ui/acme/ui.rb                       # Boto::Web::UI.define :acme, prefix: "ui"
└── lib/boto/ui/acme/src/
    ├── components/button.rb                     # Boto::UI::Acme::Components::Button
    ├── views/_components/button.html.erb        # o template do componente
    ├── views/_components/button.css             # o estilo com escopo do componente
    └── assets/
        ├── application.css                      # CSS global do kit
        └── hooks/                               # os módulos JavaScript do kit
test/components/button_test.rb                   # Boto::Component.render, sem app
```
{: data-file="boto-ui-acme/" }

- `--prefix` precisa de `--ui`, e `boto` é um prefixo reservado. O gemspec gerado depende de `boto-rb-web`.
