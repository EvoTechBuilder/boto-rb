# frozen_string_literal: true

require "test_helper"

module RegistryTestShop
  class Zeta < Boto::Job; end

  module Jobs
    class Alpha < Boto::Job; end

    class Beta < Alpha; end
  end
end

module RegistryTestOther
  class Gamma < Boto::Job; end
end

module RegistryReloadShop
  class Stale < Boto::Job; end
end

class JobsRegistryTest < Minitest::Test
  def registry = Boto::Jobs::Registry.new(RegistryTestShop)

  def test_jobs_lists_the_classes_of_the_namespace_sorted_by_name
    assert_equal %w[RegistryTestShop::Jobs::Alpha RegistryTestShop::Jobs::Beta RegistryTestShop::Zeta],
                 registry.jobs.map(&:name)
  end

  def test_jobs_leaves_out_other_namespaces_and_anonymous_classes
    Class.new(Boto::Job)

    refute_includes registry.jobs.map(&:name), "RegistryTestOther::Gamma"
    assert(registry.jobs.all? { it.name&.start_with?("RegistryTestShop::") })
  end

  def test_fetch_finds_a_job_by_its_full_name
    assert_same RegistryTestShop::Jobs::Beta, registry.fetch("RegistryTestShop::Jobs::Beta")
  end

  def test_fetch_returns_nil_for_a_name_outside_the_list
    assert_nil registry.fetch("RegistryTestOther::Gamma")
    assert_nil registry.fetch("Object")
  end

  def test_the_list_is_built_once_per_instance
    instance = registry

    assert_same instance.jobs, instance.jobs
  end

  def test_a_class_replaced_by_a_reload_is_left_out
    stale = RegistryReloadShop::Stale
    RegistryReloadShop.send(:remove_const, :Stale)
    RegistryReloadShop.const_set(:Stale, Class.new(Boto::Job))
    current = RegistryReloadShop::Stale
    reloaded = Boto::Jobs::Registry.new(RegistryReloadShop)

    assert_equal [current], reloaded.jobs
    refute_includes reloaded.jobs, stale
  end
end
