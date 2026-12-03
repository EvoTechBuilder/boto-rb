# frozen_string_literal: true

require "async"

# Stand-ins for the servers, the workers and the frontends that the run command starts. The tests inject them.
module RunCommandFakes
  # Records the lifecycle calls of the plugin declared by the solution's config/app.rb.
  class LifecycleRecorder < Boto::Plugin
    EVENTS = []

    def start = EVENTS << :start
    def stop = EVENTS << :stop
  end

  class FakeServer
    attr_reader :apps_by_port, :host, :bound

    def initialize(apps_by_port, host:)
      @apps_by_port = apps_by_port
      @host = host
    end

    def bind
      @bound = true
      self
    end

    def run; end
  end

  class InterruptedServer < FakeServer
    def run = raise(Interrupt)
  end

  # Like Server#run, runs the block inside a reactor; the signals of the subclass arrive before the block.
  class SignalingServer < FakeServer
    SIGNAL_SETTLE = 0.01
    attr_reader :drain_calls

    def self.signals = []

    def initialize(apps_by_port, host:)
      super
      @drain_calls = []
    end

    def run
      Async do
        self.class.signals.each do |name|
          Process.kill(name, Process.pid)
          sleep SIGNAL_SETTLE
        end
        yield self
      end
    end

    def drain(delay:, timeout:, interrupted:)
      @drain_calls << { delay: delay, timeout: timeout, interrupted: interrupted.call }
      true
    end
  end

  # Runs the given script with the apps instead of waiting for requests from outside.
  class ScriptedServer < FakeServer
    def initialize(apps_by_port, host:, script:)
      super(apps_by_port, host: host)
      @script = script
    end

    def run = @script.call(apps_by_port)
  end

  # Stands in for Frontend::ViteProcess: records its start and stop in the events, and fails to start when asked.
  class FakeVite
    attr_reader :options

    def initialize(events, options, error: nil)
      @events = events
      @options = options
      @error = error
    end

    def start
      raise @error if @error

      @events << [:spawn, File.basename(@options.fetch(:dir))]
    end

    def stop = @events << [:stop, File.basename(@options.fetch(:dir))]
  end

  # Stands in for Frontend::ClientSync: records the frontends it writes, and fails when asked.
  class FakeClientSync
    def initialize(events, error: nil)
      @events = events
      @error = error
    end

    def write(name)
      @events << [:client, name]
      raise @error if @error
    end
  end

  class TermServer < SignalingServer
    def self.signals = %w[TERM]
  end

  class TermThenIntServer < SignalingServer
    def self.signals = %w[TERM INT]
  end
end
