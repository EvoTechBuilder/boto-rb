# frozen_string_literal: true

# Settings of backoffice, for every environment. The plugins are in config/plugins.rb.
# boto-rb-web provides the views; the require loads it before the views are read.
require "boto/web"

Boto.configure do |app|
  # app.api_version :v1
  # app.middleware [Backoffice::Middlewares::RequestId]
end
