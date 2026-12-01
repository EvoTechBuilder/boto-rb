# frozen_string_literal: true

require "test_helper"

class InstanceTest < Minitest::Test
  def test_id_joins_the_host_and_the_pid
    assert_equal "worker-1-42", Boto::Telemetry::Instance.id(pid: 42, hostname: "worker-1")
  end

  def test_each_pid_gets_its_own_id
    refute_equal Boto::Telemetry::Instance.id(pid: 1, hostname: "host"),
                 Boto::Telemetry::Instance.id(pid: 2, hostname: "host")
  end

  def test_resource_carries_the_id_of_the_current_process
    attributes = Boto::Telemetry::Instance.resource.attribute_enumerator.to_h

    assert_equal Boto::Telemetry::Instance.id, attributes[Boto::Telemetry::Instance::ID_KEY]
    assert_includes attributes[Boto::Telemetry::Instance::ID_KEY], Process.pid.to_s
  end
end
