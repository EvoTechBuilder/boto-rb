# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Jobs::ArgumentsTest < Minitest::Test
  USAGE = "Usage: boto job"
  DAY_SECONDS = 86_400

  def test_list_without_a_project_word
    parsed = parse("list", [], status: "failed")

    assert_equal [nil, "failed", 20], [parsed.project, parsed.status, parsed.limit]
  end

  def test_list_takes_an_optional_project_word
    assert_equal "pedidos", parse("list", ["pedidos"]).project
  end

  def test_run_reads_the_job_the_project_and_the_params
    parsed = parse("run", %w[pedidos close_day day=2026-12-24 count=3])

    assert_equal ["pedidos", "close_day", { "day" => "2026-12-24", "count" => "3" }],
                 [parsed.project, parsed.job, parsed.params]
  end

  def test_run_keeps_a_value_with_an_equal_sign
    assert_equal({ "note" => "a=b" }, parse("run", ["close_day", "note=a=b"]).params)
  end

  def test_a_second_word_without_equal_sign_is_a_usage_error
    error = assert_raises(Boto::CLI::Error) { parse("run", %w[close_day pedidos extra]) }

    assert_equal USAGE, error.message
  end

  def test_a_repeated_param_is_an_error
    error = assert_raises(Boto::CLI::Error) { parse("run", %w[close_day day=1 day=2]) }

    assert_equal "day was given twice", error.message
  end

  def test_a_param_without_name_is_an_error
    error = assert_raises(Boto::CLI::Error) { parse("run", %w[close_day =1]) }

    assert_equal "params are written name=value", error.message
  end

  def test_status_and_retry_take_an_integer_id
    assert_equal 42, parse("status", %w[42]).id
    assert_equal 42, parse("retry", %w[pedidos 42]).id
    error = assert_raises(Boto::CLI::Error) { parse("status", %w[abc]) }
    assert_equal "the job id must be a whole number", error.message
  end

  def test_again_only_applies_to_run
    error = assert_raises(Boto::CLI::Error) { parse("list", [], again: true) }

    assert_equal "--again only applies to run", error.message
  end

  def test_limit_must_be_positive
    error = assert_raises(Boto::CLI::Error) { parse("list", [], limit: 0) }
    assert_equal "--limit must be a positive number", error.message
  end

  def test_prune_reads_days_and_hours
    assert_equal [90 * DAY_SECONDS, 12 * 3_600], [parse("prune", [], older_than: "90d").older_than,
                                                  parse("prune", [], older_than: "12h").older_than]
  end

  def test_prune_needs_older_than_in_days_or_hours
    assert_equal "prune needs --older-than, like --older-than 90d",
                 assert_raises(Boto::CLI::Error) { parse("prune", []) }.message
    assert_equal "--older-than takes days or hours, like 90d or 12h",
                 assert_raises(Boto::CLI::Error) { parse("prune", [], older_than: "2w") }.message
  end

  def test_a_subcommand_takes_no_params_but_run
    assert_equal "list takes no params", assert_raises(Boto::CLI::Error) { parse("list", ["day=1"]) }.message
  end

  private

  def parse(subcommand, words, options = {})
    Boto::CLI::Jobs::Arguments.new(subcommand, words, options, usage: USAGE).parse
  end
end
