# frozen_string_literal: true

require "open3"
require "tempfile"
require_relative "request"

# Picks wrk when it is on PATH, otherwise ab. Each tool reports { rps:, p99_ms: }.
module BenchLoadTest
  class Error < StandardError; end
  class TimeoutError < StandardError; end

  def self.build(quick:, path: ENV.fetch("PATH", ""))
    tool_class = executable?(Wrk::NAME, path) ? Wrk : Ab
    tool_class.new(quick: quick)
  end

  def self.executable?(name, path)
    path.split(File::PATH_SEPARATOR).any? { |dir| File.executable?(File.join(dir, name)) }
  end

  # The child runs in its own process group so a timeout can kill everything it spawned.
  READ_GRACE = 5

  def self.capture(command, timeout:)
    Open3.popen2(*command, err: File::NULL, pgroup: true) do |stdin, stdout, waiter|
      stdin.close
      reader = Thread.new { stdout.read }
      return read_output(command, reader, waiter) if waiter.join(timeout)

      abort_group(waiter, reader)
      raise TimeoutError, "#{command.join(' ')} excedeu #{timeout}s e foi morto"
    end
  end

  def self.read_output(command, reader, waiter)
    raise Error, "#{command.first} falhou (status #{waiter.value.exitstatus})" unless waiter.value.success?
    # A grandchild holding the pipe open would block the read forever after the tool itself exited.
    raise TimeoutError, "saída de #{command.first} não fechou em #{READ_GRACE}s" unless reader.join(READ_GRACE)

    reader.value
  end

  def self.abort_group(waiter, reader)
    Process.kill("KILL", -waiter.pid)
    waiter.join
  rescue Errno::ESRCH
    nil
  ensure
    reader.kill
  end

  # Both wrk and ab take each header as its own -H "Name: value" argument.
  def self.header_flags(headers) = headers.flat_map { |name, value| ["-H", "#{name}: #{value}"] }

  # Yields the path of a temporary file with the content (nil yields nil): the tools read POST data from a file.
  def self.with_optional_file(content)
    return yield(nil) if content.nil?

    Tempfile.create("bench-request") do |file|
      file.write(content)
      file.close
      yield file.path
    end
  end

  def self.metric(output, pattern)
    match = output.match(pattern)
    raise Error, "métrica #{pattern.source} não encontrada na saída da ferramenta" unless match

    match
  end

  class Ab
    NAME = "ab"
    CONCURRENCY = 50
    REQUEST_TIMEOUT = 10
    CAPTURE_TIMEOUT = 120
    FULL = { requests: 20_000, warmup: 2_000 }.freeze
    QUICK = { requests: 2_000, warmup: 200 }.freeze
    RPS_PATTERN = /^Requests per second:\s+([\d.]+)/
    P99_PATTERN = /^\s*99%\s+(\d+)/

    def initialize(quick:)
      @profile = quick ? QUICK : FULL
    end

    def name = NAME

    def warm_up(url, request)
      BenchLoadTest.with_optional_file(request.body) do |body_file|
        BenchLoadTest.capture(command(url, @profile[:warmup], headers: request.headers, body_file:),
                              timeout: CAPTURE_TIMEOUT)
      end
      nil
    end

    def measure(url, request)
      BenchLoadTest.with_optional_file(request.body) do |body_file|
        parse(BenchLoadTest.capture(command(url, @profile[:requests], headers: request.headers, body_file:),
                                    timeout: CAPTURE_TIMEOUT))
      end
    end

    # ab sends POST data with -p and the type with -T, so the Content-Type header is not repeated with -H.
    def command(url, requests, headers: {}, body_file: nil)
      ["ab", "-k", "-n", requests.to_s, "-c", CONCURRENCY.to_s, "-s", REQUEST_TIMEOUT.to_s,
       *body_flags(headers, body_file), *BenchLoadTest.header_flags(headers.except(BenchRequest::CONTENT_TYPE)), url]
    end

    def body_flags(headers, body_file)
      return [] unless body_file

      ["-p", body_file, "-T", headers.fetch(BenchRequest::CONTENT_TYPE)]
    end

    def parse(output)
      {
        rps: Float(BenchLoadTest.metric(output, RPS_PATTERN)[1]),
        p99_ms: Float(BenchLoadTest.metric(output, P99_PATTERN)[1])
      }
    end
  end

  class Wrk
    NAME = "wrk"
    THREADS = 2
    CONNECTIONS = 50
    TIMEOUT_MARGIN = 30
    FULL = { duration: "10s", warmup: "2s" }.freeze
    QUICK = { duration: "3s", warmup: "1s" }.freeze
    RPS_PATTERN = %r{^Requests/sec:\s+([\d.]+)}
    P99_PATTERN = /^\s*99%\s+([\d.]+)(us|ms|s)\s*$/
    MS_PER_UNIT = { "us" => 0.001, "ms" => 1.0, "s" => 1000.0 }.freeze

    def initialize(quick:)
      @profile = quick ? QUICK : FULL
    end

    def name = NAME

    def warm_up(url, request)
      BenchLoadTest.with_optional_file(lua_script(request)) do |script|
        BenchLoadTest.capture(command(url, @profile[:warmup], headers: request.headers, script:),
                              timeout: timeout_for(@profile[:warmup]))
      end
      nil
    end

    def measure(url, request)
      duration = @profile[:duration]
      BenchLoadTest.with_optional_file(lua_script(request)) do |script|
        parse(BenchLoadTest.capture(command(url, duration, headers: request.headers, script:),
                                    timeout: timeout_for(duration)))
      end
    end

    def command(url, duration, headers: {}, script: nil)
      ["wrk", "-t#{THREADS}", "-c#{CONNECTIONS}", "-d#{duration}", "--latency",
       *script_flags(script), *BenchLoadTest.header_flags(headers), url]
    end

    # GET needs no script; any other verb or body is set by the script, which wrk reads with -s.
    def lua_script(request)
      return nil if request.get?

      ["wrk.method = #{request.verb.inspect}", "wrk.body = [==[#{request.body}]==]", ""].join("\n")
    end

    def script_flags(script) = script ? ["-s", script] : []

    # Duration in seconds plus a margin for wrk's start and stop.
    def timeout_for(duration)
      Integer(duration.delete_suffix("s")) + TIMEOUT_MARGIN
    end

    def parse(output)
      match = BenchLoadTest.metric(output, P99_PATTERN)
      {
        rps: Float(BenchLoadTest.metric(output, RPS_PATTERN)[1]),
        p99_ms: Float(match[1]) * MS_PER_UNIT.fetch(match[2])
      }
    end
  end
end
