# frozen_string_literal: true

require "test_helper"
require "support/templates/module_stores_sidebar"

class ModuleStoresTest < Minitest::Test
  def test_the_module_exports_the_browser_stores_with_their_keys
    source = Boto::Web::Compiler::ModuleWriter.new(ModuleStoresSidebar).source
    stores = JSON.parse(source[/export const stores = (.*);\n/, 1])

    assert_equal({ "open" => { "store" => "local", "key" => "boto:ModuleStoresSidebar:open" },
                   "filter" => { "store" => "session", "key" => "boto:ModuleStoresSidebar:filter" },
                   "theme" => { "store" => "cookie", "key" => "boto_module_stores_sidebar_theme" } }, stores)
  end
end
