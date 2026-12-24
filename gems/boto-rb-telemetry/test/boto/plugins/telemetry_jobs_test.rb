# frozen_string_literal: true

require "test_helper"
require "stringio"

# The jobs side of the telemetry, through duck typing: a plugin that answers job_monitor is found at start, whatever
# its place in the app's plugins. The monitor here is a double; the real one lives in boto-rb-jobs.
class TelemetryJobsTest < Minitest::Test
  FakeLabel = Struct.new(:verb, :route, :operation)
  USERS_SHOW = FakeLabel.new("GET", "/users/:id", "Pedidos::Users::Show").freeze
  App = Struct.new(:route_labels, :title, :plugins)

  class MonitorDouble
    attr_reader :watched

    def initialize(jobs) = @jobs = jobs

    def watch(interval:, mask:) = @watched = { interval:, mask: }

    def pending? = false

    def drain = @jobs
  end

  class JobsPluginDouble
    attr_reader :job_monitor

    def self.plugin_name = :jobs

    def initialize(monitor) = @job_monitor = monitor
  end

  class OtherPluginDouble
    def self.plugin_name = :other
  end

  def setup
    @batches = []
    @plugins = []
  end

  def teardown
    @plugins.each(&:stop)
  end

  def telemetry(app)
    built = Boto::Plugins::Telemetry.new(env_name: "production", project_dir: "/apps/pedidos",
                                         env: Boto::Env.new({}), output: StringIO.new, log: false,
                                         transport: ->(batch) { @batches << batch })
    @plugins << built
    built.attach(app)
    built.start
    built
  end

  def app_with(*plugins) = App.new([USERS_SHOW], "Pedidos", plugins)

  def test_the_batch_carries_the_jobs_key_of_the_monitor
    monitor = MonitorDouble.new({ panel_actions: true, counts: [], slots: [], snapshot: nil })
    built = telemetry(app_with(JobsPluginDouble.new(monitor)))

    built.agent.flush

    assert_equal({ panel_actions: true, counts: [], slots: [], snapshot: nil }, @batches.last[:jobs])
  end

  def test_a_process_without_jobs_sends_the_batch_without_the_key
    built = telemetry(app_with(OtherPluginDouble.new))

    built.agent.flush

    refute_includes @batches.last.keys, :jobs
  end

  def test_a_nil_drain_leaves_the_key_out
    monitor = MonitorDouble.new(nil)
    built = telemetry(app_with(JobsPluginDouble.new(monitor)))

    built.agent.flush

    refute_includes @batches.last.keys, :jobs
  end

  def test_the_jobs_plugin_is_found_before_or_after_the_others
    monitor = MonitorDouble.new({ counts: [], slots: [], snapshot: nil })
    jobs = JobsPluginDouble.new(monitor)

    [[OtherPluginDouble.new, jobs], [jobs, OtherPluginDouble.new]].each do |plugins|
      built = telemetry(app_with(*plugins))
      built.agent.flush

      refute_nil @batches.last[:jobs]
      @batches.clear
      built.stop
    end
  end

  # A process whose jobs counted something but made no request still sends its last batch on stop.
  def test_the_last_batch_goes_out_on_stop_when_the_jobs_have_counts
    monitor = MonitorDouble.new({ counts: [{ job: "Report" }], slots: [], snapshot: nil })
    monitor.define_singleton_method(:pending?) { true }
    built = telemetry(app_with(JobsPluginDouble.new(monitor)))

    built.stop

    assert_equal [{ job: "Report" }], @batches.last[:jobs][:counts]
  end

  def test_the_monitor_gets_the_production_interval_and_the_telemetry_filter
    monitor = MonitorDouble.new(nil)
    telemetry(app_with(JobsPluginDouble.new(monitor)))

    assert_equal 10, monitor.watched[:interval]
    assert_respond_to monitor.watched[:mask], :filtered?
  end
end
