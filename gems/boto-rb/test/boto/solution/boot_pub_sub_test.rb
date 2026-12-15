# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"

class Boto::BootPubSubTest < Minitest::Test
  FIXTURE = File.expand_path("../../fixtures/environment", __dir__)
  PUB_SUB_PLUGINS_FILE = "Boto::Plugin.configure { |plugin| plugin.use :pubsub }"

  def setup
    @root = Dir.mktmpdir("boto-pubsub")
    FileUtils.cp_r(File.join(FIXTURE, "."), @root)
    @boots = []
  end

  def teardown
    @boots.each(&:shutdown)
    FileUtils.remove_entry(@root)
  end

  def test_projects_of_one_solution_share_the_pub_sub_store
    write("apps/orders/config/plugins.rb", PUB_SUB_PLUGINS_FILE)
    write("apps/pedidos/config/plugins.rb", PUB_SUB_PLUGINS_FILE)
    boot = build_boot

    orders = boot.configuration("orders", env_name: "development").plugin(:pubsub)
    pedidos = boot.configuration("pedidos", env_name: "development").plugin(:pubsub)

    assert_same orders.store, pedidos.store
  end

  def test_explicit_store_option_wins_over_the_shared_store
    write("apps/orders/config/plugins.rb", PUB_SUB_PLUGINS_FILE)
    write("apps/pedidos/config/plugins.rb",
          "Boto::Plugin.configure { |plugin| plugin.use :pubsub, store: Boto::PubSub::MemoryStore.new }")
    boot = build_boot

    orders = boot.configuration("orders", env_name: "development").plugin(:pubsub)
    pedidos = boot.configuration("pedidos", env_name: "development").plugin(:pubsub)

    refute_same orders.store, pedidos.store
  end

  def test_invalid_on_publish_error_fails_at_boot
    write("apps/orders/config/plugins.rb",
          "Boto::Plugin.configure { |plugin| plugin.use :pubsub, on_publish_error: :ignore }")

    # The plugins are built when the project's app is booted, which is where the bad option must fail.
    assert_raises(ArgumentError) { build_boot.configuration("orders", env_name: "development").plugins }
  end

  private

  def build_boot
    boot = Boto::Boot.new(Boto::Botofile.load(File.join(@root, "Botofile")), root: @root, env: {},
                                                                             warn_output: StringIO.new)
    @boots << boot
    boot
  end

  def write(relative_path, content)
    path = File.join(@root, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end
end
