# frozen_string_literal: true

require "test_helper"

module Boto
  module OAuth2
    class ProfileTest < Minitest::Test
      REDIRECT_URI = "https://painel.example.com/callback"

      # The recipe from the proposal, as a project would copy it.
      class GithubProfile < Profile
        issuer "https://github.com"
        hosts "api.github.com"

        def call(token)
          user = get("https://api.github.com/user", token)
          email = get("https://api.github.com/user/emails", token).find { it["primary"] && it["verified"] }
          { subject: user["id"].to_s, name: user["name"] || user["login"],
            email: email&.fetch("email"), email_verified: !email.nil?, claims: user }
        end
      end

      def test_missing_subject_raises
        error = assert_raises(LoginError) { profile_returning(name: "Ana").identify("t") }

        assert_equal "profile returned no subject", error.message
      end

      def test_blank_subject_raises
        assert_raises(LoginError) { profile_returning(subject: " ").identify("t") }
      end

      def test_string_keyed_subject_is_not_taken
        assert_raises(LoginError) { profile_returning("subject" => "42").identify("t") }
      end

      def test_integer_subject_becomes_a_string
        assert_equal "42", profile_returning(subject: 42).identify("t")[:subject]
      end

      def test_call_must_return_a_hash
        assert_raises(LoginError) { profile_returning("42").identify("t") }
      end

      def test_identify_keeps_the_claims
        identity = profile_returning(subject: "7", name: "Ana").identify("t")

        assert_equal({ subject: "7", name: "Ana" }, identity)
      end

      def test_call_is_left_to_the_subclass
        assert_raises(NotImplementedError) { Profile.new(http: nil).identify("t") }
      end

      def test_get_outside_the_declared_hosts_is_refused
        http = HttpClient.new(hosts: ["api.github.com"], env_name: "production",
                              client_factory: ->(_uri) { flunk "must not connect" })

        assert_raises(HostNotAllowed) { GithubProfile.new(http:).get("https://evil.example/user", "t") }
      end

      def test_error_status_raises_without_the_body
        fake = github_fake
        error = assert_raises(LoginError) { GithubProfile.new(http: fake.transport).get("https://api.github.com/missing", "t") }

        assert_equal "profile request failed (status 404)", error.message
      end

      def test_bad_token_raises
        fake = github_fake
        assert_raises(LoginError) { GithubProfile.new(http: fake.transport).identify("not-issued") }
      end

      def test_github_recipe_identifies_the_user_through_the_fake_api
        fake = github_fake
        identity = GithubProfile.new(http: fake.transport).identify(fake.issue_access_token)

        assert_equal "583231", identity[:subject]
        assert_equal "octocat", identity[:name]
        assert_equal "ana@example.com", identity[:email]
        assert identity[:email_verified]
      end

      def test_issuer_and_hosts_are_declared_on_the_class
        assert_equal "https://github.com", GithubProfile.issuer
        assert_equal ["api.github.com"], GithubProfile.hosts
        assert_predicate GithubProfile.hosts, :frozen?
      end

      private

      def profile_returning(claims)
        Class.new(Profile) do
          hosts "api.example.com"
          define_method(:call) { |_token| claims }
        end.new(http: nil)
      end

      def github_fake
        fake = Testing::FakeServer.new(client_id: "painel", client_secret: "secret", redirect_uri: REDIRECT_URI)
        fake.serve_api("/user", { "id" => 583_231, "login" => "octocat", "name" => nil })
        fake.serve_api("/user/emails", [{ "email" => "ana@example.com", "primary" => true, "verified" => true }])
        fake
      end
    end
  end
end
