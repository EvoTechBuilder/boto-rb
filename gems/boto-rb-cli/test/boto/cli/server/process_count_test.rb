# frozen_string_literal: true

require "test_helper"

class Boto::CLI::ProcessCountTest < Minitest::Test
  CPUS = 8
  PROCESSOR_COUNT = -> { CPUS }
  NO_PROCESSOR_COUNT = -> { raise "the processor count was not expected here" }
  NO_CPU_QUOTA = -> {}
  CPU_QUOTA_NOT_EXPECTED = -> { raise "the cgroup quota was not expected here" }
  QUOTA_BELOW_CPUS = -> { 2 }
  QUOTA_ABOVE_CPUS = -> { 16 }

  def test_option_beats_env_and_default
    assert_equal 3, resolve(option: "3", env: { "BOTO_PROCESSES" => "2" }, default: "1")
  end

  def test_env_beats_default
    assert_equal 2, resolve(option: nil, env: { "BOTO_PROCESSES" => "2" }, default: "1")
  end

  def test_default_applies_without_option_or_env
    assert_equal 1, resolve(option: nil, env: {}, default: "1")
  end

  def test_auto_uses_the_injected_processor_count
    assert_equal CPUS, resolve(option: "auto", env: {}, default: "1")
    assert_equal CPUS, resolve(option: nil, env: { "BOTO_PROCESSES" => "auto" }, default: "1")
  end

  def test_auto_from_the_default
    assert_equal CPUS, resolve(option: nil, env: {}, default: "auto")
  end

  def test_reloading_forces_one_process
    assert_equal 1, resolve(option: "auto", env: {}, default: "1", reloading: true)
    assert_equal 1, resolve(option: "4", env: {}, default: "1", reloading: true)
  end

  def test_invalid_values_raise_with_the_value
    ["0", "-1", "abc", "1.5", "", " 2"].each do |value|
      error = assert_raises(Boto::CLI::Error) { resolve(option: value, env: {}, default: "1") }
      assert_equal %(invalid processes "#{value}" (a positive integer or auto)), error.message
    end
  end

  def test_invalid_env_value_raises
    error = assert_raises(Boto::CLI::Error) { resolve(option: nil, env: { "BOTO_PROCESSES" => "0" }, default: "1") }
    assert_equal %(invalid processes "0" (a positive integer or auto)), error.message
  end

  def test_invalid_value_raises_even_when_reloading
    assert_raises(Boto::CLI::Error) { resolve(option: "0", env: {}, default: "1", reloading: true) }
  end

  def test_explicit_count_does_not_ask_for_the_processor_count
    value = Boto::CLI::Server::ProcessCount.resolve(option: "2", env: {}, reloading: false, default: "1",
                                                    processor_count: NO_PROCESSOR_COUNT,
                                                    cpu_quota: CPU_QUOTA_NOT_EXPECTED)

    assert_equal 2, value
  end

  def test_auto_uses_the_cgroup_quota_when_it_is_lower_than_the_cpus
    assert_equal 2, resolve(option: "auto", env: {}, default: "1", cpu_quota: QUOTA_BELOW_CPUS)
  end

  def test_auto_ignores_the_cgroup_quota_when_it_is_higher_than_the_cpus
    assert_equal CPUS, resolve(option: "auto", env: {}, default: "1", cpu_quota: QUOTA_ABOVE_CPUS)
  end

  def test_auto_without_cgroup_quota_uses_the_cpus
    assert_equal CPUS, resolve(option: "auto", env: {}, default: "1", cpu_quota: NO_CPU_QUOTA)
  end

  def test_auto_is_never_below_one
    value = Boto::CLI::Server::ProcessCount.resolve(option: "auto", env: {}, reloading: false, default: "1",
                                                    processor_count: -> { 0 }, cpu_quota: NO_CPU_QUOTA)

    assert_equal 1, value
  end

  def test_the_cgroup_quota_is_not_read_for_an_explicit_count
    value = Boto::CLI::Server::ProcessCount.resolve(option: "3", env: {}, reloading: false, default: "1",
                                                    processor_count: PROCESSOR_COUNT,
                                                    cpu_quota: CPU_QUOTA_NOT_EXPECTED)

    assert_equal 3, value
  end

  private

  def resolve(option:, env:, default:, reloading: false, cpu_quota: NO_CPU_QUOTA)
    Boto::CLI::Server::ProcessCount.resolve(option: option, env: env, reloading: reloading, default: default,
                                            processor_count: PROCESSOR_COUNT, cpu_quota: cpu_quota)
  end
end
