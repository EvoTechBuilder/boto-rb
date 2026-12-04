# frozen_string_literal: true

require "test_helper"
require "json"
require "stringio"

class FrontendRunnerTest < Minitest::Test
  Project = Struct.new(:path, :refs)
  Plan = Struct.new(:projects) do
    def project(name) = projects.fetch(name)
  end
  Vite = Struct.new(:options) do
    def start = nil
  end

  PLAN = Plan.new({ "painel" => Project.new("apps/painel", %w[pedidos]), "pedidos" => Project.new("apps/pedidos", []) })
  PORTS = { "painel" => 6001, "pedidos" => 4101 }.freeze
  MANAGEMENT = { management_ui: 3900 }.freeze

  def test_proxy_has_only_the_refs_without_the_management_ui
    assert_equal({ "/pedidos" => "http://127.0.0.1:4101" }, proxy_of)
  end

  def test_management_ui_is_proxied_at_the_root_without_a_gateway
    env = env_of(companions: MANAGEMENT)

    assert_equal "/", env["BOTO_BASE_PATH"]
    assert_equal({ "/pedidos" => "http://127.0.0.1:4101", "/_boto" => "http://127.0.0.1:3900/spas/painel" },
                 JSON.parse(env["BOTO_PROXY"]))
  end

  def test_management_ui_is_proxied_under_the_gateway_base_path
    env = env_of(companions: MANAGEMENT, gateways: { "borda" => %w[painel] })

    assert_equal "/painel/", env["BOTO_BASE_PATH"]
    assert_equal("http://127.0.0.1:3900/spas/painel", proxy_of(env)["/painel/_boto"])
  end

  def test_gateway_without_the_management_ui_keeps_the_refs_only
    assert_equal({ "/pedidos" => "http://127.0.0.1:4101" }, proxy_of(env_of(gateways: { "borda" => %w[painel] })))
  end

  private

  def proxy_of(env = env_of) = JSON.parse(env["BOTO_PROXY"])

  def env_of(companions: {}, gateways: {})
    vites = []
    runner = Boto::CLI::Frontend::Runner.new(
      plan: PLAN, names: ["painel"], ports: PORTS, gateways: gateways, root: "/solution", host: "127.0.0.1",
      path: "", err: StringIO.new, enabled: true, client_sync: nil, companions: companions,
      vite_factory: ->(**options) { Vite.new(options).tap { |vite| vites << vite } }
    )
    runner.start
    vites.first.options.fetch(:env)
  end
end
