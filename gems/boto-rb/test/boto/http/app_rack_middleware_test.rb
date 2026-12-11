# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "json"
require "rack/mock"
require "stringio"
require "tmpdir"
require "zlib"

# Rack middlewares declared with plugin.rack, run by a real Boto::App the way config/plugins.rb declares them.
class Boto::AppRackMiddlewareTest < Minitest::Test
  ENV_NAME = "production"
  BOOT_ENV = "test"
  ITEMS_PATH = "/items"
  MISSING_PATH = "/nope"
  ITEM_COUNT = 200
  TRAIL_KEY = "x.trail"
  TRAIL_HEADER = "x-rack-trail"
  BEFORE_LABEL = "before"
  RACK_LABEL = "rack"
  AFTER_LABEL = "after"
  KABOOM = "kaboom"
  CONTENT_TYPE = "content-type"
  EVENT_STREAM = "text/event-stream"
  PROBLEM_TYPE = "application/problem+json"
  ETAG_HEADER = "etag"
  GZIP_ENV = { "HTTP_ACCEPT_ENCODING" => "gzip" }.freeze
  NOT_EVENT_STREAM = ->(_env, _status, headers, _body) { headers[CONTENT_TYPE] != EVENT_STREAM }
  ETAG_PLUGINS = <<~RUBY
    Boto::Plugin.configure { |plugin| plugin.rack Rack::ETag }
  RUBY
  ENDPOINT_SOURCE = <<~RUBY
    class Catalogo::Items::Index < Boto::Endpoint
      get "/items"

      def call = { ok: true }
    end
  RUBY

  module Fakes
    def self.record(env, label) = env[TRAIL_KEY] = [*env[TRAIL_KEY], label]

    # Global plugins on each side of the Rack middleware, to show where it sits in the stack.
    class Before < Boto::Plugin
      scope :global

      def call(env, app)
        Fakes.record(env, BEFORE_LABEL)
        app.call(env)
      end
    end

    class After < Boto::Plugin
      scope :global

      def call(env, app)
        Fakes.record(env, AFTER_LABEL)
        app.call(env)
      end
    end

    # A plain Rack middleware: records on the way in and marks the response on the way out.
    class Stamp
      def initialize(app, label:)
        @app = app
        @label = label
      end

      def call(env)
        Fakes.record(env, @label)
        status, headers, body = @app.call(env)
        [status, headers.merge(TRAIL_HEADER => @label), body]
      end
    end

    class Boom
      def initialize(_app); end

      def call(_env) = raise(KABOOM)
    end

    # Stands in for an SSE endpoint: the content type is set by the inner app, as a real stream would.
    class EventStream
      def initialize(app) = @app = app

      def call(env)
        status, headers, body = @app.call(env)
        [status, headers.merge(CONTENT_TYPE => EVENT_STREAM), body]
      end
    end
  end

  module Shop
    class Items < Boto::Endpoint
      get ITEMS_PATH

      def call = { items: Array.new(ITEM_COUNT) { |id| { id:, name: "item #{id}" } }, trail: env[TRAIL_KEY] }
    end
  end

  def setup
    @error_output = StringIO.new
  end

  def build_app(namespace: Shop)
    config = Boto::Configuration.new(env_name: ENV_NAME)
    yield config
    Boto::App.new(namespace: namespace, plugins: config.plugins, middlewares: config.middlewares,
                  env_name: ENV_NAME, error_output: @error_output)
  end

  def get(application, path, env = {})
    Rack::MockRequest.new(application).get(path, env)
  end

  def request(application, verb, path)
    Rack::MockRequest.new(application).request(verb, path)
  end

  def gunzip(body) = Zlib::GzipReader.new(StringIO.new(body)).read

  def test_deflater_compresses_json_when_the_client_accepts_gzip
    application = build_app { |config| config.declare_rack(Rack::Deflater) }
    response = get(application, ITEMS_PATH, GZIP_ENV)

    assert_equal "gzip", response.headers["content-encoding"]
    assert_equal ITEM_COUNT, JSON.parse(gunzip(response.body))["items"].size
  end

  def test_deflater_leaves_the_body_alone_without_accept_encoding
    application = build_app { |config| config.declare_rack(Rack::Deflater) }
    response = get(application, ITEMS_PATH)

    assert_nil response.headers["content-encoding"]
    assert_equal ITEM_COUNT, JSON.parse(response.body)["items"].size
  end

  def test_deflater_if_condition_skips_event_stream_responses
    application = build_app do |config|
      config.declare_rack(Rack::Deflater, options: { if: NOT_EVENT_STREAM })
      config.declare_rack(Fakes::EventStream)
    end
    response = get(application, ITEMS_PATH, GZIP_ENV)

    assert_nil response.headers["content-encoding"]
    assert_equal EVENT_STREAM, response.headers[CONTENT_TYPE]
  end

  def test_rack_middleware_runs_between_the_global_plugins_in_declaration_order
    application = build_app do |config|
      config.declare_plugin(Fakes::Before)
      config.declare_rack(Fakes::Stamp, options: { label: RACK_LABEL })
      config.declare_plugin(Fakes::After)
    end

    assert_equal [BEFORE_LABEL, RACK_LABEL, AFTER_LABEL], json_trail(get(application, ITEMS_PATH))
  end

  def test_rack_middleware_answers_unmatched_routes
    application = build_app { |config| config.declare_rack(Fakes::Stamp, options: { label: RACK_LABEL }) }

    assert_equal RACK_LABEL, get(application, MISSING_PATH).headers[TRAIL_HEADER]
  end

  def test_rack_middleware_answers_a_method_not_allowed_response
    application = build_app { |config| config.declare_rack(Fakes::Stamp, options: { label: RACK_LABEL }) }
    response = request(application, "POST", ITEMS_PATH)

    assert_equal 405, response.status
    assert_equal RACK_LABEL, response.headers[TRAIL_HEADER]
  end

  def test_rack_middleware_answers_a_preflight_request
    application = build_app { |config| config.declare_rack(Fakes::Stamp, options: { label: RACK_LABEL }) }

    assert_equal RACK_LABEL, request(application, "OPTIONS", ITEMS_PATH).headers[TRAIL_HEADER]
  end

  def test_error_raised_by_rack_middleware_becomes_the_project_error_response
    application = build_app { |config| config.declare_rack(Fakes::Boom) }
    response = get(application, ITEMS_PATH)

    assert_equal 500, response.status
    assert_equal PROBLEM_TYPE, response.headers[CONTENT_TYPE]
    assert_includes @error_output.string, "RuntimeError: #{KABOOM}"
  end

  def test_project_plugins_rack_declaration_is_mounted_by_the_boot
    with_boot_app(ETAG_PLUGINS) do |application|
      refute_nil get(application, ITEMS_PATH).headers[ETAG_HEADER]
    end
  end

  private

  def json_trail(response) = JSON.parse(response.body)["trail"]

  def with_boot_app(plugins_source)
    Dir.mktmpdir("boto-rack") do |root|
      write(root, "Botofile", %(solution "shop"\nproject "catalogo", template: :webapi\n))
      write(root, "apps/catalogo/config/plugins.rb", plugins_source)
      write(root, "apps/catalogo/endpoints/items/index.rb", ENDPOINT_SOURCE)
      boot = Boto::Boot.new(Boto::Botofile.load(File.join(root, "Botofile")), root: root, env: {},
                                                                              warn_output: StringIO.new)
      begin
        yield boot.app("catalogo", env_name: BOOT_ENV)
      ensure
        boot.shutdown
      end
    end
  end

  def write(root, path, content)
    full = File.join(root, path)
    FileUtils.mkdir_p(File.dirname(full))
    File.write(full, content)
  end
end
