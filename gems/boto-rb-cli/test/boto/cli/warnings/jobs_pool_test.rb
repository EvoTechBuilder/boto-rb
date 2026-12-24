# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Warnings::JobsPoolTest < Minitest::Test
  Configuration = Struct.new(:declarations) do
    def declared?(name) = declarations.key?(name)
    def options_of(name) = declarations[name]
  end

  def test_warns_when_the_queues_do_not_fit_the_pool
    warnings = pool_warnings(queues: { default: 5, batch: 1 }, pool: 5)

    assert_equal [expected(slots: 6, pool: 5)], warnings
  end

  # The defaults of the plugin and of the database fit together: a new project gets no warning.
  def test_the_default_queue_fits_the_default_pool
    assert_empty pool_warnings(queues: nil, pool: 5)
    assert_equal [expected(slots: 5, pool: 4)], pool_warnings(queues: nil, pool: 4)
  end

  def test_no_warning_without_the_jobs_plugin
    assert_empty warnings_for(Configuration.new({}), pool: 1)
  end

  def test_no_warning_without_a_pool_or_a_configuration
    assert_empty warnings_for(Configuration.new({ jobs: {} }), pool: nil)
    assert_empty warnings_for(nil, pool: 1)
  end

  private

  def pool_warnings(queues:, pool:)
    options = queues.nil? ? {} : { queues: queues }
    warnings_for(Configuration.new({ jobs: options }), pool: pool)
  end

  def warnings_for(configuration, pool:)
    Boto::CLI::Warnings::JobsPool.new(project: "pedidos", configuration: configuration, pool: pool).warnings
  end

  def expected(slots:, pool:)
    format(Boto::CLI::Warnings::JobsPool::MESSAGE, project: "pedidos", slots: slots, pool: pool)
  end
end
