# frozen_string_literal: true

require "test_helper"

class Boto::Web::UITest < Minitest::Test
  TESTKIT_UI = File.expand_path("../../support/kits/boto-ui-testkit/lib/boto/ui/testkit/ui.rb", __dir__)
  TESTKIT_ROOT = File.dirname(File.realpath(TESTKIT_UI))
  FakeSpec = Struct.new(:name, :full_gem_path)
  FakeDependency = Struct.new(:name, :groups)

  def setup
    Boto::Web::UI.reset!
  end

  def teardown
    Boto::Web::UI.reset!
  end

  def find_testkit(*) = [TESTKIT_UI]

  def test_load_finds_and_loads_the_kit
    kit = Boto::Web::UI.load(find_files: method(:find_testkit)).find { |k| k.name == :testkit }

    assert_equal "tk", kit.prefix
    assert_equal TESTKIT_ROOT, kit.root
  end

  def test_load_twice_does_not_duplicate_the_kit
    Boto::Web::UI.load(find_files: method(:find_testkit))
    kits = Boto::Web::UI.load(find_files: method(:find_testkit))

    assert_equal [:testkit], kits.map(&:name)
  end

  def test_load_skips_the_same_file_found_twice
    kits = Boto::Web::UI.load(find_files: ->(_pattern) { [TESTKIT_UI, TESTKIT_UI] })

    assert_equal 1, kits.size
  end

  def test_define_takes_the_folder_of_the_ui_file_as_root
    Boto::Web::UI.define :acme, path: "/gems/boto-ui-acme/lib/boto/ui/acme/ui.rb", specs: []

    assert_equal "/gems/boto-ui-acme/lib/boto/ui/acme", Boto::Web::UI.load(find_files: ->(_) { [] }).first.root
  end

  def test_define_finds_the_gem_that_holds_the_ui_file
    spec = FakeSpec.new("boto-ui-acme", "/gems/boto-ui-acme-1.0")
    Boto::Web::UI.define :acme, path: "/gems/boto-ui-acme-1.0/lib/boto/ui/acme/ui.rb", specs: [spec]

    assert_equal "boto-ui-acme", Boto::Web::UI.load(find_files: ->(_) { [] }).first.gem_name
  end

  def test_define_takes_the_nearest_gem_when_one_gem_folder_holds_another
    outer = FakeSpec.new("boto-rb-web", "/gems/boto-rb-web")
    inner = FakeSpec.new("boto-ui-testkit", "/gems/boto-rb-web/test/support/kits/boto-ui-testkit")
    Boto::Web::UI.define :testkit, path: "/gems/boto-rb-web/test/support/kits/boto-ui-testkit/lib/boto/ui/testkit/ui.rb",
                                   specs: [outer, inner]

    assert_equal "boto-ui-testkit", Boto::Web::UI.load(find_files: ->(_) { [] }).first.gem_name
  end

  def test_define_does_not_match_a_gem_whose_name_is_a_prefix_of_the_path
    spec = FakeSpec.new("boto-ui-acme", "/gems/boto-ui-acme")
    Boto::Web::UI.define :acme, path: "/gems/boto-ui-acme-extra/lib/boto/ui/acme/ui.rb", specs: [spec]

    assert_nil Boto::Web::UI.load(find_files: ->(_) { [] }).first.gem_name
  end

  def test_for_project_keeps_only_the_kits_of_the_group_gems
    Boto::Web::UI.define :acme, path: "/gems/boto-ui-acme/lib/boto/ui/acme/ui.rb",
                                specs: [FakeSpec.new("boto-ui-acme", "/gems/boto-ui-acme")]
    Boto::Web::UI.define :other, path: "/gems/boto-ui-other/lib/boto/ui/other/ui.rb",
                                 specs: [FakeSpec.new("boto-ui-other", "/gems/boto-ui-other")]
    kits = Boto::Web::UI.load(find_files: ->(_) { [] })
    dependencies = lambda {
      [FakeDependency.new("boto-ui-acme", [:boto_project_painel]),
       FakeDependency.new("boto-ui-other", [:boto_project_loja])]
    }

    selected = Boto::Web::UI.for_project(:boto_project_painel, kits:, dependencies:)

    assert_equal [:acme], selected.map(&:name)
  end

  def test_for_project_ignores_a_gem_in_no_group_of_the_project
    kits = [Boto::Web::UI::Kit.new(name: :acme, prefix: nil, root: "/x", gem_name: "boto-ui-acme")]
    dependencies = -> { [FakeDependency.new("boto-ui-acme", [:development])] }

    assert_empty Boto::Web::UI.for_project(:boto_project_painel, kits:, dependencies:)
  end

  def test_prefix_is_optional
    Boto::Web::UI.define :plain, path: "/gems/plain/lib/boto/ui/plain/ui.rb", specs: []

    assert_nil Boto::Web::UI.load(find_files: ->(_) { [] }).first.prefix
  end

  def test_the_boto_prefix_is_refused
    error = assert_raises(ArgumentError) do
      Boto::Web::UI.define :acme, prefix: "boto", path: "/gems/acme/lib/boto/ui/acme/ui.rb", specs: []
    end

    assert_includes error.message, "reserved"
  end

  def test_a_repeated_kit_name_is_refused
    Boto::Web::UI.define :acme, path: "/gems/one/lib/boto/ui/acme/ui.rb", specs: []

    error = assert_raises(Boto::Web::UI::DuplicateKitError) do
      Boto::Web::UI.define :acme, path: "/gems/two/lib/boto/ui/acme/ui.rb", specs: []
    end

    assert_includes error.message, "/gems/one"
  end

  def test_reset_forgets_the_kits_and_the_files
    Boto::Web::UI.load(find_files: method(:find_testkit))
    Boto::Web::UI.reset!

    assert_equal [:testkit], Boto::Web::UI.load(find_files: method(:find_testkit)).map(&:name)
  end
end
