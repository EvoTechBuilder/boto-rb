# frozen_string_literal: true

require "test_helper"
require "support/web_warnings_helpers"

class Boto::CLI::Warnings::SecretStateTest < Minitest::Test
  include WebWarningsHelpers

  def test_a_state_named_like_a_secret_is_pointed_out_with_its_file_and_line
    login = "class Login < Boto::View\n  state :password, String\n  state :name, String\nend\n"
    warnings = warnings_for("views/login.rb" => login)

    assert_equal 1, warnings.size
    assert_includes warnings.first, "painel: views/login.rb:2 declares the state :password, which looks like a secret"
  end

  def test_a_secret_state_in_a_component_is_pointed_out_too
    warnings = warnings_for("components/key.rb" => "class Key < Boto::Component\n  state :api_key, String\nend\n")

    assert_equal 1, warnings.size
    assert_includes warnings.first, "declares the state :api_key"
  end

  def test_states_named_with_a_token_are_pointed_out
    %i[access_token refresh_token id_token].each do |name|
      warnings = warnings_for("components/auth.rb" => "class Auth < Boto::Component\n  state :#{name}, String\nend\n")

      assert_equal 1, warnings.size, "expected #{name} to be pointed out"
      assert_includes warnings.first, "declares the state :#{name}"
    end
  end

  def test_an_ordinary_state_is_not_pointed_out
    assert_empty warnings_for("components/cart.rb" => "class Cart < Boto::Component\n  state :count, Integer\nend\n")
  end

  def test_a_state_read_from_a_call_with_another_receiver_is_not_pointed_out
    assert_empty warnings_for("components/cart.rb" => "class Cart\n  store.state :password\nend\n")
  end

  private

  def warnings_for(files)
    with_web_project(files) do |layout, dir|
      source = Boto::CLI::Warnings::ViewSource.new(layout, dir: dir)
      Boto::CLI::Warnings::SecretState.new(project: PROJECT, source: source).warnings
    end
  end
end
