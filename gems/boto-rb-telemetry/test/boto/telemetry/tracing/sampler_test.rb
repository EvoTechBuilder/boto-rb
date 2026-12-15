# frozen_string_literal: true

require "test_helper"

class SamplerTest < Minitest::Test
  Sampler = Boto::Telemetry::Tracing::Sampler

  # Returns a fixed value from rand, so a test controls whether the sample draw hits.
  class FixedRandom
    def initialize(value)
      @value = value
    end

    def rand
      @value
    end
  end

  def test_all_keeps_every_request_with_reason_all
    sampler = build(sample: 0, all: true)

    assert_equal "all", sampler.keep?(status: 200, duration: 0.01, error: false, sampled: false)
    assert_predicate sampler, :start_trace?
  end

  def test_error_flag_keeps_with_reason_error
    assert_equal "error", build(sample: 0).keep?(status: 200, duration: 0.01, error: true, sampled: false)
  end

  def test_server_error_status_keeps_with_reason_error
    assert_equal "error", build(sample: 0).keep?(status: 503, duration: 0.01, error: false, sampled: false)
  end

  def test_client_error_status_is_not_an_error
    assert_nil build(sample: 0).keep?(status: 404, duration: 0.01, error: false, sampled: false)
  end

  def test_duration_at_the_slow_threshold_keeps_with_reason_slow
    sampler = build(sample: 0, slow: 0.5)

    assert_equal "slow", sampler.keep?(status: 200, duration: 0.5, error: false, sampled: false)
    assert_nil sampler.keep?(status: 200, duration: 0.49, error: false, sampled: false)
  end

  def test_request_sampled_at_the_start_is_kept_with_reason_sample
    sampler = build(sample: 0.25, random: FixedRandom.new(0.1))
    sampled = sampler.start_trace?

    assert sampled
    assert_equal "sample", sampler.keep?(status: 200, duration: 0.01, error: false, sampled: sampled)
  end

  def test_request_not_sampled_at_the_start_is_dropped
    sampler = build(sample: 0.25, random: FixedRandom.new(0.25))
    sampled = sampler.start_trace?

    refute sampled
    assert_nil sampler.keep?(status: 200, duration: 0.01, error: false, sampled: sampled)
  end

  # keep? never draws again: a request is sampled with the probability sample, not sample squared.
  def test_keep_uses_the_start_draw_and_does_not_draw_again
    random = Object.new
    def random.rand = raise("keep? must not draw")
    sampler = build(sample: 0.5, random: random)

    assert_equal "sample", sampler.keep?(status: 200, duration: 0.01, error: false, sampled: true)
  end

  def test_error_wins_over_slow_and_sample
    sampler = build(sample: 1, slow: 0.1)

    assert_equal "error", sampler.keep?(status: 500, duration: 5, error: true, sampled: false)
  end

  def test_start_trace_follows_the_sample_draw
    assert_predicate build(sample: 0.5, random: FixedRandom.new(0.4)), :start_trace?
    refute_predicate build(sample: 0.5, random: FixedRandom.new(0.6)), :start_trace?
  end

  def test_sample_zero_never_starts_a_trace_and_one_always_does
    refute_predicate build(sample: 0), :start_trace?
    assert_predicate build(sample: 1), :start_trace?
  end

  def test_sample_outside_zero_to_one_is_rejected
    assert_raises(ArgumentError) { build(sample: -0.1) }
    assert_raises(ArgumentError) { build(sample: 1.1) }
    assert_raises(ArgumentError) { build(sample: "0.5") }
  end

  def test_slow_must_be_positive
    assert_raises(ArgumentError) { build(slow: 0) }
    assert_raises(ArgumentError) { build(slow: -1) }
    assert_raises(ArgumentError) { build(slow: nil) }
  end

  def test_a_sampled_parent_starts_the_trace_without_drawing
    random = Object.new
    def random.rand = raise("a sampled parent must not draw")
    sampler = build(sample: 0, random:)

    assert sampler.start_trace?(parent_sampled: true)
  end

  def test_an_unsampled_parent_follows_the_local_draw
    refute build(sample: 0).start_trace?(parent_sampled: false)
  end

  def test_a_sampled_parent_keeps_the_trace_with_reason_parent
    sampler = build(sample: 0)

    assert_equal "parent", sampler.keep?(status: 200, duration: 0.01, error: false, sampled: true,
                                         parent_sampled: true)
  end

  def test_error_and_slow_win_over_parent
    sampler = build(sample: 0, slow: 0.1)

    assert_equal "error", sampler.keep?(status: 500, duration: 0.01, error: false, sampled: true, parent_sampled: true)
    assert_equal "slow", sampler.keep?(status: 200, duration: 1, error: false, sampled: true, parent_sampled: true)
  end

  def test_parent_wins_over_sample_when_both_apply
    assert_equal "parent", build(sample: 1).keep?(status: 200, duration: 0.01, error: false, sampled: true,
                                                  parent_sampled: true)
  end

  private

  def build(sample: 0.1, slow: 1.0, all: false, random: FixedRandom.new(0.0))
    Sampler.new(sample:, slow:, all:, random:)
  end
end
