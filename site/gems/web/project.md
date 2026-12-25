---
title: Creating a web project
parent: Web
grand_parent: Gems
lang: en
permalink: /gems/web/project/
nav_order: 1
---

# Creating a web project

The first commands, the folders of the project and the rule that keeps the pages away from the business code.

```bash
boto add web painel
boto add web painel --css tailwind
```

The `web` template generates a `home` page with a counter: the `home` endpoint, the `home` view with its template, a layout and the security plugins in `config/plugins.rb`. `--css tailwind` adds the `tailwindcss-ruby` gem and an `application.css` with `@import "tailwindcss"`. Without the option, the CSS is the plain global one.

## The chain: endpoint, view and template

A page reads data through its endpoint, and nothing else:

```text
view (views/)                ---call_endpoint, reload--->  endpoint (endpoints/)
component (components/)      ---source, call_endpoint--->  endpoint (endpoints/)
endpoint (endpoints/)        ---operation (writes)------>  operation (operations/)  <--> repository <--> database
operation                    ---publish----------------->  subscribe: the view runs its endpoint again
```

- **The view only sees what its endpoint returns.** The endpoint's `call` returns the data, already serialized by its `returns`, and the view's `mount` receives that value. The view never holds an operation, a repository or a model.
- **The endpoint can read the repository directly.** A `GET` that only lists data needs no operation. Business rules and writes go through an operation.
- **One page, one endpoint.** A page with data from several sources does not join endpoints in the view: its endpoint calls the operations and returns everything together, in one request. Inside an endpoint, `concurrently` runs the independent calls in parallel.
- **Data shared by every page** (the signed-in user in the layout) comes from a component with its own endpoint (`source`), not repeated in the return of each page.
- **Live updates:** a `publish` only signals the view. The data does not travel with the signal: the view runs its endpoint again, with its `:auth` and `authorize`.

Each layer is checked at boot and by `boto check`. See [The rule is checked](#the-rule-is-checked).

## Folders and namespaces

```
apps/painel/src/
├── endpoints/
│   ├── orders/
│   │   └── index.rb            # Painel::Orders::Index, the endpoint of the page (Boto::Endpoint)
│   └── home/
│       └── index.rb
├── views/
│   ├── orders/
│   │   ├── index.rb            # Painel::Views::Orders::Index, the view (Boto::View)
│   │   ├── index.html.erb      # the template of the page
│   │   └── index.css           # optional: style only for this page
│   ├── home/
│   │   ├── index.rb
│   │   └── index.html.erb
│   ├── _components/
│   │   ├── cart.html.erb       # the template of the component
│   │   └── cart.css            # optional: style only for this component
│   └── _layouts/
│       └── application.html.erb
├── components/
│   └── cart.rb                 # Painel::Components::Cart
├── helpers/                    # modules with extend Boto::Helper
└── assets/
    ├── application.css         # global CSS
    └── hooks/                  # JavaScript modules (see The template)
```

- Each page is two files with the same path in two folders. `endpoints/orders/index.rb` is the endpoint (`Painel::Orders::Index`), and `views/orders/index.rb` is the view (`Painel::Views::Orders::Index`). The template is `views/orders/index.html.erb`, and the scoped `.css` goes beside it.
- The boot refuses a view without its endpoint, a view without its template, and a view under a version folder (`endpoints/vN/`): the endpoint is the one that mirrors the view, and it is the one that has the route.
- The components are in `components/`, under `Painel::Components`, and their template and style are in `views/_components/`. A component never becomes a page and never has a route.
- The `_layouts/` folder holds the layouts.
- A component and a page folder with the same name do not collide: each one has its own namespace.

## The rule is checked

A view and a component read their data through their endpoint, never through the operations, repositories or models of their project or its refs.

- **`boto check` fails** with a view or a component that uses an operation, a repository, a model or a constant of those folders. The check reads the file with Prism and points to the file and line of each use, and the message says to read through the endpoint (`call_endpoint`, or `source` in a component).
- **In development and test,** the boot runs the same analysis and raises `Boto::View::LayerError` with each use and the right path, before the code runs. It is a static check of the files, not a check at the call. In production it does not run.

## Generating views and components

```bash
boto g view painel orders/show            # the endpoint GET /orders/:id (if missing), its schema, the view and the tests
boto g view painel orders/index get /orders
boto g component painel cart --source orders/show   # src/components/cart.rb, its template and the test
```

The generators only work in `web` projects.

- `boto g view` writes the view in `views/` and its template beside it. If the project has no endpoint of that name, it writes the endpoint too, in `endpoints/`, with its schema, and the test of the endpoint, which calls `call` directly. If the endpoint exists, only the view is written.
- A view is a page: `boto g view` accepts only `get` routes. For another verb, write an endpoint with `boto g endpoint`, which is the same in a web project.
- `boto g component` writes the component in `components/`, with the `boto-cart` tag, and its template in `views/_components/`. `--source` names an endpoint of the project (`orders/show`), and the component mounts from it: the generator refuses an endpoint that does not exist.
