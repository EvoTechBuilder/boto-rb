# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class RuntimeTest < Minitest::Test
  def test_cgroup_gives_memory_and_both_limits
    with_roots do |cgroup, proc_root|
      write(cgroup, "memory.current", "431000000\n")
      write(cgroup, "memory.max", "1073741824\n")
      write(cgroup, "cpu.max", "200000 100000\n")

      reading = build(cgroup, proc_root).read

      assert_equal 431_000_000, reading[:memory]
      assert_equal "cgroup", reading[:memory_source]
      assert_equal 1_073_741_824, reading[:memory_limit]
      assert_equal 2.0, reading[:cpu_limit]
    end
  end

  def test_max_means_no_limit
    with_roots do |cgroup, proc_root|
      write(cgroup, "memory.current", "100")
      write(cgroup, "memory.max", "max\n")
      write(cgroup, "cpu.max", "max 100000\n")

      reading = build(cgroup, proc_root).read

      assert_nil reading[:memory_limit]
      assert_nil reading[:cpu_limit]
    end
  end

  def test_without_cgroup_reads_the_statm_pages
    with_roots do |cgroup, proc_root|
      write(proc_root, File.join("self", "statm"), "5000 1200 300 1 0 900 0\n")

      reading = build(cgroup, proc_root).read

      assert_equal 1200 * Boto::Telemetry::Metrics::Runtime::PAGE_SIZE, reading[:memory]
      assert_equal "process", reading[:memory_source]
      assert_nil reading[:memory_limit]
    end
  end

  def test_without_cgroup_and_proc_uses_the_injected_ps
    with_roots do |cgroup, proc_root|
      runtime = build(cgroup, proc_root, ps: ->(pid) { pid == 42 ? "2048\n" : nil })

      reading = runtime.read

      assert_equal 2 * 1024 * 1024, reading[:memory]
      assert_equal "process", reading[:memory_source]
    end
  end

  def test_ps_failure_gives_no_memory
    with_roots do |cgroup, proc_root|
      runtime = build(cgroup, proc_root, ps: ->(_pid) { raise Errno::ENOENT })

      assert_nil runtime.read[:memory]
    end
  end

  def test_nothing_available_gives_nil_memory
    with_roots do |cgroup, proc_root|
      reading = build(cgroup, proc_root).read

      assert_nil reading[:memory]
      assert_nil reading[:memory_source]
      assert_nil reading[:memory_limit]
      assert_nil reading[:cpu_limit]
    end
  end

  def test_cpu_is_the_growth_between_two_reads
    with_roots do |cgroup, proc_root|
      times = [10.0, 12.5]
      runtime = build(cgroup, proc_root, cpu_clock: -> { times.shift })

      assert_in_delta 0.0, runtime.read[:cpu]
      assert_in_delta 2.5, runtime.read[:cpu]
    end
  end

  def test_gc_count_is_the_growth_between_two_reads
    with_roots do |cgroup, proc_root|
      counts = [7, 9]
      runtime = build(cgroup, proc_root, gc: -> { counts.shift })

      assert_equal 0, runtime.read[:gc_count]
      assert_equal 2, runtime.read[:gc_count]
    end
  end

  def test_pool_is_whatever_the_callable_returns
    with_roots do |cgroup, proc_root|
      runtime = build(cgroup, proc_root, pool: -> { { size: 20, in_use: 8 } })

      assert_equal({ size: 20, in_use: 8 }, runtime.read[:pool])
    end
  end

  def test_missing_pool_is_nil
    with_roots do |cgroup, proc_root|
      assert_nil build(cgroup, proc_root).read[:pool]
    end
  end

  private

  # Defaults keep the test host out of it: no real ps, a fixed clock and no pool.
  def build(cgroup, proc_root, **options)
    defaults = {
      cgroup_root: cgroup, proc_root: proc_root, ps: ->(_pid) { nil }, cpu_clock: -> { 0.0 },
      pid: 42, gc: -> { 0 }, pool: -> { nil }
    }
    Boto::Telemetry::Metrics::Runtime.new(**defaults.merge(options))
  end

  def with_roots
    Dir.mktmpdir do |dir|
      cgroup = File.join(dir, "cgroup")
      proc_root = File.join(dir, "proc")
      FileUtils.mkdir_p([cgroup, proc_root])
      yield cgroup, proc_root
    end
  end

  def write(root, name, content)
    path = File.join(root, name)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end
end
