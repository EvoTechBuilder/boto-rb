# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

class Boto::Web::UI::ComponentsLoaderTest < Minitest::Test
  def write_file(root, relative, content)
    FileUtils.mkdir_p(File.dirname(File.join(root, relative)))
    File.write(File.join(root, relative), content)
  end

  def test_mount_loads_the_components_under_the_kit_namespace
    Dir.mktmpdir do |root|
      write_file(root, "src/components/gadget.rb", <<~RUBY)
        class Boto::UI::Scratch::Components::Gadget < Boto::Component
          selector "gadget"
        end
      RUBY
      kit = Boto::Web::UI::Kit.new(name: :scratch, prefix: nil, root:, gem_name: nil)

      Boto::Web::UI::ComponentsLoader.new(kit).mount

      assert_equal "gadget", Boto::UI::Scratch::Components::Gadget.definition.selector
    end
  end

  def test_a_kit_without_a_components_folder_mounts_nothing
    Dir.mktmpdir do |root|
      kit = Boto::Web::UI::Kit.new(name: :bare, prefix: nil, root:, gem_name: nil)

      assert_nil Boto::Web::UI::ComponentsLoader.new(kit).mount
    end
  end
end
