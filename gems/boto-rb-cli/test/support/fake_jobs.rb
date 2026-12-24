# frozen_string_literal: true

# Stands in for the jobs plugin (boto-rb-jobs) in the CLI tests: no database, no queue. Every call is recorded on
# `events`, which only needs to respond to <<.
module FakeJobs
  STOP_TIME = 0.05
  POLL = 0.01

  # A runner that works until it is stopped.
  class Runner
    attr_reader :name, :timeouts

    def initialize(name, events)
      @name = name
      @events = events
      @timeouts = []
      @stopped = false
    end

    def prepare(...) = @events << [:prepare, name]

    def run
      @events << [:run, name]
      sleep POLL until @stopped
      nil
    end

    def stop(timeout:, **)
      @timeouts << timeout
      @events << [:stop_begin, name, timeout]
      sleep STOP_TIME
      @stopped = true
      @events << [:stop_end, name]
    end
  end

  # The jobs plugin of an app: the processes it asks for, and the runners it makes.
  class Plugin
    attr_reader :processes, :runners

    def initialize(name, events, processes: 0)
      @name = name
      @events = events
      @processes = processes
      @runners = []
    end

    def runner(**)
      Runner.new(@name, @events).tap { |runner| @runners << runner }
    end
  end

  # An app: the plugins it lists, and the start and stop of the app.
  class App
    attr_reader :name, :plugins

    def initialize(name, events, plugins: [])
      @name = name
      @events = events
      @plugins = plugins
    end

    def start = @events << [:start, name]

    def stop = @events << [:stop, name]
  end
end
