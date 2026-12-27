---
title: Official UI kit
parent: Web
grand_parent: Gems
lang: en
permalink: /gems/web/ui/
nav_order: 9
---

# Official UI kit

`boto-rb-ui` is the official UI kit for web projects: buttons, fields, tables, a dialog and more, with a light and a dark theme. The pieces on this page are live, drawn with the kit's own CSS.

## Install

Declare the gem in the project's `Gemfile` and run `boto bundle`. The kit's CSS joins the project's CSS, with nothing to configure:

```ruby
gem "boto-rb-ui"
```
{: data-file="apps/painel/Gemfile" }

```bash
boto bundle
```

Almost every piece is a class on the native element. It works in the view, the component, the layout and the form helpers, takes `(click)`, `[disabled]` and `aria-*` like any tag, and costs nothing per request. The `ui-dialog` and the `ui-select` are the only components, because they are the only pieces with behavior: a component is a root with state and a snapshot of its own.

## Button

Use `ui-button` on a `<button>` or on an `<a>`.

{% include ui/demo.html name="button" title="Button" height=70 code=true %}

| Attribute | Values | Without it |
| --- | --- | --- |
| `data-variant` | `outline`, `ghost`, `destructive` | the primary color |
| `data-size` | `sm` | the normal size |

## Badge

Use `ui-badge` on a `<span>`, for a status or a count.

{% include ui/demo.html name="badge" title="Badge" height=60 code=true %}

| Attribute | Values | Without it |
| --- | --- | --- |
| `data-variant` | `outline`, `destructive` | the primary color |

## Alert

Use `ui-alert` on a block with a message.

{% include ui/demo.html name="alert" title="Alert" height=140 code=true %}

| Attribute | Values | Without it |
| --- | --- | --- |
| `data-variant` | `destructive` | a neutral message |

## Card

Use `ui-card` on any block. It has no variant.

{% include ui/demo.html name="card" title="Card" height=160 code=true %}

## Table

Use `ui-table` on the `<table>`. The rows and the cells need no class.

{% include ui/demo.html name="table" title="Table" height=160 code=true %}

## Field and input

`ui-input` goes on an `<input>`, a `<textarea>` or a `<select>`. `ui-field` goes on the block that groups the label, the control and the error.

{% include ui/demo.html name="field" title="Field and input" height=380 %}

In a view, the form helpers take the classes:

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

- **The error border** comes from `aria-invalid="true"`, which `f.input` writes when the endpoint refuses the field.
- **The error text** is the one from `f.error`, which gets its color inside the `ui-field`.

## Select

`<ui-select>` draws a button and a list with the kit's look, the same in every browser, over a native `<select>`.

{% include ui/demo.html name="select" title="Select" height=360 %}

In a form, `as: "ui-select"` wraps the field of `f.select`. The label and the error stay with the helpers:

```erb
<div class="ui-field">
  <%= f.label :category, "Categoria" %>
  <%= f.select :category, CATEGORIES, prompt: "Escolha", as: "ui-select" %>
  <%= f.error :category %>
</div>
```
{: data-file="apps/painel/src/views/dishes/new.html.erb" }

A Hash of Hashes in `CATEGORIES` makes the groups, as in [Forms]({{ '/gems/web/forms/' | relative_url }}). Written by hand, the `<ui-select>` wraps a plain `<select>`, with `<optgroup>` and `<hr>`:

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

| HTML | In the list |
| --- | --- |
| `<option>` | an item, with its text as the label |
| `<optgroup label="...">` | a group, with the label as its title |
| `<hr>` | a separator line |
| `<option value="">` first, or `prompt:` | the placeholder: the button shows it while nothing is chosen |
| `disabled` on the `<select>`, an `<optgroup>` or an `<option>` | the whole control, the group or the item cannot be chosen |

- **No props and no `model`:** everything is written on the `<select>`, with the HTML names: `[(model)]`, `required`, `name` and `disabled`. The list only draws it.
- **Keyboard:** an arrow, Enter, Space or a letter opens the list. The arrows, Home, End, PageUp and PageDown move between the items and skip the disabled ones; a letter goes to the item that starts with it. Enter, Space or Tab choose, and Esc closes the list without choosing.
- **Before the JavaScript loads,** the native `<select>` shows, and it works.
- **`<select multiple>` stays native.**
- **Each `ui-select` is a component** with a snapshot of its own. In a table with one select per row, use `<select class="ui-input">`, which costs nothing per request.
- **On a phone,** the list is the kit's, not the system's.

## Dialog

`<ui-dialog>` is a modal window: the rest of the page stays out of reach while it is open.

{% include ui/demo.html name="dialog" title="Dialog" height=260 %}

```erb
<button type="button" class="ui-button" (click)="confirming = true">Excluir</button>

<ui-dialog [(model)]="confirming" title="Excluir o prato?">
  <p>Isso não pode ser desfeito.</p>
  <button type="button" class="ui-button" data-variant="destructive" (click)="destroy">Excluir</button>
</ui-dialog>
```
{: data-file="apps/painel/src/views/orders/index.html.erb" }

| Attribute | Type | What it does |
| --- | --- | --- |
| `[(model)]` | a `Boto::Boolean` state of the view | `true` opens the dialog and `false` closes it |
| `title` | `String`, required | the visible title and the accessible name |

- **Keyboard:** Esc closes the dialog and writes `false` in the state. Tab stays inside it.
- **Focus:** it goes into the dialog when it opens, and back to the button that opened it when it closes.
- It is the native `<dialog>`, opened with `showModal()`.

## Colors and radius

The colors and the radius are CSS variables. A project changes them in its own CSS:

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

| Variable | Where it is used |
| --- | --- |
| `--ui-background` | the background of cards, fields, alerts and dialogs |
| `--ui-foreground` | the text |
| `--ui-muted-foreground` | the secondary text, such as a table header |
| `--ui-border` | the borders |
| `--ui-primary`, `--ui-primary-foreground` | the main button and the badge, and the text on them; the first is also the focus ring |
| `--ui-destructive`, `--ui-destructive-foreground` | errors and destructive actions, and the text on them |
| `--ui-radius` | the rounded corners |

The default values are in the [kit's CSS](https://github.com/EvoTechBuilder/boto-rb/blob/main/gems/boto-rb-ui/lib/boto/ui/core/src/assets/application.css). The text has AA contrast in both themes; check it again when you change a color.
{: .note }

## Dark theme

The dark theme is on with `<html data-theme="dark">`, in the project's layout. A variable changed only in `:root` applies to both themes; for another value in the dark one, change it in `[data-theme="dark"]` too, as above.

## Changing one piece

The kit's rules sit in `@layer components`, so the project always wins: any rule of its CSS outside a layer overrides them, and with Tailwind the utilities do too, as in `class="ui-button mt-4"`.

{% include ui/demo_script.html %}
