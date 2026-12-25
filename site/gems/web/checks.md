---
title: Tests, security and checks
parent: Web
grand_parent: Gems
lang: en
permalink: /gems/web/checks/
nav_order: 8
---

# Tests, security and checks

How to test a page, what the framework protects, and what `boto check` points out.

## Tests

Endpoints are tested by calling `call` directly, as the `boto g view` test does for the endpoint:

```ruby
value = Painel::Home::Index.new.call
```

A view is tested with `build`, which takes the value the endpoint returns and runs `mount`. `Boto::Component.render` returns the HTML of the template, as the page renders it, with no app or server. This is the test the `web` template generates:

```ruby
# frozen_string_literal: true

require "test_helper"

class PainelHomeViewTest < Minitest::Test
  def test_mount_takes_the_count_and_renders_it
    view = Painel::Views::Home::Index.build({ count: 3 })

    assert_equal 3, view.count
    assert_includes Boto::Component.render(view), "Count: 3"
  end
end
```
{: data-file="apps/painel/test/views/home/index_test.rb" }

The actions are plain methods and can be called directly on the built view:

```ruby
view = Painel::Views::Home::Index.build({ count: 0 })
view.bump(by: 2)
assert_includes Boto::Component.render(view), "Count: 2"
```

- **`call_endpoint` and `reload`** need an endpoint invoker. Pass `invoker:` to `build`: an object that answers `call(endpoint, **params)` with the serialized return, or raises a `Boto::Error`. The tests of the view itself (`test/boto/view_test.rb` in `boto-rb-web`) use a double of this kind.
- **Cookies and `browser` commands** need the request: in a test built with no request, `set_cookie` raises and the commands of `browser` are refused outside an action. Test them through the Rack stack, as below.
- **A component with a `source`** is built with `invoker:` too, and its `mount` gets the return of that invoker.
- **A page is tested through the Rack stack,** with the endpoint and the view together:

```ruby
# frozen_string_literal: true

require "test_helper"

class PainelHomeTest < Minitest::Test
  def test_home_renders_the_counter_at_zero
    response = Rack::MockRequest.new(APP).get("/", "HTTP_HOST" => "example.org")

    assert_equal 200, response.status
    assert_includes response.body, "Count: 0"
    assert_includes response.body, "<!DOCTYPE html>"
  end
end
```
{: data-file="apps/painel/test/endpoints/home/index_test.rb" }

`boto g view` and `boto g component` generate their tests with a deliberate `flunk`: they fail until you write the assertion. `--skip-tests` does not generate the files.

## Security

- **Endpoint first:** every change of data goes through an endpoint, with its `:auth`, `authorize` and `rate_limit`, including the ones that come from an action of a view. A view has no way to reach a repository or an operation.
- **Live updates without a leak:** the published event does not go into the view. The view runs its endpoint again, with the `:auth` and the `authorize`. Subscribing to another client's channel only reveals that something changed, never the data; a channel name with an id that the client cannot guess hides even that.
- **`source` of a component:** it runs with the principal of the request and the plugins of the endpoint, as `call_endpoint` does.
- **Signed snapshot:** each page and each action response carries a snapshot signed with HMAC-SHA256. It holds the class, the params, the `readonly` states and the path of the components. A tampered snapshot gets a `400` and nothing runs.
- **Validity:** the snapshot expires in 12 hours by default. Each response brings a new snapshot, so a page in use never expires. An expired snapshot gets a `400` with the reason `expired`: the runtime fetches the page again and repeats the action once. If it fails again, the error shows like any action's error. The period is configurable with `app.web snapshot_ttl:` (see [Configuration]({{ '/reference/configuration/' | relative_url }})).
- **Key:** the key comes from `BOTO_SECRET_KEY` (see [Environment variables]({{ '/reference/environment/' | relative_url }})). Outside `development`, the project does not start without it, and `boto deploy` refuses a web project without the key. In `development`, `boto run` generates one and writes it to the project's `.env.development.local`, which stays out of git, so restarting the server does not invalidate the open pages. Each use (snapshot, sessions) has its own subkey, derived with HKDF.
- **State is visible:** it goes to the browser, and so does a `store:`. A `:local`, `:session` or `:cookie` value is plain text in the browser. Never keep a secret in a `state`. `boto check` warns about states with names such as `password`, `token` and `secret`.
- **Cookies of a `store: :cookie` state** are readable by the browser's scripts (they are not `HttpOnly`). Use them only for presentation, such as the theme.
- **Session in a state:** what a page copies from `request.session` or from an `http_only` cookie into a `state` becomes visible in the browser. Keep it in `request.session`, which is encrypted. The cookie of `:sessions` is refused by `set_cookie` and `delete_cookie`.
- **Browser input:** states changed by the client, action arguments (`arg`), the `event` of an action and child props are coerced by their types, with a `422` when invalid. Nothing in them decides permission: the endpoint called by `call_endpoint` checks again. `readonly` changes only on the server, and only `action def` can be called.
- **Open redirect:** `browser.navigate` and `browser.replace` take only paths of the same site.
- **Plugins:** `:sessions` keeps the session in a signed and encrypted cookie, `:csrf` requires the token on each action, and `:secure_headers` sets the security headers. All three are in [Plugins]({{ '/reference/plugins/' | relative_url }}). `:csrf` covers the actions of the view, which go through the view's own stack.

## Warnings from `boto check`

`boto check` fails, with exit status `1`, on a view or a component that reaches an operation, a repository or a model (see [The rule is checked]({{ '/gems/web/project/' | relative_url }}#the-rule-is-checked)), and on a layout that asks `asset_path` for a name that `src/assets/` does not serve, with file and line. It also points out, without failing, these cases:

- a view whose endpoint has no route (the page is never reached);
- a view without a mirrored endpoint beside it in `endpoints/`;
- a template in `views/` that no page renders;
- a read that falls to the server, with file and line;
- a `client def` outside the subset;
- a Tailwind class built by interpolation;
- a state with the name of a secret;
- an attribute on a component's tag that is not one of its props, with file and line;
- a view or a component that uses `subscribe` in a project without `:pubsub`;
- a file at the top of `src/assets/` that is not served (see [Images and fonts]({{ '/gems/web/styles/' | relative_url }}#images-and-fonts)).

## Telemetry

With `plugin.use :telemetry` in `config/plugins.rb` (and the `boto-rb-telemetry` gem in the project's Gemfile), the management UI's monitor shows one row per page and one per action, refresh, block and mount, in the form `POST /_boto/web/<class>#<name>`, and the Services tab lists the pages with the `page` badge. The template does not turn the plugin on. See [Telemetry]({{ '/guide/telemetry/' | relative_url }}).
