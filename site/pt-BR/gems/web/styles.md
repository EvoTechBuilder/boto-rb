---
title: Layouts e estilos
parent: Web
grand_parent: Gems
lang: pt-BR
permalink: /gems/web/styles/
nav_order: 6
---

# Layouts e estilos

O HTML em volta de toda página, o CSS, as imagens e o Tailwind.

## Layouts e `boto_head`

```erb
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<title><%= title %></title>
<%== boto_head %>
</head>
<body>
<%== yield %>
</body>
</html>
```
{: data-file="apps/painel/src/views/_layouts/application.html.erb" }

- `boto_head` escreve o CSS do runtime, o CSS do projeto (`application.css`), o `<meta name="csrf-token">` quando o projeto tem `:csrf`, e o script de boot. Sem ele no `<head>`, a página não inicia o runtime.
- `yield` é o template da página ou do componente. Use `<%==` para `boto_head` e `yield`, porque o HTML deles já vem pronto.

## Componentes no layout

O seletor de um componente num layout renderiza o componente no servidor, com o próprio snapshot, como no template de uma view. O `kitchen` põe o usuário logado e o tema no cabeçalho de todas as páginas:

```erb
<!DOCTYPE html>
<html data-theme="<%= cookies[:kitchen_theme] || "light" %>">
<head>
<meta charset="utf-8">
<title><%= title %></title>
<link rel="icon" type="image/png" href="<%= asset_path("boto-mark.png") %>">
<%== boto_head %>
</head>
<body class="bg-white text-zinc-900 dark:bg-zinc-900 dark:text-zinc-100">
<header class="flex flex-wrap items-center justify-between gap-4 border-b p-4">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="<%= asset_path("boto-logo-dark.svg") %>">
    <img src="<%= asset_path("boto-logo.svg") %>" alt="Boto" height="40" class="h-10 w-auto">
  </picture>
  <kitchen-current-user></kitchen-current-user>
  <kitchen-theme></kitchen-theme>
</header>
<%== yield %>
</body>
</html>
```
{: data-file="examples/kitchen/apps/kitchen/src/views/_layouts/application.html.erb" }

- **Inputs** são atributos literais entre aspas duplas (`title="Cozinha"`); o boot recusa ERB neles. O componente não lê o estado da view, que fica dentro do `yield`.
- **Ações, `source` e `subscribe`** passam pela pilha do endpoint espelhado da página, com o `:auth`, o `:csrf` e o `authorize` dele. Um componente cujo `source` lê um endpoint com `:auth` não pode estar no layout do login: o login usa outro layout (`layout :bare` na view).
- **`cookies[:nome]`** lê um cookie do request, e o cookie de sessão do `:sessions` é recusado. Com o `cookie:` de um state `store: :cookie`, o `<html data-theme>` já vem com o tema no HTML, e a página não pisca.
- **`csrf_token`** é o token mascarado do request, o mesmo da `<meta>`.
- **Navegação:** quando o runtime abre outra página, os componentes do layout voltam com os snapshots da página nova.

O tema grava o cookie; um hook copia o valor para o `<html>` quando o componente redesenha:

```ruby
# frozen_string_literal: true

# The light or dark theme, kept in the kitchen_theme cookie: the server reads it on the GET, so the page starts with the
# right one, and the layout sets it on <html> for the dark variant of the CSS.
class Kitchen::Components::Theme < Boto::Component
  selector "kitchen-theme"
  state :theme, String, default: "light", store: :cookie, cookie: :kitchen_theme

  action def toggle
    self.theme = theme == "dark" ? "light" : "dark"
  end
end
```
{: data-file="examples/kitchen/apps/kitchen/src/components/theme.rb" }

```erb
<button type="button" (click)="toggle" data-test="theme-toggle" class="rounded border px-3 py-1 text-sm">
  <%= theme == "dark" ? "Tema claro" : "Tema escuro" %>
</button>
<%# The hook keeps its inside, so it holds no label: only the theme, which the hook copies to <html>. %>
<span hook="theme" [attr.data-theme]="theme" hidden></span>
```
{: data-file="examples/kitchen/apps/kitchen/src/views/_components/theme.html.erb" }

```js
// Copies the theme of the theme component to <html>, where the dark variant of application.css reads it.
export function mounted(el) {
  apply(el);
}

export function updated(el) {
  apply(el);
}

function apply(el) {
  document.documentElement.dataset.theme = el.dataset.theme;
}
```
{: data-file="examples/kitchen/apps/kitchen/src/assets/hooks/theme.js" }

## Estilos

- **Estilo com escopo:** um `.css` ao lado de uma view ou de um componente (`cart.css` ao lado de `cart.html.erb`) vale só para ele. O compilador põe um atributo de escopo no HTML e nos seletores.
- **Estilo global:** `src/assets/application.css`, carregado pelo `boto_head`.

## Imagens e fontes

Imagens, ícones e fontes ficam no primeiro nível de `src/assets/`, ao lado do `application.css`, e são servidos em `GET /boto-web/assets/<nome>`. O layout escreve a URL deles com `asset_path`:

```erb
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<link rel="icon" href="<%= asset_path("logo.svg") %>">
<title><%= title %></title>
<%== boto_head %>
</head>
<body>
<%== yield %>
</body>
</html>
```
{: data-file="gems/boto-rb-web/test/support/app/views/_layouts/application.html.erb" }

- **A URL:** `asset_path("logo.svg")` escreve `/boto-web/assets/logo.svg?v=<digest>`, com o prefixo do gateway na frente quando há um (`/storefront/boto-web/assets/logo.svg?v=...`). O `v` é o começo do SHA-256 do arquivo: um request com ele recebe `Cache-Control: public, max-age=31536000, immutable`, qualquer outro recebe `no-cache`. Arquivo alterado ganha outro `v`.
- **Só no layout:** o layout é o template que conhece o request (o prefixo do gateway, como o `boto_head`). Numa view ou num componente, use o CSS: `url("assets/logo.svg")` no `application.css` cai na mesma rota.
- **Quais arquivos:** nomes em minúsculas com letras, dígitos, `_` e `-`, terminados em `svg`, `png`, `jpg`, `jpeg`, `gif`, `webp`, `avif`, `ico` ou `woff2`. Subpastas não são servidas (`hooks/` tem rota própria), e qualquer outro arquivo responde 404.
- **Lidos no boot:** os arquivos são lidos uma vez e servidos da memória; em development, um arquivo alterado ou novo aparece sem reiniciar. Um arquivo acima de 2 MiB para o boot.
- **Nome que falta:** `asset_path` com um nome que não é servido levanta `Boto::Web::MissingAssetError`.
- **Segurança:** toda resposta leva `X-Content-Type-Options: nosniff`, e um SVG leva também `Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; sandbox`, para um SVG aberto sozinho não rodar script.

## Tailwind

Com `--css tailwind`, o `application.css` começa com:

```css
@import "tailwindcss";
@source "../views";
@source "../helpers";
```
{: data-file="apps/painel/src/assets/application.css" }

- **Classes escritas por extenso:** o scanner do Tailwind só acha as classes escritas inteiras no template (`class`, `[class.x]`, as chaves de `[class]` e `animate.enter`). Uma classe montada por interpolação, como `"bg-<%= cor %>-500"`, não é achada. `boto check` avisa quando vê uma.
- **O CSS gerado** vem da gem `tailwindcss-ruby` e, fora de `development`, sai minificado.
