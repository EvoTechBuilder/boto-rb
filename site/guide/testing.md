---
title: Testing
parent: Guide
lang: en
permalink: /guide/testing/
nav_order: 20
---

# Testing

The tests live inside each project, with [Minitest](https://github.com/minitest/minitest), and `boto test` runs them all.

```bash
boto test               # all projects
boto test pedidos       # one project
boto test --affected    # only the projects affected since main
```

## Endpoint tested by calling `call` directly

An endpoint is tested by calling `call` directly, without a server:

```ruby
require "test_helper"

class Pedidos::Users::ShowTest < Minitest::Test
  def test_returns_the_user
    assert_equal "Ana", Pedidos::Users::Show.new.call(id: 1)[:name]
  end
end
```
{: data-file="apps/pedidos/test/endpoints/users/show_test.rb" }

## Full stack

To test the full stack (routing, params and plugins), the generated `test_helper.rb` exposes the project's app as `APP`, to use with `Rack::MockRequest`:

```ruby
response = Rack::MockRequest.new(APP).get("/users/1", "HTTP_AUTHORIZATION" => "Bearer test-token")
assert_equal 200, response.status
```

## Jobs in tests

In the `test` environment, `perform_later` only enqueues. Include `Boto::Job::Testing` to look at the queue (`enqueued_jobs`), run it (`run_jobs`) and enqueue the run of a schedule (`travel_schedule`). See [Jobs]({{ '/guide/jobs/' | relative_url }}).

## Files in tests

The `test` service of `config/storage.yml` writes to `tmp/storage`, which git ignores, and no test needs the network. `Boto::Storage.for` gives the default storage service of the booted project, or a named one with a second argument:

```ruby
file = Rack::Multipart::UploadedFile.new("test/fixtures/foto.png", "image/png")
response = Rack::MockRequest.new(APP).post("/products/1/images", params: { image: file })
attachment = Boto::Attachment.from_h(JSON.parse(response.body).fetch("attachment"))
assert Boto::Storage.for(:catalogo).exist?(attachment)
```

To keep the tests off the disk, point the `test` service at `service: Memory`, whose URLs are `memory://<key>`. The [file uploads guide]({{ '/guide/uploads/' | relative_url }}) shows the endpoint.
