# frozen_string_literal: true

require "test_helper"
require "support/fake_template_gem"
require "support/botofile_helpers"

class Boto::BotofileReferencesTest < Minitest::Test
  include BotofileHelpers

  def test_unknown_reference_reports_line_of_referencing_project
    assert_invalid %(Botofile:3: unknown reference "x"), <<~BOTO
      solution "shop"
      project "domain", template: :library
      project "orders", template: :webapi, refs: %w[x]
    BOTO
  end

  def test_self_reference_reports_line
    assert_invalid %(Botofile:2: project "domain" references itself), <<~BOTO
      solution "shop"
      project "domain", template: :library, refs: %w[domain]
    BOTO
  end

  def test_duplicate_reference_reports_line
    assert_invalid %(Botofile:3: duplicate reference "domain"), <<~BOTO
      solution "shop"
      project "domain", template: :library
      project "orders", template: :webapi, refs: %w[domain domain]
    BOTO
  end

  def test_frontend_can_reference_http_project
    solution = Boto::Botofile.parse(<<~BOTO)
      solution "shop"
      project "orders", template: :webapi
      project "painel", template: :spa, refs: %w[orders]
    BOTO

    assert_equal %w[orders], solution.project("painel").refs
  end

  def test_frontend_cannot_reference_library_and_reports_line
    assert_invalid %(Botofile:3: spa "painel" can only reference HTTP projects, "domain" is library), <<~BOTO
      solution "shop"
      project "domain", template: :library
      project "painel", template: :spa, refs: %w[domain]
    BOTO
  end

  def test_frontend_cannot_reference_gateway_that_mounts_refs
    gem = FakeTemplateGem.new
    gem.write("proxy", %(Boto::Template.define(:proxy) { |t| t.folder "apps"; t.http true; t.mounts_refs true }\n))
    gem.activate

    assert_invalid %(Botofile:4: spa "painel" cannot reference the gateway "gateway": reference its services), <<~BOTO
      solution "shop"
      project "orders", template: :webapi
      project "gateway", template: :proxy, refs: %w[orders]
      project "painel", template: :spa, refs: %w[gateway]
    BOTO
  ensure
    gem&.cleanup
  end

  def test_frontend_reference_declared_after_frontend_is_checked
    assert_invalid %(Botofile:2: spa "painel" can only reference HTTP projects, "domain" is library), <<~BOTO
      solution "shop"
      project "painel", template: :spa, refs: %w[domain]
      project "domain", template: :library
    BOTO
  end

  def test_cycle_is_reported_without_line
    assert_invalid "Botofile: cycle detected: a -> b -> a", <<~BOTO
      solution "shop"
      project "a", template: :library, refs: %w[b]
      project "b", template: :library, refs: %w[a]
    BOTO
  end
end
