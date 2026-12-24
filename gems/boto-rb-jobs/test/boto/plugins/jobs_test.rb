# frozen_string_literal: true

require "test_helper"
require_relative "../../support/jobs_project"
require "fileutils"
require "tmpdir"

class JobsPluginTest < Minitest::Test
  NAMESPACE = "PluginJobsShop"

  def setup
    @dir = JobsProject.project_dir
    @namespace = JobsProject.create_namespace(NAMESPACE)
  end

  def teardown
    JobsProject.remove_namespace(NAMESPACE)
    FileUtils.remove_entry(@dir)
  end

  def test_defaults
    plugin = build_plugin

    assert_equal({ default: 5 }, plugin.queues)
    assert_equal 1, plugin.processes
    assert_predicate plugin, :schedule?
    refute_predicate plugin, :panel_actions?
  end

  def test_queues_are_frozen
    assert_predicate build_plugin.queues, :frozen?
  end

  def test_panel_actions_default_to_on_in_development
    assert_predicate build_plugin(env_name: "development"), :panel_actions?
  end

  def test_panel_actions_option_wins_over_the_environment
    refute_predicate build_plugin(env_name: "development", panel_actions: false), :panel_actions?
  end

  def test_invalid_queues_name_the_option
    [{}, { "default" => 1 }, { default: 0 }, { default: 1.5 }, [:default]].each do |queues|
      error = assert_raises(ArgumentError) { build_plugin(queues:) }
      assert_includes error.message, "queues"
    end
  end

  def test_invalid_options_name_the_option
    [[:processes, -1], [:processes, "2"], [:schedule, nil], [:panel_actions, "yes"]].each do |option, value|
      error = assert_raises(ArgumentError) { build_plugin(option => value) }
      assert_includes error.message, option.to_s
    end
  end

  def test_a_project_without_database_yml_is_refused
    empty = Dir.mktmpdir("boto-jobs-empty")
    error = assert_raises(ArgumentError) { Boto::Plugins::Jobs.new(env_name: "test", project_dir: empty) }

    assert_equal "jobs: needs config/database.yml in the project", error.message
  ensure
    FileUtils.remove_entry(empty)
  end

  def test_attach_refuses_a_job_on_a_queue_the_plugin_does_not_declare
    job("Mail") { queue :mail }

    error = assert_raises(Boto::Job::InvalidJob) { attach(build_plugin) }

    assert_includes error.message, "PluginJobsShop::Mail"
    assert_includes error.message, ":mail"
    assert_includes error.message, ":default"
  end

  def test_attach_refuses_an_invalid_job
    job("Empty", perform: false)

    assert_raises(Boto::Job::InvalidJob) { attach(build_plugin) }
  end

  def test_attach_refuses_a_bad_schedule_and_names_the_job
    job("Late") { schedule(at: "25:00") { {} } }

    error = assert_raises(Boto::Jobs::InvalidSchedule) { attach(build_plugin) }

    assert_includes error.message, "PluginJobsShop::Late:"
  end

  def test_schedules_hold_only_the_scheduled_jobs
    job("Nightly") do
      schedule(at: "02:00") { {} }
    end
    job("Plain")

    plugin = attach(build_plugin)

    assert_equal ["PluginJobsShop::Nightly"], plugin.schedules.keys.map(&:name)
    assert_kind_of Boto::Jobs::Schedule, plugin.schedules.values.first
    assert_predicate plugin.schedules, :frozen?
  end

  def test_registry_lists_the_jobs_of_the_project
    job("Nightly")

    plugin = attach(build_plugin)

    assert_equal ["PluginJobsShop::Nightly"], plugin.registry.jobs.map(&:name)
  end

  def test_queue_needs_the_database_only_at_first_use
    plugin = attach(build_plugin)

    assert_raises(Boto::Database::MissingDatabaseError) { plugin.queue }
  end

  def test_console_needs_the_database_like_the_queue
    plugin = attach(build_plugin)

    assert_raises(Boto::Database::MissingDatabaseError) { plugin.console }
  end

  def test_runner_needs_the_database_like_the_queue
    plugin = attach(build_plugin)

    assert_raises(Boto::Database::MissingDatabaseError) { plugin.runner }
  end

  private

  def build_plugin(env_name: "test", **)
    Boto::Plugins::Jobs.new(env_name:, project_dir: @dir, **)
  end

  def attach(plugin) = JobsProject.attach(@namespace, plugin)

  # A job with the no-op perform unless perform: false, which leaves it with neither perform nor steps.
  def job(name, perform: true, &body)
    klass = Class.new(Boto::Job)
    klass.include(JobsProject::Performs) if perform
    klass.class_eval(&body) if body
    @namespace.const_set(name, klass)
  end
end
