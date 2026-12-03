# frozen_string_literal: true

# Shared by the Botofile tests: a valid solution source and the invalid-source assertion.
module BotofileHelpers
  VALID = <<~BOTO
    solution "shop"

    project "domain", template: :library
    project "orders", template: :webapi, refs: %w[domain]
  BOTO

  def assert_invalid(expected, source)
    error = assert_raises(Boto::Botofile::InvalidError) { Boto::Botofile.parse(source) }
    assert_equal expected, error.message
  end
end
