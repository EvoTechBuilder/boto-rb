---
title: Kit de UI oficial
parent: Web
grand_parent: Gems
lang: pt-BR
permalink: /gems/web/ui/
nav_order: 9
---

# Kit de UI oficial

A `boto-rb-ui` é o kit de UI oficial para projetos web: botões, campos, tabelas, um diálogo e mais, com tema claro e escuro. As peças desta página são ao vivo, desenhadas com o CSS do próprio kit.

## Instalar

Declare a gem no `Gemfile` do projeto e rode `boto bundle`. O CSS do kit entra no CSS do projeto, sem nada para configurar:

```ruby
gem "boto-rb-ui"
```
{: data-file="apps/painel/Gemfile" }

```bash
boto bundle
```

Quase toda peça é uma classe no elemento nativo. Ela funciona na view, no componente, no layout e nos helpers de formulário, aceita `(click)`, `[disabled]` e `aria-*` como qualquer tag, e não custa nada por request. O `ui-dialog` e o `ui-select` são os únicos componentes, porque são as únicas peças com comportamento: um componente é uma raiz com estado e um snapshot próprio.

## Botão

Use `ui-button` num `<button>` ou num `<a>`.

{% include ui/demo.html name="button" title="Botão" height=70 code=true %}

| Atributo | Valores | Sem ele |
| --- | --- | --- |
| `data-variant` | `outline`, `ghost`, `destructive` | a cor primária |
| `data-size` | `sm` | o tamanho normal |

## Selo

Use `ui-badge` num `<span>`, para uma situação ou uma contagem.

{% include ui/demo.html name="badge" title="Selo" height=60 code=true %}

| Atributo | Valores | Sem ele |
| --- | --- | --- |
| `data-variant` | `outline`, `destructive` | a cor primária |

## Alerta

Use `ui-alert` num bloco com uma mensagem.

{% include ui/demo.html name="alert" title="Alerta" height=140 code=true %}

| Atributo | Valores | Sem ele |
| --- | --- | --- |
| `data-variant` | `destructive` | uma mensagem neutra |

## Card

Use `ui-card` em qualquer bloco. Ele não tem variação.

{% include ui/demo.html name="card" title="Card" height=160 code=true %}

## Tabela

Use `ui-table` na `<table>`. As linhas e as células não precisam de classe.

{% include ui/demo.html name="table" title="Tabela" height=160 code=true %}

## Campo e entrada

O `ui-input` vai num `<input>`, num `<textarea>` ou num `<select>`. O `ui-field` vai no bloco que agrupa o rótulo, o controle e o erro.

{% include ui/demo.html name="field" title="Campo e entrada" height=380 %}

Numa view, os helpers de formulário recebem as classes:

```erb
<%= form :dish, submit: :save do |f| %>
  <%= f.errors class: "ui-alert", "data-variant": "destructive" %>
  <div class="ui-field">
    <%= f.label :price, "Preço" %>
    <%= f.input :price, class: "ui-input" %>
    <%= f.error :price %>
  </div>
  <%= f.submit "Salvar", class: "ui-button" %>
<% end %>
```
{: data-file="apps/painel/src/views/dishes/new.html.erb" }

- **A borda de erro** vem do `aria-invalid="true"`, que o `f.input` escreve quando o endpoint recusa o campo.
- **O texto do erro** é o do `f.error`, que ganha a cor dentro do `ui-field`.

## Select

O `<ui-select>` desenha um botão e uma lista com a aparência do kit, a mesma em todo navegador, sobre um `<select>` nativo.

{% include ui/demo.html name="select" title="Seleção" height=360 %}

Num formulário, `as: "ui-select"` envolve o campo do `f.select`. O rótulo e o erro ficam com os helpers:

```erb
<div class="ui-field">
  <%= f.label :category, "Categoria" %>
  <%= f.select :category, CATEGORIES, prompt: "Escolha", as: "ui-select" %>
  <%= f.error :category %>
</div>
```
{: data-file="apps/painel/src/views/dishes/new.html.erb" }

Um Hash de Hashes em `CATEGORIES` faz os grupos, como em [Formulários]({{ '/gems/web/forms/' | relative_url }}). Escrito à mão, o `<ui-select>` envolve um `<select>` comum, com `<optgroup>` e `<hr>`:

