# frozen_string_literal: true

require "test_helper"

class HttpNameTest < Minitest::Test
  HttpName = Boto::Telemetry::Instrumentation::HttpName
  UUID = "9f1c2a3e-4b5d-4e6f-8a7b-0c1d2e3f4a5b"

  def test_names_the_verb_host_port_path_and_status
    assert_equal "GET catalogo:3000/products/status 200",
                 HttpName.call(verb: "GET", authority: "catalogo:3000", path: "/products/status", status: 200)
  end

  def test_the_status_is_optional
    assert_equal "POST catalogo:3000/products",
                 HttpName.call(verb: "POST", authority: "catalogo:3000", path: "/products")
  end

  def test_numeric_segments_become_id
    assert_equal "GET catalogo:3000/products/:id/reviews/:id",
                 HttpName.call(verb: "GET", authority: "catalogo:3000", path: "/products/42/reviews/7")
  end

  def test_uuid_segments_become_id
    assert_equal "GET catalogo:3000/orders/:id",
                 HttpName.call(verb: "GET", authority: "catalogo:3000", path: "/orders/#{UUID}")
  end

  def test_words_that_only_contain_digits_are_kept
    assert_equal "GET catalogo:3000/v2/items", HttpName.call(verb: "GET", authority: "catalogo:3000", path: "/v2/items")
  end

  def test_the_query_stays_out_of_the_name
    assert_equal "GET catalogo:3000/search 200",
                 HttpName.call(verb: "GET", authority: "catalogo:3000", path: "/search?token=abc&q=1", status: 200)
  end

  def test_the_userinfo_stays_out_of_the_name
    assert_equal "GET catalogo:3000/products",
                 HttpName.call(verb: "GET", authority: "user:senha@catalogo:3000", path: "/products")
  end

  def test_an_empty_path_names_only_the_host
    assert_equal "GET catalogo:3000", HttpName.call(verb: "GET", authority: "catalogo:3000", path: nil)
  end

  def test_host_drops_the_userinfo_and_the_port
    assert_equal "catalogo", HttpName.host("user:senha@catalogo:3000")
    assert_equal "catalogo", HttpName.host("catalogo")
  end
end
