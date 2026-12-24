# frozen_string_literal: true

require "test_helper"
require "support/check_command_helpers"

class Boto::CLI::CheckJobsWarningsTest < Minitest::Test
  include CheckCommandHelpers

  JOB_PATH = "apps/orders/src/jobs/ship.rb"
  CROSS_MESSAGE = "apps/orders/src/jobs/ship.rb:2 enqueues Billing::Jobs::Charge, a job of billing: each project has " \
                  "its own queue, so call an endpoint or publish an event of billing instead"
  SHIP_JOB = <<~RUBY
    class Orders::Jobs::Ship < Boto::Job
      def perform = Billing::Jobs::Charge.perform_later(order_id: 1)
    end
  RUBY

  def test_a_job_of_another_project_fails_the_check
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, JOB_PATH, SHIP_JOB)

      status, _out, err = check_result(cwd)

      assert_equal 1, status
      assert_includes err, CROSS_MESSAGE
    end
  end

  def test_a_solution_without_jobs_keeps_the_output
    Dir.mktmpdir do |cwd|
      write_solution(cwd)

      status, out, err = check_result(cwd)

      assert_equal 0, status
      assert_equal "No isolation violations in 3 projects\n", out
      assert_empty err
    end
  end

  def test_a_job_of_the_own_project_is_not_a_failure
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, JOB_PATH, "class Orders::Jobs::Ship < Boto::Job\n  def perform = Orders::Jobs::Ship.perform_later\nend\n")

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      refute_includes err, "enqueues"
    end
  end

  def test_a_job_without_the_jobs_plugin_is_a_warning
    Dir.mktmpdir do |cwd|
      write_solution(cwd)
      write(cwd, JOB_PATH, "class Orders::Jobs::Ship < Boto::Job\nend\n")

      status, _out, err = check_result(cwd)

      assert_equal 0, status
      assert_includes err, "apps/orders/src/jobs/ship.rb:1 declares the job Orders::Jobs::Ship, but orders has no " \
                           "plugin.use :jobs (add it to config/plugins.rb)"
    end
  end
end
