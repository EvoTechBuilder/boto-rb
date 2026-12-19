# frozen_string_literal: true

require "test_helper"
require_relative "../../support/oidc_app_fixtures"

class OidcLogoutTest < Minitest::Test
  include OidcAppFixtures

  END_SESSION = "https://provider.test/logout"

  def test_the_url_is_an_external_url_of_the_end_session_endpoint
    url = logout.url(return_to: "/bye")

    assert_instance_of Boto::OAuth2::ExternalUrl, url
    assert url.to_s.start_with?("#{END_SESSION}?")
  end

  def test_the_url_carries_the_client_id_and_the_post_logout_uri_from_the_redirect_uri_origin
    assert_equal({ "client_id" => OIDC_CLIENT_ID, "post_logout_redirect_uri" => "https://app.test/bye" },
                 query_of(logout.url(return_to: "/bye")))
  end

  def test_the_post_logout_uri_keeps_the_script_name_of_the_mount
    url = logout(script_name: "/loja").url(return_to: "/bye")

    assert_equal "https://app.test/loja/bye", query_of(url)["post_logout_redirect_uri"]
  end

  def test_the_post_logout_redirect_uri_option_wins_over_the_return_path
    url = logout(config: config(post_logout_redirect_uri: "https://app.test/goodbye")).url(return_to: "/bye")

    assert_equal "https://app.test/goodbye", query_of(url)["post_logout_redirect_uri"]
  end

  def test_the_id_token_hint_is_in_the_url_when_given
    url = logout.url(return_to: "/bye", id_token: "eyJ.id.token")

    assert_equal "eyJ.id.token", query_of(url)["id_token_hint"]
  end

  def test_the_query_of_the_endpoint_is_kept
    url = logout(endpoint: "#{END_SESSION}?ui_locales=pt-BR").url(return_to: "/bye")

    assert_equal "pt-BR", query_of(url)["ui_locales"]
  end

  private

  def logout(endpoint: END_SESSION, script_name: "", config: self.config)
    Boto::Oidc::Logout.new(config:, endpoint:, script_name:)
  end

  def config(**changes)
    Boto::Oidc::ProviderConfig.build(provider: :corp, options: oidc_options(**changes))
  end

  def query_of(url) = Rack::Utils.parse_query(URI(url.to_s).query)
end
