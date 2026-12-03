# boto-rb-scalar

Scalar API reference for Boto apps. The `:scalar` plugin serves the Scalar UI
next to the API, pointed at the document of the `:openapi` plugin. The UI is
embedded in the gem: no CDN, and no inline script or style.

## Installation

```ruby
gem "boto-rb-scalar"
```

Then run `bin/boto bundle`.

## Example

```ruby
# apps/sales/config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :openapi, auth: false
  plugin.use :scalar                   # GET /scalar
end
```

## Documentation

Options and boot rules:
[OpenAPI and API documentation](https://evotechbuilder.github.io/boto-rb/guide/openapi/).
