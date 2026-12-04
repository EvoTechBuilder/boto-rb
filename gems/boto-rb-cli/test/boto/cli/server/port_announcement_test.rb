# frozen_string_literal: true

require "test_helper"

class Boto::CLI::PortAnnouncementTest < Minitest::Test
  HOST = "localhost"
  GATEWAY_RESULT = Boto::CLI::Server::PortPlan::Result.new(
    ports: { "catalogo" => 4101, "users" => 6001, "borda" => 3000 },
    random: %w[users],
    gateways: { "borda" => %w[catalogo users] }
  )
  PLAIN_RESULT = Boto::CLI::Server::PortPlan::Result.new(
    ports: { "catalogo" => 4101, "users" => 3000 }, random: [], gateways: {}
  )
  FRONTEND_GATEWAY_RESULT = Boto::CLI::Server::PortPlan::Result.new(
    ports: { "catalogo" => 4101, "painel" => 6002, "borda" => 3000 },
    random: %w[painel],
    gateways: { "borda" => %w[catalogo painel] }
  )
  PLAIN_FRONTEND_RESULT = Boto::CLI::Server::PortPlan::Result.new(
    ports: { "catalogo" => 4101, "painel" => 3000 }, random: [], gateways: {}
  )

  def test_gateway_block_lists_only_its_services
    expected = [
      "Gateway borda on http://localhost:3000",
      "  catalogo  http://localhost:3000/catalogo   http://localhost:4101",
      "  users     http://localhost:3000/users      http://localhost:6001 (random)"
    ]

    assert_equal expected, lines(GATEWAY_RESULT)
  end

  def test_a_companion_url_lines_up_with_the_gateway_table
    expected = [
      "Gateway borda on http://localhost:3000",
      "  catalogo       http://localhost:3000/catalogo   http://localhost:4101",
      "  users          http://localhost:3000/users      http://localhost:6001 (random)",
      "  management-ui  http://localhost:3900"
    ]

    assert_equal expected, lines(GATEWAY_RESULT, companions: { management_ui: 3900 })
  end

  def test_without_gateways_each_project_is_one_line
    expected = ["  catalogo  http://localhost:4101", "  users  http://localhost:3000"]

    assert_equal expected, lines(PLAIN_RESULT)
  end

  def test_frontend_in_the_gateway_block_shows_its_path_and_vite_url
    expected = [
      "Gateway borda on http://localhost:3000",
      "  catalogo  http://localhost:3000/catalogo   http://localhost:4101",
      "  painel    http://localhost:3000/painel     (vite http://localhost:6002)"
    ]

    assert_equal expected, lines(FRONTEND_GATEWAY_RESULT, frontends: %w[painel])
  end

  def test_frontend_without_gateways_ends_with_vite
    expected = ["  catalogo  http://localhost:4101", "  painel  http://localhost:3000 (vite)"]

    assert_equal expected, lines(PLAIN_FRONTEND_RESULT, frontends: %w[painel])
  end

  private

  def lines(result, frontends: [], companions: {})
    Boto::CLI::Server::PortAnnouncement.new(result, host: HOST, frontends: frontends, companions: companions).lines
  end
end
