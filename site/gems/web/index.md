---
title: Web
parent: Gems
lang: en
permalink: /gems/web/
nav_order: 1
has_children: true
has_toc: false
---

# Web

`boto-rb-web` is the gem of the `web` template: pages with state, rendered on the server and updated in the browser, without Node. `boto add web` declares it in the project:

```bash
boto add web painel
```

A page is an endpoint plus a view. The endpoint is a `Boto::Endpoint` in `endpoints/`, the same kind as a JSON endpoint: it has the route, the params and the data the page shows. The view is a `Boto::View` in `views/`, next to its template: it mounts what the endpoint returns, keeps the reactive state and runs the actions on the server. What the template can read in the browser becomes JavaScript and reacts without a request; the rest runs on the server.

Components are reusable pieces of a screen. They have the same reactive state and actions, but no route: they receive data through props or from an endpoint of their own (`source`).

The [store example](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/store) has a `storefront` web project: a products page with a buy button that places the order without a reload. The [kitchen example](https://github.com/EvoTechBuilder/boto-rb/tree/main/examples/kitchen) is a whole solution in this template: a waiter's order page and a kitchen board that update live, with components in the layout.

## Pages

- [Creating a web project]({{ '/gems/web/project/' | relative_url }}): creating the project, its folders and the generators.
- [Pages and views]({{ '/gems/web/pages/' | relative_url }}): the endpoint, the view, the actions and the browser's objects.
- [Components]({{ '/gems/web/components/' | relative_url }}): props, the four roles, `source`, `content` and `model`.
- [The template]({{ '/gems/web/template/' | relative_url }}): events and bindings, what runs in the browser, helpers, animations and hooks.
- [Forms]({{ '/gems/web/forms/' | relative_url }}): fields and errors from the endpoint's schema, with and without JavaScript.
- [Layouts and styles]({{ '/gems/web/styles/' | relative_url }}): the layout, the CSS, the images and Tailwind.
- [Live updates]({{ '/gems/web/live/' | relative_url }}): `subscribe` and `publish`.
- [Tests, security and checks]({{ '/gems/web/checks/' | relative_url }}): the tests of a view, the security and the warnings of `boto check`.

## UI

- [Official UI kit]({{ '/gems/web/ui/' | relative_url }}): the pieces of `boto-rb-ui`, each with an example.
- [Creating UI kits]({{ '/gems/web/ui-kits/' | relative_url }}): how a kit works, and how to write your own.
