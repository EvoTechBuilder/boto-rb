---
title: Layouts and styles
parent: Web
grand_parent: Gems
lang: en
permalink: /gems/web/styles/
nav_order: 6
---

# Layouts and styles

The HTML around every page, the CSS, the images and Tailwind.

## Layouts and `boto_head`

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

- `boto_head` writes the runtime's CSS, the project's CSS (`application.css`), the `<meta name="csrf-token">` when the project has `:csrf`, and the boot script. Without it in the `<head>`, the page does not start the runtime.
- `yield` is the template of the page or the component. Use `<%==` for `boto_head` and `yield`, because their HTML already comes ready.

## Components in the layout

A component's selector in a layout renders the component on the server, with its own snapshot, as in a view's template. The `kitchen` puts the signed-in user and the theme in the header of every page:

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

- **Inputs** are literal attributes in double quotes (`title="Kitchen"`); the boot refuses ERB in them. The component does not read the view's state, which stays inside the `yield`.
- **Actions, `source` and `subscribe`** go through the stack of the page's mirrored endpoint, with its `:auth`, `:csrf` and `authorize`. A component that `source` reads from an endpoint with `:auth` cannot be in the login's layout: the login uses another layout (`layout :bare` in the view).
- **`cookies[:name]`** reads a cookie of the request, and the session cookie of `:sessions` is refused. With the `cookie:` of a `store: :cookie` state, `<html data-theme>` already comes with the theme in the HTML, so the page does not flash.
- **`csrf_token`** is the masked token of the request, the same one as the `<meta>`.
- **Navigation:** when the runtime opens another page, the layout's components come back with the snapshots of the new page.

The theme writes the cookie; a hook copies the value to `<html>` when the component redraws:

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

## Styles

- **Scoped style:** a `.css` next to a view or a component (`cart.css` next to `cart.html.erb`) applies only to it. The compiler adds a scope attribute to the HTML and to the selectors.
- **Global style:** `src/assets/application.css`, loaded by `boto_head`.

## Images and fonts

Images, icons and fonts go at the top of `src/assets/`, next to `application.css`, and are served at `GET /boto-web/assets/<name>`. The layout writes their URL with `asset_path`:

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

- **The URL:** `asset_path("logo.svg")` writes `/boto-web/assets/logo.svg?v=<digest>`, with the gateway prefix in front when there is one (`/storefront/boto-web/assets/logo.svg?v=...`). The `v` is the start of the SHA-256 of the file: a request with it gets `Cache-Control: public, max-age=31536000, immutable`, any other gets `no-cache`. A changed file gets a new `v`.
- **Only in the layout:** the layout is the template that knows the request (the gateway prefix, like `boto_head`). In a view or a component, use the CSS: `url("assets/logo.svg")` in `application.css` resolves to the same route.
- **Which files:** lowercase names with letters, digits, `_` and `-`, ending in `svg`, `png`, `jpg`, `jpeg`, `gif`, `webp`, `avif`, `ico` or `woff2`. Subfolders are not served (`hooks/` has its own route), and any other file answers 404.
- **Read at boot:** the files are read once and served from memory; in development a changed or new file shows without a restart. A file above 2 MiB stops the boot.
- **Missing name:** `asset_path` with a name that is not served raises `Boto::Web::MissingAssetError`.
- **Security:** every response carries `X-Content-Type-Options: nosniff`, and an SVG also carries `Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; sandbox`, so an SVG opened on its own runs no script.

## Tailwind

With `--css tailwind`, `application.css` starts with:

```css
@import "tailwindcss";
@source "../views";
@source "../helpers";
```
{: data-file="apps/painel/src/assets/application.css" }

- **Classes written out in full:** the Tailwind scanner only finds the classes written whole in the template (`class`, `[class.x]`, the keys of `[class]` and `animate.enter`). A class built by interpolation, such as `"bg-<%= cor %>-500"`, is not found. `boto check` warns when it sees one.
- **The compiled CSS** comes from the `tailwindcss-ruby` gem and, outside `development`, is minified.