```erb
<label for="category">Categoria</label>
<ui-select>
  <select id="category" [(model)]="category">
    <option value="">Escolha</option>
    <optgroup label="Frutas">
      <option value="apple">Maçã</option>
      <option value="grape" disabled>Uva</option>
    </optgroup>
    <hr>
    <optgroup label="Legumes">
      <option value="carrot">Cenoura</option>
    </optgroup>
  </select>
</ui-select>
```
{: data-file="apps/painel/src/views/dishes/new.html.erb" }

| HTML | Na lista |
| --- | --- |
| `<option>` | um item, com o texto como rótulo |
| `<optgroup label="...">` | um grupo, com o rótulo como título |
| `<hr>` | uma linha separadora |
| `<option value="">` primeiro, ou `prompt:` | o placeholder: o botão o mostra enquanto nada foi escolhido |
| `disabled` no `<select>`, num `<optgroup>` ou numa `<option>` | o controle, o grupo ou o item não pode ser escolhido |

- **Sem props e sem `model`:** tudo se escreve no `<select>`, com os nomes do HTML: `[(model)]`, `required`, `name` e `disabled`. A lista só o desenha.
- **Teclado:** uma seta, Enter, Espaço ou uma letra abre a lista. As setas, Home, End, PageUp e PageDown trocam de item e pulam os desabilitados; uma letra vai ao item que começa com ela. Enter, Espaço ou Tab escolhem, e Esc fecha a lista sem escolher.
- **Antes de o JavaScript carregar,** aparece o `<select>` nativo, e ele funciona.
- **O `<select multiple>` continua nativo.**
- **Cada `ui-select` é um componente** com um snapshot próprio. Numa tabela com um select por linha, use `<select class="ui-input">`, que não custa nada por request.
- **No celular,** a lista é a do kit, não a do sistema.

## Diálogo

O `<ui-dialog>` é uma janela modal: o resto da página fica fora de alcance enquanto ele está aberto.

{% include ui/demo.html name="dialog" title="Diálogo" height=260 %}

```erb
<button type="button" class="ui-button" (click)="confirming = true">Excluir</button>

<ui-dialog [(model)]="confirming" title="Excluir o prato?">
  <p>Isso não pode ser desfeito.</p>
  <button type="button" class="ui-button" data-variant="destructive" (click)="destroy">Excluir</button>
</ui-dialog>
```
{: data-file="apps/painel/src/views/orders/index.html.erb" }

| Atributo | Tipo | O que faz |
| --- | --- | --- |
| `[(model)]` | um state `Boto::Boolean` da view | `true` abre o diálogo e `false` fecha |
| `title` | `String`, obrigatório | o título visível e o nome acessível |

- **Teclado:** Esc fecha o diálogo e grava `false` no state. Tab fica dentro dele.
- **Foco:** entra no diálogo quando ele abre, e volta ao botão que o abriu quando ele fecha.
- É o `<dialog>` nativo, aberto com `showModal()`.

## Cores e cantos

As cores e o raio dos cantos são variáveis de CSS. O projeto as troca no próprio CSS:

```css
:root {
  --ui-primary: #0f766e;
  --ui-radius: 0.25rem;
}

[data-theme="dark"] {
  --ui-primary: #2dd4bf;
}
```
{: data-file="apps/painel/src/assets/application.css" }

| Variável | Onde é usada |
| --- | --- |
| `--ui-background` | o fundo de cards, campos, alertas e diálogos |
| `--ui-foreground` | o texto |
| `--ui-muted-foreground` | o texto secundário, como o cabeçalho de uma tabela |
| `--ui-border` | as bordas |
| `--ui-primary`, `--ui-primary-foreground` | o botão principal e o selo, e o texto sobre eles; a primeira é também o anel de foco |
| `--ui-destructive`, `--ui-destructive-foreground` | erros e ações destrutivas, e o texto sobre elas |
| `--ui-radius` | os cantos arredondados |

Os valores padrão estão no [CSS do kit](https://github.com/EvoTechBuilder/boto-rb/blob/main/gems/boto-rb-ui/lib/boto/ui/core/src/assets/application.css). O texto tem contraste AA nos dois temas; confira de novo quando trocar uma cor.
{: .note }

## Tema escuro

O tema escuro liga com `<html data-theme="dark">`, no layout do projeto. Uma variável trocada só no `:root` vale nos dois temas; para outro valor no escuro, troque-a também em `[data-theme="dark"]`, como acima.

## Mudar uma peça

As regras do kit ficam em `@layer components`, então o projeto sempre vence: qualquer regra do CSS dele fora de camada as sobrescreve, e com Tailwind as utilities também, como em `class="ui-button mt-4"`.

{% include ui/demo_script.html %}
