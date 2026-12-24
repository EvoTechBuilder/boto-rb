# frozen_string_literal: true

require "json"
require "net/http"
require "uri"
require "zlib"

module Boto
  module Telemetry
    module Delivery
      # Ships batches to the gateway from one background thread, so the request path never waits on the network.
      # Start it after the fork in each worker (the plugin's start), never before: threads do not survive fork.
      # A failed batch is dropped, not retried: the next batch carries fresh data and a retry only grows the backlog.
      class Sender
        INGEST_PATH = "/ingest"
        DEFAULT_INTERVAL = 10
        DEFAULT_TIMEOUT = 2
        WARN_EVERY = 60
        STOP_TIMEOUT = 5
        MONOTONIC = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
        # Waits up to `seconds`, or returns early when stop pushes to `wakeup`, so stop never waits a full interval.
        WAIT = ->(seconds, wakeup) { wakeup.pop(timeout: seconds) }
        # Answers [status, reply body]; the body is nil unless the status is 2xx and the body fits Reply::MAX_BYTES.
        DEFAULT_HTTP = lambda do |uri, body, headers, timeout|
          http = Net::HTTP.new(uri.host, uri.port)
          http.use_ssl = uri.scheme == "https"
          http.open_timeout = timeout
          http.read_timeout = timeout
          request = Net::HTTP::Post.new(uri.request_uri, headers)
          request.body = body
          status = reply = nil
          # request returns the response, not the value of its block: the body is kept in a local.
          http.request(request) do |response|
            status = response.code.to_i
            reply = Reply.read(response)
          end
          [status, reply]
        rescue Reply::TooLarge
          [status, nil]
        end

        attr_reader :failures, :interval, :thread

        def initialize(url:, token:, interval: DEFAULT_INTERVAL, timeout: DEFAULT_TIMEOUT, http: DEFAULT_HTTP,
                       logger: $stderr, sleeper: WAIT, clock: MONOTONIC)
          @uri = ingest_uri(url)
          @headers = {
            "Content-Type" => "application/json", "Content-Encoding" => "gzip", "Authorization" => "Bearer #{token}"
          }
          @interval = check_interval(interval)
          @timeout = timeout
          @http = http
          @logger = logger
          @sleeper = sleeper
          @clock = clock
          @wakeup = Thread::Queue.new
          @failures = 0
          @last_warning = nil
          @stopping = false
          @thread = nil
        end

        def start(on_actions: nil, &build_batch)
          @build_batch = build_batch
          @on_actions = on_actions
          @thread = Thread.new { run }
          self
        end

        # Sends the last batch and waits (up to STOP_TIMEOUT) for the thread to end.
        def stop
          return if @thread.nil? || @stopping

          @stopping = true
          @wakeup << :stop
          @thread.join(STOP_TIMEOUT)
        end

        private

        def run
          wait_and_deliver until @stopping
          deliver
        end

        def wait_and_deliver
          @sleeper.call(@interval, @wakeup)
          deliver unless @stopping
        end

        # Never raises: a failure here must not kill the thread, so it only counts and logs.
        def deliver
          batch = @build_batch.call
          return unless batch

          status, reply = @http.call(@uri, Zlib.gzip(JSON.generate(batch)), @headers, @timeout)
          return failed("HTTP #{status}") unless Reply::SUCCESS.cover?(status)

          Reply.hand_over(Reply.from_body(reply), on_actions: @on_actions, err: @logger)
        rescue StandardError => e
          failed("#{e.class}: #{e.message}")
        end

        def failed(reason)
          @failures += 1
          warn_once(reason)
        end

        def warn_once(reason)
          now = @clock.call
          return if @last_warning && now - @last_warning < WARN_EVERY

          @last_warning = now
          @logger.puts "[boto] telemetry: batch dropped (#{reason})"
        end

        def ingest_uri(url)
          uri = URI.parse(url.to_s)
          unless uri.is_a?(URI::HTTP) && !uri.host.to_s.empty?
            raise ArgumentError,
                  "telemetry url must be http or https: #{url.inspect}"
          end

          URI.parse(url.to_s.delete_suffix("/") + INGEST_PATH)
        rescue URI::InvalidURIError
          raise ArgumentError, "telemetry url is not a valid URI: #{url.inspect}"
        end

        def check_interval(interval)
          return interval if interval.is_a?(Numeric) && interval.positive?

          raise ArgumentError, "telemetry interval must be greater than zero: #{interval.inspect}"
        end
      end
    end
  end
end
