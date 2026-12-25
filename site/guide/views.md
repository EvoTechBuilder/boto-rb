---
title: Views and components
parent: Guide
lang: en
permalink: /guide/views/
nav_order: 17
---

# Views and components

A page is an endpoint plus a view. The endpoint is a `Boto::Endpoint` in `endpoints/`, the same kind as a JSON endpoint: it has the route, the params and the data the page shows. The view is a `Boto::View` in `views/`, next to its template: it mounts what the endpoint returns, keeps the reactive state and runs the actions on the server. What the template can read in the browser becomes JavaScript and reacts without a request; the rest runs on the server.

The full documentation is in [Gems, Web]({{ '/gems/web/' | relative_url }}): start with [Creating a web project]({{ '/gems/web/project/' | relative_url }}) and [Pages and views]({{ '/gems/web/pages/' | relative_url }}).
