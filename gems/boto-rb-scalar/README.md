# boto-rb-scalar

TODO: one paragraph on what this gem adds to Boto.

## Installation

Add it to the Gemfile of the solution (or of the project that uses it):

```ruby
gem "boto-rb-scalar"
```

Then run `bundle install`.

## Plugin

Enable it in the project's `config/app.rb`:

```ruby
Boto.configure do |app|
  app.use :scalar
end
```
