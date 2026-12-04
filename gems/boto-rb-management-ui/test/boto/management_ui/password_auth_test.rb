# frozen_string_literal: true

require "test_helper"
require "boto/security"

module Boto
  module ManagementUi
    class PasswordAuthTest < Minitest::Test
      # The smallest cost Password accepts: keeps the tests fast, the production costs are the defaults.
      FAST_COST = { n: 2, r: 1, p: 1 }.freeze
      HASH = Boto::Security::Password.hash("segredo", cost: FAST_COST)

      def test_right_password_returns_the_principal
        assert_equal({ user: "ana" }, auth.call(header("ana", "segredo")))
      end

      def test_wrong_password_returns_nil
        assert_nil auth.call(header("ana", "errada"))
      end

      def test_unknown_user_returns_nil
        assert_nil auth.call(header("bruno", "segredo"))
      end

      def test_missing_header_returns_nil
        assert_nil auth.call({})
      end

      private

      def auth
        PasswordAuth.new(users: { "ana" => HASH })
      end

      def header(user, password)
        { Authentication::AUTHORIZATION => "Basic #{["#{user}:#{password}"].pack("m0")}" }
      end
    end
  end
end
