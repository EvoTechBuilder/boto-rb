# frozen_string_literal: true

# Settings of scheduling, for every environment. The plugins are in config/plugins.rb.
Boto.configure do |app|
  app.api_version :v1, deprecated: true, sunset: "2027-06-30"
  # app.middleware [Scheduling::Middlewares::RequestId]
  # app.uploads max_size: 20 * 1024 * 1024
end
