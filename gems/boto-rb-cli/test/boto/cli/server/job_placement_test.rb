# frozen_string_literal: true

require "test_helper"
require "support/fake_jobs"
require "stringio"

class Boto::CLI::Server::JobPlacementTest < Minitest::Test
  def test_no_jobs_means_no_runs_of_any_kind
    placement = place([FakeJobs::App.new("web", [])], single_process: false)

    assert_nil placement.inline
    assert_nil placement.own
    assert_equal 0, placement.own_processes
    refute placement.workers?(1)
  end

  def test_zero_processes_runs_inside_the_serving_processes
    events = []
    placement = place([app("a", events, processes: 0)], single_process: false)

    assert_equal ["a"], names(placement.inline)
    assert_nil placement.own
    assert_equal 0, placement.inline.processes
    refute placement.workers?(1)
  end

  def test_processes_above_zero_run_in_processes_of_their_own
    events = []
    placement = place([app("a", events, processes: 2)], single_process: false)

    assert_nil placement.inline
    assert_equal ["a"], names(placement.own)
    assert_equal 2, placement.own_processes
    assert placement.workers?(1)
  end

  def test_each_app_goes_where_its_processes_say
    events = []
    placement = place([app("a", events, processes: 0), app("b", events, processes: 3)], single_process: false)

    assert_equal ["a"], names(placement.inline)
    assert_equal ["b"], names(placement.own)
    assert_equal 3, placement.own_processes
  end

  def test_a_single_development_process_runs_everything_inside_the_server
    events = []
    placement = place([app("a", events, processes: 2)], single_process: true)

    assert_equal ["a"], names(placement.inline)
    assert_nil placement.own
    refute placement.workers?(1)
  end

  def test_prepare_covers_the_jobs_of_both_places
    events = []
    placement = place([app("a", events, processes: 0), app("b", events, processes: 2)], single_process: false)

    placement.prepare

    assert_equal [[:prepare, "a"], [:prepare, "b"]], events
  end

  def test_several_web_processes_need_the_pool_even_without_jobs_of_their_own
    placement = place([FakeJobs::App.new("web", [])], single_process: false)

    assert placement.workers?(2)
  end

  private

  def app(name, events, processes:)
    FakeJobs::App.new(name, events, plugins: [FakeJobs::Plugin.new(name, events, processes:)])
  end

  def place(apps, single_process:)
    Boto::CLI::Server::JobPlacement.new(apps:, single_process:, out: StringIO.new)
  end

  def names(jobs) = jobs.apps.map(&:name)
end
