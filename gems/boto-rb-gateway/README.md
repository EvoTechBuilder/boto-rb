# boto-rb-gateway

Entry point of a Boto solution. In development, the `gateway` template mounts
the solution's HTTP services in one process, each under `/<project>`. In
production, each service is its own deploy behind the ingress, and the gateway
mounts nothing. The panel and the monitor live in `boto-rb-management-ui`.

## Installation

```bash
bin/boto templates install boto-rb-gateway
bin/boto bundle
bin/boto add gateway gateway --refs sales,storefront
bin/boto bundle
bin/dev
```

## Example

```ruby
# apps/gateway/config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :gateway, prefixes: { "users" => "/accounts" }
end
```

## Documentation

Prefixes, the status at `GET /` and how the gateway runs in production:
[Running the solution](https://evotechbuilder.github.io/boto-rb/guide/running/)
and [`:gateway` in the plugin reference](https://evotechbuilder.github.io/boto-rb/reference/plugins/).
