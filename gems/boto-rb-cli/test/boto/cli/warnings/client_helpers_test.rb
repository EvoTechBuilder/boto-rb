# frozen_string_literal: true

require "test_helper"
require "boto/web"

class Boto::CLI::Warnings::ClientHelpersTest < Minitest::Test
  # Helper modules as a project declares them: client def is the browser part of a helper.
  module SameHelper
    extend Boto::Helper

    client def same(value) = value
  end

  module ServerOnlyHelper
    extend Boto::Helper

    client def label(value) = WebWarningsClientShipping.quote(value)
  end

  def test_a_client_helper_within_the_subset_is_not_pointed_out
    assert_empty warnings_for([SameHelper])
  end

  def test_a_client_helper_outside_the_subset_is_pointed_out_with_its_error
    warnings = warnings_for([ServerOnlyHelper])

    assert_equal 1, warnings.size
    assert_includes warnings.first, "painel: "
    assert_includes warnings.first, "ServerOnlyHelper#label runs on the server"
  end

  private

  def warnings_for(modules)
    Boto::CLI::Warnings::ClientHelpers.new(project: "painel", modules: modules).warnings
  end
end
