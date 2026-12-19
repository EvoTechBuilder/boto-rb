# frozen_string_literal: true

require "test_helper"

module Boto
  module OAuth2
    class SessionLoginTest < Minitest::Test
      def test_sign_in_replaces_the_previous_session
        session = { "cart" => ["book"], "csrf" => "token" }

        login.sign_in(session, provider: :github, issuer: "https://github.com", subject: "42")

        refute session.key?("cart")
        refute session.key?("csrf")
        assert_equal "42", login.current(session)["subject"]
      end

      def test_sign_in_keeps_the_session_when_rotation_is_off
        session = { "cart" => ["book"] }
        login(rotate_session: false).sign_in(session, provider: :github, issuer: "https://github.com", subject: "42")

        assert_equal ["book"], session["cart"]
        assert_equal "42", login(rotate_session: false).current(session)["subject"]
      end

      def test_sign_in_stores_extra_data_with_string_keys
        session = {}

        login.sign_in(session, provider: :google, issuer: "https://accounts.google.com", subject: "7",
                               email: "a@b.com", roles: ["admin"], meta: { level: 2, ok: true, note: nil })

        expected = {
          "provider" => "google", "issuer" => "https://accounts.google.com", "subject" => "7",
          "email" => "a@b.com", "roles" => ["admin"], "meta" => { "level" => 2, "ok" => true, "note" => nil }
        }
        assert_equal expected, login.current(session)
      end

      def test_current_returns_nil_without_a_login
        assert_nil login.current({})
      end

      def test_sign_in_refuses_values_that_are_not_json_and_keeps_the_session
        session = { "cart" => ["book"] }

        error = assert_raises(ArgumentError) do
          login.sign_in(session, provider: :github, issuer: "https://github.com", subject: "42", at: Time.at(0).utc)
        end

        refute_includes error.message, "1970"
        assert_equal ["book"], session["cart"]
      end

      def test_sign_in_refuses_objects_non_finite_floats_and_bad_keys
        assert_raises(ArgumentError) { sign_in(score: Object.new) }
        assert_raises(ArgumentError) { sign_in(score: Float::NAN) }
        assert_raises(ArgumentError) { sign_in(meta: { 1 => "x" }) }
      end

      def test_sign_out_clears_the_whole_session
        session = { "cart" => ["book"], "boto.oidc" => { "subject" => "42" } }

        login.sign_out(session)

        assert_empty session
      end

      def test_sign_out_returns_a_local_return_to
        assert_equal "/painel?tab=1", login.sign_out({}, return_to: "/painel?tab=1")
        assert_equal "/", login.sign_out({}, return_to: "/")
      end

      def test_sign_out_refuses_return_to_outside_the_site
        ["https://evil.com", "//evil.com", "/\\evil.com", "painel", "", "/ok\r\nSet-Cookie: x=1", 42].each do |path|
          assert_nil login.sign_out({}, return_to: path), path.inspect
        end
        assert_nil login.sign_out({})
      end

      private

      def login(**)
        SessionLogin.new(**)
      end

      def sign_in(**)
        login.sign_in({}, provider: :github, issuer: "https://github.com", subject: "42", **)
      end
    end
  end
end
