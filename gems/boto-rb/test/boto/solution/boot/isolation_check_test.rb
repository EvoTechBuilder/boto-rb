# frozen_string_literal: true

require "test_helper"
require "stringio"

class BootIsolationCheckTest < Minitest::Test
  def setup
    @output = StringIO.new
    @warnings = Boto::Boot::Warnings.new(@output)
  end

  def check(env: {})
    Boto::Boot::IsolationCheck.new(solution: nil, root: "/unused", env: env, warnings: @warnings)
  end

  def test_no_names_checks_nothing_and_warns_nothing
    isolation = check

    isolation.verify([])

    assert_empty isolation.checked
    assert_empty @output.string
  end

  def test_skip_env_warns_once_and_leaves_the_projects_unchecked
    isolation = check(env: { Boto::Boot::SKIP_ENV => Boto::Boot::SKIP_VALUE })

    2.times { isolation.verify(["orders"]) }

    assert_empty isolation.checked
    assert_equal "#{Boto::Boot::SKIP_WARNING}\n", @output.string
  end
end
