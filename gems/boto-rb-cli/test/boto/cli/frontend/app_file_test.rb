# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::Frontend::AppFileTest < Minitest::Test
  SPA = Struct.new(:template, :path)

  def test_spa_with_plugins_file_is_an_app
    Dir.mktmpdir do |root|
      write(root, "apps/painel/config/plugins.rb", "")

      assert Boto::CLI::Frontend::AppFile.with_app?(SPA.new(:spa, "apps/painel"), root: root)
    end
  end

  def test_spa_without_plugins_file_is_static
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "apps/painel"))

      refute Boto::CLI::Frontend::AppFile.with_app?(SPA.new(:spa, "apps/painel"), root: root)
    end
  end

  def test_http_project_with_plugins_file_is_not_a_frontend_app
    Dir.mktmpdir do |root|
      write(root, "apps/pedidos/config/plugins.rb", "")

      refute Boto::CLI::Frontend::AppFile.with_app?(SPA.new(:webapi, "apps/pedidos"), root: root)
    end
  end

  private

  def write(root, relative_path, content)
    path = File.join(root, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end
end
