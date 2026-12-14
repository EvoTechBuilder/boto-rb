# frozen_string_literal: true

require "test_helper"
require "boto/database"
require "support/storage_project"

# `storage` in endpoints and the `Boto::Storage.for` of the tests. The helper is private, so the tests call it
# through send on an instance that skips initialize: the helper only reads the class.
class StorageHelpersTest < Minitest::Test
  include StorageProject

  def setup
    @dir = Dir.mktmpdir("storage-helpers")
    copy_project(@dir)
  end

  def teardown = FileUtils.remove_entry(@dir)

  def test_storage_without_the_plugin_names_the_project
    bind(StorageBare, [])

    error = assert_raises(Boto::Storage::NotConfigured) { StorageBare::Probe.allocate.send(:storage) }

    assert_match(/StorageBare has no storage/, error.message)
  end

  def test_storage_with_an_unknown_name_raises_unknown_service
    start_app(plugin_for(@dir))

    assert_raises(Boto::Storage::UnknownService) { StorageUploads::Upload.allocate.send(:storage, :missing) }
  end

  def test_storage_with_a_name_returns_that_service
    start_app(plugin_for(@dir))

    assert_kind_of Boto::Storage::Handle, StorageUploads::Upload.allocate.send(:storage, :archive)
  end

  def test_a_repository_named_storage_conflicts_with_the_helper
    klass = Class.new(Boto::Endpoint)

    assert_raises(Boto::Repository::NameConflict) { klass.repository(:storage) }
  end

  def test_storage_for_a_booted_project_is_its_default_handle
    plugin = plugin_for(@dir, default: :archive)
    start_app(plugin)

    assert_same plugin.default, Boto::Storage.for(:storage_uploads)
    assert_same plugin.handle("local"), Boto::Storage.for(:storage_uploads, :local)
  end

  private

  def bind(namespace, plugins)
    context = Boto::ProjectContext.new(name: namespace.name, env_name: "test", env: {}, plugins:)
    namespace.extend(Boto::ProjectApp::Namespace).bind_app(context)
  end
end

# A project with no storage plugin: its endpoints must say so, not fail on a missing file.
module StorageBare
  class Probe < Boto::Endpoint
    get "/probe"
  end
end
