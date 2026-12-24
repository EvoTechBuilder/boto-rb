# frozen_string_literal: true

# Settings of tickets, for every environment. The plugins are in config/plugins.rb.
Boto.configure do |app|
  # A tab on a conversation opens a stream and a socket (the typing flags), and both count in the same per-client
  # limit, as does each open tab of the queue. Eight per client keeps one client from taking the process's connections;
  # the other limits keep the defaults.
  app.streams max_per_client: 8
  # app.api_version :v1
  # app.middleware [Tickets::Middlewares::RequestId]
  # app.uploads max_size: 20 * 1024 * 1024
end
