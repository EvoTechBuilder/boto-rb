# boto-rb-management-ui

The Boto management UI: the panel of a solution's services and the monitor, on
its own port. It is a companion of `boto run`, so the gem only needs to be in
the solution's Gemfile.

## Installation

```ruby
gem "boto-rb-management-ui"
```

Then run `bin/boto bundle`. With the gem in the bundle, `bin/dev` opens the
panel at http://127.0.0.1:3900.

In production it runs as a service of its own (`boto deploy prepare
management-ui`), behind Basic auth, with the monitor's database.

## Documentation

Options, the production variables and how the panel runs:
[Running a solution](https://evotechbuilder.github.io/boto-rb/guide/running/).
