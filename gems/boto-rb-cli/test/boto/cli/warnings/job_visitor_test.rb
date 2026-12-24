# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Warnings::JobVisitorTest < Minitest::Test
  Visitor = Boto::CLI::Warnings::JobVisitor

  def test_finds_a_class_that_inherits_boto_job
    visitor = read(<<~RUBY)
      class Orders::Jobs::Ship < Boto::Job
      end
    RUBY

    assert_equal ["Orders::Jobs::Ship"], visitor.declarations.map(&:name)
    assert_equal [1], visitor.declarations.map(&:line)
  end

  def test_names_a_class_inside_a_module
    visitor = read(<<~RUBY)
      module Orders
        class Ship < Boto::Job
        end
      end
    RUBY

    assert_equal ["Orders::Ship"], visitor.declarations.map(&:name)
  end

  def test_ignores_a_class_with_another_superclass
    visitor = read("class Orders::Ship < Boto::Endpoint\nend\n")

    assert_empty visitor.declarations
  end

  def test_finds_the_constant_of_a_perform_later
    visitor = read("Billing::Jobs::Charge.perform_later(order_id: 1)\n")

    assert_equal ["Billing::Jobs::Charge"], visitor.enqueues.map(&:constant)
    assert_equal [1], visitor.enqueues.map(&:line)
  end

  def test_finds_the_constant_before_a_set_chain
    visitor = read("Billing::Jobs::Charge.set(wait: 600).perform_later(order_id: 1)\n")

    assert_equal ["Billing::Jobs::Charge"], visitor.enqueues.map(&:constant)
  end

  def test_skips_a_receiver_that_is_not_a_constant
    visitor = read("charge.perform_later(order_id: 1)\n")

    assert_empty visitor.enqueues
  end

  def test_skips_a_perform_now_and_a_comment
    visitor = read("# Billing::Jobs::Charge.perform_later\nBilling::Jobs::Charge.perform_now(order_id: 1)\n")

    assert_empty visitor.enqueues
  end

  private

  def read(source) = Visitor.read(source, path: "apps/orders/src/x.rb")
end
