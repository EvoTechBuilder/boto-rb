# frozen_string_literal: true

require "json"
require "rack/utils"
require "stringio"
require "zlib"

module Boto
  module ManagementUi
    module Monitor
      # Rack app for POST /ingest. Checks the token, the size and the shape of a batch before the store gets it.
      # token: nil turns authentication off; that is only meant for development, in the same process.
      # public: false refuses (403) a batch forwarded for a public address: the ingest belongs on the internal network,
      # and the one token of the solution must not travel through a public ingress.
      class Ingest
        class TooLarge < StandardError; end

        DEFAULT_MAX_BYTES = 1_048_576
        DEFAULT_QUEUE_LIMIT = 64
        READ_CHUNK = 16_384
        JSON_TYPE = "application/json"
        BEARER_SCHEME = "Bearer"
        CHALLENGE = 'Bearer realm="boto-monitor"'
        FORWARDED_FOR = /for="?\[?([^\]";,\s]+)/i
        PUBLIC_MESSAGE = "ingest reached through a public proxy; keep it on the internal network " \
                         "(or set BOTO_MONITOR_PUBLIC_INGEST=1 on the management ui)"

        def initialize(store:, token:, max_bytes: DEFAULT_MAX_BYTES, queue_limit: DEFAULT_QUEUE_LIMIT, clock: Time,
                       public: false)
          @exchange = Exchange.new(store: store)
          @public = public
          @token = token
          @max_bytes = max_bytes
          @queue_limit = queue_limit
          @clock = clock
          @mutex = Mutex.new
          @in_flight = 0
        end

        def call(env)
          return error(403, PUBLIC_MESSAGE) unless @public || internal?(env)
          return error(401, "unauthorized", "www-authenticate" => CHALLENGE) unless authorized?(env)
          return error(405, "method not allowed", "allow" => "POST") unless env["REQUEST_METHOD"] == "POST"

          with_slot { receive(env) }
        end

        private

        def authorized?(env)
          return true if @token.nil?

          scheme, credential = env["HTTP_AUTHORIZATION"].to_s.split(" ", 2)
          scheme == BEARER_SCHEME && !credential.nil? && Rack::Utils.secure_compare(credential, @token)
        end

        # Every address a proxy forwarded for (X-Forwarded-For and Forwarded) is private; true without either header.
        def internal?(env)
          forwarded = env["HTTP_X_FORWARDED_FOR"].to_s.split(",")
          forwarded += env["HTTP_FORWARDED"].to_s.scan(FORWARDED_FOR).flatten
          forwarded.all? { |address| Boto::ClientIp.private?(address) }
        end

        def receive(env)
          batch = BatchSchema.validate(JSON.parse(body(env)))
          reply(@exchange.receive(batch, received_at: @clock.now))
        rescue TooLarge
          error(413, "payload too large")
        rescue BatchSchema::Invalid => e
          error(400, e.message)
        rescue JSON::ParserError, Zlib::Error
          error(400, "body is not valid JSON or gzip")
        end

        # The panel's requests ride in the 202 of the batch; without any, the reply is empty.
        def reply(actions)
          return [202, {}, []] if actions.nil?

          [202, { "content-type" => JSON_TYPE }, [JSON.generate(actions)]]
        end

        def body(env)
          raw = read_limited(env["rack.input"])
          text = gzip?(env) ? Zlib::GzipReader.wrap(StringIO.new(raw)) { |gzip| read_limited(gzip) } : raw
          text.force_encoding(Encoding::UTF_8)
        end

        def gzip?(env)
          env["HTTP_CONTENT_ENCODING"].to_s.strip.casecmp?("gzip")
        end

        # Reads in chunks and stops at the limit, so a big or compressed-bomb body never fills memory.
        def read_limited(io)
          data = String.new
          while (chunk = io.read(READ_CHUNK))
            data << chunk
            raise TooLarge if data.bytesize > @max_bytes
          end
          data
        end

        # Refuses the batch with 429 when too many are already in flight; the counter is shared by threads and fibers.
        def with_slot
          return error(429, "too many batches in flight", "retry-after" => "1") unless admit

          begin
            yield
          ensure
            release
          end
        end

        def admit
          @mutex.synchronize do
            next false if @in_flight >= @queue_limit

            @in_flight += 1
            true
          end
        end

        def release
          @mutex.synchronize { @in_flight -= 1 }
        end

        def error(status, message, headers = {})
          [status, { "content-type" => JSON_TYPE }.merge(headers), [JSON.generate("error" => message)]]
        end
      end
    end
  end
end
