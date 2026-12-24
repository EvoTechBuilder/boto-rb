# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Warnings::JobsCrossProjectTest < Minitest::Test
  Project = Struct.new(:name, :namespace_name)
  Enqueue = Boto::CLI::Warnings::JobVisitor::Enqueue
  PROJECTS = [Project.new("pedidos", "Pedidos"), Project.new("billing", "Billing")].freeze
  OWNERS = { "Pedidos::Ship" => "pedidos" }.freeze
  MESSAGE = "apps/pedidos/src/x.rb:4 enqueues Billing::Jobs::Charge, a job of billing: each project has its own " \
            "queue, so call an endpoint or publish an event of billing instead"

  def test_fails_on_a_job_namespace_of_another_project
    assert_equal [MESSAGE], failures_of(constant: "Billing::Jobs::Charge", owners: {})
  end

  def test_fails_on_a_job_class_of_another_project_known_by_its_owner
    assert_equal ["apps/pedidos/src/x.rb:4 enqueues Pedidos::Ship, a job of pedidos: each project has its own queue, " \
                  "so call an endpoint or publish an event of pedidos instead"],
                 failures_of(constant: "Pedidos::Ship", owners: OWNERS, project: "billing")
  end

  def test_no_failure_on_a_job_of_the_same_project
    assert_empty failures_of(constant: "Pedidos::Jobs::Ship", owners: {}, project: "pedidos")
  end

  def test_no_failure_on_a_constant_that_is_not_a_job
    assert_empty failures_of(constant: "Billing::Rate", owners: {})
  end

  private

  def failures_of(constant:, owners:, project: "pedidos")
    enqueue = Enqueue.new(constant: constant, path: "apps/pedidos/src/x.rb", line: 4)
    Boto::CLI::Warnings::JobsCrossProject.new(project: Project.new(project, project.capitalize), projects: PROJECTS,
                                              enqueues: [enqueue], owners: owners).failures
  end
end
