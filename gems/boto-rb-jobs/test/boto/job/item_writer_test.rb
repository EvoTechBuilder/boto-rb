# frozen_string_literal: true

require "test_helper"

module ItemWriterTestProject
  class OrderRepository < Boto::Repository; end

  class SaveOrders < Boto::Job::ItemWriter
    repository :order_repository

    def write(_items) = nil
  end
end

class ItemWriterTest < Minitest::Test
  def test_a_repository_declared_in_a_writer_resolves_to_the_project_class
    writer = ItemWriterTestProject::SaveOrders.new({})

    assert_equal ItemWriterTestProject::OrderRepository, writer.send(:order_repository)
  end

  def test_a_repository_that_does_not_exist_is_an_error_when_used
    klass = Class.new(Boto::Job::ItemWriter) { repository :missing_repository }
    ItemWriterTestProject.const_set(:MissingWriter, klass)

    assert_raises(Boto::Repository::UnknownRepository) { klass.new({}).send(:missing_repository) }
  end
end
