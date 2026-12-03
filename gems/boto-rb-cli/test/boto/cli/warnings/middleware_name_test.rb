# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::Warnings::MiddlewareNameTest < Minitest::Test
  PROJECT = "pedidos"
  OLD_NAME_MESSAGE = "pedidos: middlewares/request_id.rb:1 defines Pedidos::RequestId; " \
                     "rename it to Pedidos::Middlewares::RequestId (0.29)"
  NESTED_OLD_NAME_MESSAGE = "pedidos: middlewares/request_id.rb:2 defines Pedidos::RequestId; " \
                            "rename it to Pedidos::Middlewares::RequestId (0.29)"
  DECLARED_OLD_NAME_MESSAGE = "pedidos: infra/http/request_id.rb:1 defines Pedidos::RequestId; " \
                              "rename it to Pedidos::Middlewares::RequestId (0.29)"

  def test_old_name_is_pointed_out_with_file_and_line
    files = { "middlewares/request_id.rb" => "class Pedidos::RequestId; end\n" }

    assert_equal [OLD_NAME_MESSAGE], warnings_for(files)
  end

  def test_old_name_nested_in_the_namespace_module_is_pointed_out_with_its_line
    files = { "middlewares/request_id.rb" => "module Pedidos\n  class RequestId; end\nend\n" }

    assert_equal [NESTED_OLD_NAME_MESSAGE], warnings_for(files)
  end

  def test_new_name_is_not_pointed_out
    files = { "middlewares/request_id.rb" => "class Pedidos::Middlewares::RequestId; end\n" }

    assert_empty warnings_for(files)
  end

  def test_new_name_nested_in_the_namespace_module_is_not_pointed_out
    files = { "middlewares/request_id.rb" => "module Pedidos\n  module Middlewares\n    class RequestId; end\n  end\nend\n" }

    assert_empty warnings_for(files)
  end

  def test_project_without_a_middlewares_folder_does_not_warn
    files = { "endpoints/users.rb" => "class Pedidos::RequestId; end\n" }

    assert_empty warnings_for(files)
  end

  def test_declared_middlewares_folder_is_checked
    files = { "infra/http/request_id.rb" => "class Pedidos::RequestId; end\n" }

    assert_equal [DECLARED_OLD_NAME_MESSAGE], warnings_for(files, paths: { middlewares: "infra/http" })
  end

  private

  def warnings_for(files, paths: {})
    Dir.mktmpdir do |dir|
      files.each { |relative, body| write_file(dir, relative, body) }
      project = Boto::Project.new(name: PROJECT, template: :webapi, refs: [], line: 1, paths: paths)
      layout = Boto::ProjectLayout.new(project, dir: dir)

      Boto::CLI::Warnings::MiddlewareName.new(project: project, layout: layout).warnings
    end
  end

  def write_file(dir, relative, body)
    path = File.join(dir, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, body)
  end
end
