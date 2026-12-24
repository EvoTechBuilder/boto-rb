# frozen_string_literal: true

require "zeitwerk"

module Boto
  # Names Zeitwerk cannot camelize from the file name alone (lib/boto/plugins/openapi.rb -> OpenAPI).
  INFLECTIONS = { "openapi" => "OpenAPI", "pubsub" => "PubSub", "websocket" => "WebSocket" }.freeze
end

loader = Zeitwerk::Loader.for_gem
loader.inflector.inflect(Boto::INFLECTIONS)
# Area folders group files on disk without adding a namespace (Boto::Router stays Boto::Router).
%w[http endpoint solution].each { |area| loader.collapse("#{__dir__}/boto/#{area}") }
# Declarations run through Template.define when the registry loads; they are not constants.
loader.ignore("#{__dir__}/boto/templates")
loader.setup
Boto::CoreExt::TimeZone.install

module Boto
  # Called from the app.rb files of config/. Yields the configuration of the project being booted and returns it.
  def self.configure
    config = Configuration.capture
    yield config
    config
  end

  # Promise.all for callables: runs them in parallel under a fiber scheduler, returns results in order.
  def self.concurrently(*callables, timeout: nil) = Concurrency.run(callables, timeout: timeout)

  # The zone the database stores and reads times in; the solution sets it at boot (Boot#apply_time_zones).
  def self.database_time_zone = @database_time_zone ||= TimeZone.find(TimeZone::DEFAULT_APPLICATION)

  def self.database_time_zone=(zone)
    @database_time_zone = zone
  end
end
