# frozen_string_literal: true

require "test_helper"
require "support/storage_project"

class StoragePluginTest < Minitest::Test
  include StorageProject

  # A service type that serves its own URLs, so the plugin needs no FileServer and no secret for it.
  class SignedService < Boto::Storage::Service
    def signed_url(key, **) = "https://cdn.example/#{name}/#{key}"
  end

  Boto::Storage::Service.register("Signed", SignedService) unless Boto::Storage::Service.registry.key?("Signed")

  KEY = "products/0193b1f2-7c1e-7a5b-9f0e-2a4c6e8d1f00.png"

  def setup
    @dir = Dir.mktmpdir("storage-plugin")
    copy_project(@dir)
  end

  def teardown = FileUtils.remove_entry(@dir)

  def test_configure_refuses_a_project_without_storage_yml
    empty = Dir.mktmpdir("no-storage")
    error = assert_raises(ArgumentError) { plugin_for(empty) }

    assert_match(%r{needs config/storage.yml}, error.message)
  ensure
    FileUtils.remove_entry(empty)
  end

  def test_disk_services_keep_the_plugin_in_the_stack
    assert_predicate plugin_for(@dir), :handles_requests?
  end

  def test_only_signed_services_keep_the_plugin_out_of_the_stack_and_need_no_secret
    write_config("cdn:\n  service: Signed\n")
    plugin = plugin_for(@dir, default: :cdn, env: {})
    plugin.start

    refute_predicate plugin, :handles_requests?
    assert_equal "https://cdn.example/cdn/#{KEY}", plugin.default.url(attachment_for("cdn"))
  end

  def test_a_mirror_follows_its_primary
    write_config("cdn:\n  service: Signed\nbackup:\n  service: Signed\nmirror:\n  service: Mirror\n  " \
                 "primary: cdn\n  mirrors: [backup]\n")

    refute_predicate plugin_for(@dir, default: :mirror, env: {}), :handles_requests?
  end

  def test_start_without_a_secret_fails_outside_development
    error = assert_raises(Boto::Security::SecretKey::Missing) do
      plugin_for(@dir, env_name: "production", env: {}).start
    end

    assert_match(/BOTO_SECRET_KEY/, error.message)
  end

  def test_the_default_handle_is_the_one_of_the_default_service
    plugin = started(plugin_for(@dir))

    assert_same plugin.default, plugin.handle("local")
    assert_same plugin.handle("archive"), plugin.handle(:archive)
  end

  def test_a_request_outside_the_storage_path_goes_to_the_app
    plugin = started(plugin_for(@dir))
    seen = nil

    status, = plugin.call({ "PATH_INFO" => "/products", "SCRIPT_NAME" => "" }, lambda { |env|
      seen = env
      [200, {}, []]
    })

    assert_equal 200, status
    assert_equal "/products", seen["PATH_INFO"]
  end

  def test_a_request_to_the_storage_path_is_answered_by_the_file_server
    plugin = started(plugin_for(@dir))
    reached = false

    status, = plugin.call({ "REQUEST_METHOD" => "GET", "PATH_INFO" => "/_boto/storage/local/#{KEY}",
                            "QUERY_STRING" => "" }, lambda { |_env|
                                                      reached = true
                                                      [200, {}, []]
                                                    })

    assert_equal 404, status
    refute reached
  end

  def test_urls_signed_in_a_request_carry_its_script_name
    plugin = started(plugin_for(@dir))
    attachment = plugin.default.put(File.open(PNG, "rb"), filename: "foto.png", content_type: "image/png")
    url = nil

    plugin.call({ "SCRIPT_NAME" => "/painel", "PATH_INFO" => "/x" },
                lambda { |_env|
                  url = plugin.default.url(attachment)
                  [200, {}, []]
                })

    assert url.start_with?("/painel/_boto/storage/local/"), url
  end

  def test_urls_signed_outside_a_request_have_no_script_name
    plugin = started(plugin_for(@dir))
    attachment = plugin.default.put(File.open(PNG, "rb"), filename: "foto.png", content_type: "image/png")
    plugin.call({ "SCRIPT_NAME" => "/painel", "PATH_INFO" => "/x" }, ->(_env) { [200, {}, []] })

    assert plugin.default.url(attachment).start_with?("/_boto/storage/local/")
  end

  def test_health_check_is_healthy_with_a_writable_root
    plugin = started(plugin_for(@dir))

    assert plugin.health_checks[:storage].call
  end

  def test_health_check_fails_when_a_root_cannot_be_written
    skip "root writes anywhere" if Process.uid.zero?

    locked = File.join(@dir, "locked")
    FileUtils.mkdir_p(locked)
    File.chmod(0o555, locked)
    write_config("local:\n  service: Disk\n  root: locked/store\n")
    plugin = started(plugin_for(@dir))

    refute plugin.health_checks[:storage].call
  ensure
    File.chmod(0o755, locked) if locked && File.directory?(locked)
  end

  private

  def started(plugin)
    plugin.attach(Struct.new(:title).new("StorageUploads"))
    plugin.start
    plugin
  end

  def write_config(text) = File.write(File.join(@dir, "config", "storage.yml"), text)

  def attachment_for(service)
    Boto::Attachment.new(service:, key: KEY, filename: "foto.png", content_type: "image/png", size: 1,
                         checksum: "sha256-x")
  end
end
