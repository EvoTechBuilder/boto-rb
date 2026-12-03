# boto-rb-telemetry

Boto's monitoring agent. In each process it collects metrics per route and per
operation, grouped errors, sampled traces (with SQL and outgoing HTTP spans)
and runtime data, and sends batches to the gateway (`boto-rb-gateway`), which
shows them in the Monitor tab of the `/_boto` panel. It also writes one JSON
log line per request. No OpenTelemetry.

## Installation

```ruby
# apps/sales/Gemfile
gem "boto-rb-telemetry"
```

Then run `bin/boto bundle`.

## Example

```ruby
# apps/sales/config/plugins.rb
Boto::Plugin.configure do |plugin|
  plugin.use :health
  plugin.use :telemetry, sample: 0.1, slow: 0.5
end
```

In production, set `BOTO_MONITOR_URL` (the gateway's address) and
`BOTO_MONITOR_TOKEN`.

## Documentation

Options, what is collected, masking and the batch format:
[Telemetry and monitor](https://evotechbuilder.github.io/boto-rb/guide/telemetry/).
