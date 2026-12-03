# boto-rb-gateway

Entry point and monitor of a Boto solution. In development, the `gateway`
template mounts the solution's HTTP services in one process, each under
`/<project>`. In production, the gateway receives batches from the agent
(`boto-rb-telemetry`), stores the monitor data and serves the `/_boto` panel.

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
  plugin.use :gateway, prefixes: { "users" => "/accounts" }, retention: { metrics: 7, traces: 3 }
end
```

## Documentation

Options, the ingest endpoint, storage, retention and the panel:
[Running the solution](https://evotechbuilder.github.io/boto-rb/guide/running/)
and [`:gateway` in the plugin reference](https://evotechbuilder.github.io/boto-rb/reference/plugins/).
