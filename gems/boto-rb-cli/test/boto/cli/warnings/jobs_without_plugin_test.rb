# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Warnings::JobsWithoutPluginTest < Minitest::Test
  Declaration = Boto::CLI::Warnings::JobVisitor::Declaration
  Configuration = Struct.new(:plugins) { def declared?(name) = plugins.include?(name) }
  DECLARATIONS = [Declaration.new(name: "Orders::Jobs::Ship", path: "apps/orders/src/jobs/ship.rb", line: 3)].freeze
  MESSAGE = "apps/orders/src/jobs/ship.rb:3 declares the job Orders::Jobs::Ship, but orders has no plugin.use :jobs " \
            "(add it to config/plugins.rb)"

  def test_warns_about_a_job_without_the_plugin
    assert_equal [MESSAGE], warnings_for(Configuration.new([]), DECLARATIONS)
  end

  def test_no_warning_with_the_plugin
    assert_empty warnings_for(Configuration.new([:jobs]), DECLARATIONS)
  end

  def test_no_warning_without_jobs
    assert_empty warnings_for(Configuration.new([]), [])
  end

  def test_no_warning_when_the_configuration_could_not_be_evaluated
    assert_empty warnings_for(nil, DECLARATIONS)
  end

  private

  def warnings_for(configuration, declarations)
    Boto::CLI::Warnings::JobsWithoutPlugin.new(project: "orders", configuration: configuration,
                                               declarations: declarations).warnings
  end
end
