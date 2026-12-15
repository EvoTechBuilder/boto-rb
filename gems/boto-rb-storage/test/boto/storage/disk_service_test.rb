# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"
require_relative "../../support/service_contract"

class DiskServiceTest < Minitest::Test
  include ServiceContract

  # Reads one chunk, then fails like a disk that disappears mid-copy.
  class BrokenIO
    def initialize(chunk)
      @chunk = chunk
      @reads = 0
    end

    def read(_length = nil, outbuf = +"")
      @reads += 1
      raise IOError, "disk gone" if @reads > 1

      outbuf.replace(@chunk)
    end
  end

  def setup
    @root = Dir.mktmpdir
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def build_service
    Boto::Storage::DiskService.new(name: "disk", root: @root)
  end

  def test_write_puts_the_file_under_the_root
    write(build_service, ServiceContract::KEY, ServiceContract::BODY)

    assert_equal ServiceContract::BODY, File.binread(File.join(@root, ServiceContract::KEY))
  end

  def test_open_returns_a_file_with_its_path
    service = build_service
    write(service, ServiceContract::KEY, ServiceContract::BODY)

    io = service.open(ServiceContract::KEY)

    assert_equal File.join(@root, ServiceContract::KEY), io.path
    io.close
  end

  def test_failed_copy_leaves_neither_the_file_nor_the_temp_file
    service = build_service

    assert_raises(IOError) do
      service.write(ServiceContract::KEY, BrokenIO.new("partial"), content_type: "text/plain", checksum: "x")
    end

    refute service.exist?(ServiceContract::KEY)
    assert_empty Dir.glob(File.join(@root, "**", "*")).select { |path| File.file?(path) }
  end

  def test_key_that_escapes_the_root_is_refused_on_write
    error = assert_raises(Boto::Storage::InvalidKey) do
      build_service.write("../escape.txt", StringIO.new("x"), content_type: "text/plain", checksum: "x")
    end

    assert_match(/outside the root/, error.message)
    refute_path_exists File.join(File.dirname(@root), "escape.txt")
  end

  def test_key_that_escapes_the_root_is_refused_on_open
    assert_raises(Boto::Storage::InvalidKey) { build_service.open("../escape.txt") }
  end

  def test_relative_root_is_resolved_by_the_project_dir
    project_dir = Dir.mktmpdir
    service = Boto::Storage::DiskService.new(name: "disk", root: "storage", project_dir: project_dir)

    assert_equal File.join(project_dir, "storage"), service.root
  ensure
    FileUtils.remove_entry(project_dir)
  end

  def test_absolute_root_is_kept
    service = Boto::Storage::DiskService.new(name: "disk", root: @root, project_dir: "/elsewhere")

    assert_equal @root, service.root
  end

  def test_missing_root_raises_argument_error
    assert_raises(ArgumentError) { Boto::Storage::DiskService.new(name: "disk") }
  end

  def test_lookup_finds_the_disk_service
    assert_equal Boto::Storage::DiskService, Boto::Storage::Service.lookup("Disk")
  end

  def test_healthy_creates_a_missing_root_and_reports_it_writable
    root = File.join(@root, "not_yet")
    service = Boto::Storage::DiskService.new(name: "disk", root: root)

    assert_predicate service, :healthy?
    assert File.directory?(root)
  end

  def test_healthy_is_false_when_the_root_cannot_be_created
    skip "root writes anywhere" if Process.uid.zero?

    locked = File.join(@root, "locked")
    FileUtils.mkdir_p(locked)
    File.chmod(0o555, locked)
    service = Boto::Storage::DiskService.new(name: "disk", root: File.join(locked, "store"))

    refute_predicate service, :healthy?
  ensure
    File.chmod(0o755, locked) if locked && File.directory?(locked)
  end

  private

  def write(service, key, body)
    service.write(key, StringIO.new(body), content_type: "text/plain", checksum: "sha256-test")
  end
end
