# frozen_string_literal: true

require "test_helper"

class BootMountsTest < Minitest::Test
  class Solution
    def initialize(*projects) = @projects = projects.to_h { [_1.name, _1] }

    def project(name) = @projects.fetch(name)
  end

  def project(name, template, refs = []) = Boto::Project.new(name: name, template: template, refs: refs, line: 1)

  def mounts(*projects, ports: {})
    Boto::Boot::Mounts.new(solution: Solution.new(*projects), ports: ports,
                           project_dir: ->(name) { "/apps/#{name}" },
                           app: ->(ref, env_name:) { "app #{ref} #{env_name}" })
  end

  def test_a_template_without_mounts_gets_none
    pedidos = project("pedidos", :webapi)

    assert_equal({}, mounts(pedidos).options_for(pedidos, "test"))
  end

  def test_a_gateway_mounts_its_http_refs_and_the_frontends_with_a_port
    gateway = project("gateway", :gateway, %w[pedidos painel])
    options = mounts(gateway, project("pedidos", :webapi), project("painel", :spa), ports: { "painel" => 3002 })
                .options_for(gateway, "test")

    assert_equal({ services: { "pedidos" => "app pedidos test" }, frontends: { "painel" => "http://127.0.0.1:3002" } },
                 options)
  end

  def test_a_gateway_rejects_a_ref_that_is_not_http
    gateway = project("gateway", :gateway, ["dominio"])
    error = assert_raises(Boto::App::BootError) do
      mounts(gateway, project("dominio", :library)).options_for(gateway, "test")
    end

    assert_equal 'gateway gateway: ref "dominio" is not an HTTP project', error.message
  end

  def test_a_spa_without_plugins_file_has_no_site
    painel = project("painel", :spa)

    assert_equal({}, mounts(painel).site_options(painel, nil))
  end
end
