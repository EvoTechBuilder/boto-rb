# frozen_string_literal: true

require "test_helper"

module Boto
  class EndpointCookiesDslTest < Minitest::Test
    def test_declarations_default_to_frozen_empty_collections
      klass = Class.new(Boto::Endpoint)

      assert_equal [], klass.read_cookies
      assert_predicate klass.read_cookies, :frozen?
      assert_equal({}, klass.written_cookies)
      assert_predicate klass.written_cookies, :frozen?
      refute_predicate klass, :cookies?
    end

    def test_cookie_names_are_frozen_strings_for_symbols_and_strings
      klass = Class.new(Boto::Endpoint) { cookie :refresh_token, "theme" }

      assert_equal ["refresh_token", "theme"], klass.read_cookies
      assert klass.read_cookies.all?(&:frozen?)
      assert_predicate klass, :cookies?
    end

    def test_sets_cookie_keeps_its_options_frozen_and_keyed_by_name
      klass = Class.new(Boto::Endpoint) { sets_cookie "refresh_token", path: "/auth", same_site: :strict }

      assert_equal({ "refresh_token" => { path: "/auth", same_site: :strict } }, klass.written_cookies)
      assert_predicate klass.written_cookies["refresh_token"], :frozen?
      assert_predicate klass, :cookies?
    end

    def test_same_site_accepts_strict_lax_and_none_with_secure
      assert_equal({ "a" => { same_site: :strict } }, sets_cookie_only(:a, same_site: :strict))
      assert_equal({ "a" => { same_site: :lax } }, sets_cookie_only(:a, same_site: :lax))
      assert_equal({ "a" => { same_site: :none, secure: true } }, sets_cookie_only(:a, same_site: :none, secure: true))
    end

    def test_same_site_refuses_other_values
      error = assert_raises(ArgumentError) { sets_cookie_only(:a, same_site: :bogus) }

      assert_match(/same_site must be/, error.message)
    end

    def test_same_site_none_requires_secure_true
      assert_raises(ArgumentError) { sets_cookie_only(:a, same_site: :none) }
      assert_raises(ArgumentError) { sets_cookie_only(:a, same_site: :none, secure: false) }
    end

    def test_unknown_option_is_refused
      error = assert_raises(ArgumentError) { sets_cookie_only(:a, expires: 60) }

      assert_match(/unknown cookie option: expires/, error.message)
    end

    def test_duplicate_read_or_write_is_refused
      assert_raises(ArgumentError) { Class.new(Boto::Endpoint) { cookie :a, :a } }
      assert_raises(ArgumentError) do
        Class.new(Boto::Endpoint) do
          sets_cookie :a
          sets_cookie "a"
        end
      end
    end

    def test_reading_and_writing_the_same_name_is_allowed
      klass = Class.new(Boto::Endpoint) do
        cookie :refresh_token
        sets_cookie :refresh_token, path: "/auth"
      end

      assert_equal ["refresh_token"], klass.read_cookies
      assert_equal ["refresh_token"], klass.written_cookies.keys
    end

    def test_names_must_be_symbols_or_strings_and_not_empty
      assert_raises(ArgumentError) { Class.new(Boto::Endpoint) { cookie 1 } }
      assert_raises(ArgumentError) { Class.new(Boto::Endpoint) { cookie } }
    end

    private

    def sets_cookie_only(name, **options)
      Class.new(Boto::Endpoint) { sets_cookie name, **options }.written_cookies
    end
  end
end
