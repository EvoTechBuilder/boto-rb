# frozen_string_literal: true

require "test_helper"
require "stringio"

class Boto::CLI::RunBannerTest < Minitest::Test
  ASSIGNMENT = Struct.new(:ports, :gateways).new({}, {})

  def test_says_it_is_running_without_reload_or_processes
    out = StringIO.new

    banner(out).call(ASSIGNMENT, host: "127.0.0.1", reloading: false, processes: 1, frontends: [], companions: {})

    assert_equal "Boto running (Ctrl-C to stop)\n", out.string
  end

  def test_names_the_reload_and_the_process_count_when_they_apply
    out = StringIO.new

    banner(out).call(ASSIGNMENT, host: "127.0.0.1", reloading: true, processes: 3, frontends: [], companions: {})

    assert_equal "Boto running (Ctrl-C to stop, reload on)\n3 processes\n", out.string
  end

  private

  def banner(out) = Boto::CLI::Server::RunBanner.new(out: out)
end
