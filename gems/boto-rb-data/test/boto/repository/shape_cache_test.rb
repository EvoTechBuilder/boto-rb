# frozen_string_literal: true

require "test_helper"

class ShapeCacheTest < Minitest::Test
  def test_a_shape_is_compiled_once_and_then_served_from_the_cache
    cache = Boto::Repository::ShapeCache.new(size: 2)
    compiles = 0
    2.times { cache.fetch(%i[name]) { compiles += 1 } }

    assert_equal 1, compiles
    assert_equal 1, cache.size
  end

  def test_a_shape_past_the_size_is_compiled_on_each_call_and_not_kept
    cache = Boto::Repository::ShapeCache.new(size: 1)
    cache.fetch(%i[name]) { :kept }
    compiles = 0
    2.times { cache.fetch(%i[price]) { compiles += 1 } }

    assert_equal 2, compiles
    assert_equal 1, cache.size
    assert_equal :kept, cache.fetch(%i[name]) { flunk "a kept shape is not compiled again" }
  end

  def test_the_default_size_is_64
    assert_equal 64, Boto::Repository::ShapeCache::SIZE
  end
end
