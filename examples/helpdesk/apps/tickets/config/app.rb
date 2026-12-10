# frozen_string_literal: true

# Settings of tickets, for every environment. The plugins are in config/plugins.rb.
Boto.configure do |app|
  # app.api_version :v1
  # app.middleware [Tickets::Middlewares::RequestId]
  # app.uploads max_size: 20 * 1024 * 1024
end
