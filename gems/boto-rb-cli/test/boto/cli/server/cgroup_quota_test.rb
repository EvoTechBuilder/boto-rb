# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::CgroupQuotaTest < Minitest::Test
  def test_v2_quota_gives_whole_cpus
    with_root("cpu.max" => "200000 100000") { |root| assert_equal 2, cpus(root) }
  end

  def test_v2_quota_rounds_up_to_the_next_cpu
    with_root("cpu.max" => "150000 100000") { |root| assert_equal 2, cpus(root) }
  end

  def test_v2_max_means_no_quota
    with_root("cpu.max" => "max 100000") { |root| assert_nil cpus(root) }
  end

  def test_v1_quota_gives_whole_cpus
    with_root("cpu/cpu.cfs_quota_us" => "300000\n", "cpu/cpu.cfs_period_us" => "100000\n") do |root|
      assert_equal 3, cpus(root)
    end
  end

  def test_v1_quota_of_minus_one_means_no_quota
    with_root("cpu/cpu.cfs_quota_us" => "-1\n", "cpu/cpu.cfs_period_us" => "100000\n") do |root|
      assert_nil cpus(root)
    end
  end

  def test_no_files_means_no_quota
    with_root({}) { |root| assert_nil cpus(root) }
  end

  def test_malformed_files_mean_no_quota
    with_root("cpu.max" => "abc 100000") { |root| assert_nil cpus(root) }
    with_root("cpu.max" => "200000") { |root| assert_nil cpus(root) }
    with_root("cpu.max" => "1 2 3") { |root| assert_nil cpus(root) }
    with_root("cpu.max" => "0 100000") { |root| assert_nil cpus(root) }
    with_root("cpu/cpu.cfs_quota_us" => "1.5", "cpu/cpu.cfs_period_us" => "100000") do |root|
      assert_nil cpus(root)
    end
  end

  def test_v1_without_the_period_means_no_quota
    with_root("cpu/cpu.cfs_quota_us" => "200000") { |root| assert_nil cpus(root) }
  end

  def test_missing_root_means_no_quota
    assert_nil Boto::CLI::Server::CgroupQuota.cpus(root: File.join(Dir.tmpdir, "boto-no-cgroup-#{Process.pid}"))
  end

  private

  def cpus(root)
    Boto::CLI::Server::CgroupQuota.cpus(root: root)
  end

  def with_root(files)
    Dir.mktmpdir do |root|
      files.each do |relative_path, content|
        FileUtils.mkdir_p(File.dirname(File.join(root, relative_path)))
        File.write(File.join(root, relative_path), content)
      end
      yield root
    end
  end
end
