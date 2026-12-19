# frozen_string_literal: true

require "test_helper"
require "boto/oidc"
require "stringio"

class Boto::CLI::Warnings::OidcOptionsTest < Minitest::Test
  # Only what the warning reads: the slots of the :oidc plugin, each with its name and weakened options.
  Plugin = Struct.new(:slots)
  Slot = Struct.new(:name, :weakened_options)
  Entry = Struct.new(:option, :reason)

  PROJECT = "painel"

  def test_a_weakened_option_warns_with_its_option_and_provider
    reason = "without S256 PKCE, an intercepted code can be redeemed"
    plugin = Plugin.new([Slot.new(:google, [Entry.new(:pkce, reason)])])

    assert_equal ["painel: oidc google: pkce: #{reason}"], warnings_for(plugin)
  end

  def test_each_weakened_option_of_each_provider_warns
    plugin = Plugin.new([Slot.new(:google, [Entry.new(:pkce, "a"), Entry.new(:nonce, "b")]),
                         Slot.new(:corp, [Entry.new(:leeway, "c")])])

    assert_equal 3, warnings_for(plugin).size
  end

  def test_a_provider_without_weakened_options_does_not_warn
    assert_empty warnings_for(Plugin.new([Slot.new(:google, [])]))
  end

  def test_no_plugin_does_not_warn
    assert_empty warnings_for(nil)
  end

  # The real :oidc plugin: the HS* rule of boto-rb-oidc is what the warning shows.
  def test_an_hs_algorithm_warns_with_the_client_secret_reason
    provider = { issuer: "https://issuer.test", client_id: "app", client_secret: "s" * 32,
                 redirect_uri: "https://app.test/login/corp/callback", algorithms: %w[HS256] }
    plugin = Boto::Plugins::Oidc.new(env_name: "test", providers: { corp: provider }, log: StringIO.new)
    reason = "an HS* id_token can be forged by anyone who holds the client_secret"

    assert_equal ["painel: oidc corp: algorithms: #{reason}"], warnings_for(plugin)
  end

  private

  def warnings_for(plugin)
    Boto::CLI::Warnings::OidcOptions.new(project: PROJECT, plugin: plugin).warnings
  end
end
