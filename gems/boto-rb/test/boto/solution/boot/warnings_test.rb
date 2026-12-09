# frozen_string_literal: true

require "test_helper"
require "stringio"

class BootWarningsTest < Minitest::Test
  def setup
    @output = StringIO.new
    @warnings = Boto::Boot::Warnings.new(@output)
  end

  def test_write_prints_every_message
    @warnings.write("one")
    @warnings.write("one")

    assert_equal "one\none\n", @output.string
  end

  def test_once_prints_a_key_only_the_first_time
    @warnings.once(:notice, "notice")
    @warnings.once(:notice, "notice again")

    assert_equal "notice\n", @output.string
  end

  def test_each_key_keeps_its_own_message
    @warnings.once([:api, :use], "use")
    @warnings.once([:api, :environment], "environment")

    assert_equal "use\nenvironment\n", @output.string
  end
end
