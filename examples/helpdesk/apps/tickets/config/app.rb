# frozen_string_literal: true

# Settings of tickets, for every environment. The plugins are in config/plugins.rb.
Boto.configure do |app|
  # Each open stream is one tab of the console on one ticket or on the queue, so a browser with a few tabs takes a few
  # streams. Four per client keeps one client from taking the process's connections; the other limits keep the defaults.
  app.streams max_per_client: 4
  # app.api_version :v1
  # app.middleware [Tickets::Middlewares::RequestId]
  # app.uploads max_size: 20 * 1024 * 1024
end
