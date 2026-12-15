# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::Deployment::GemBundleTest < Minitest::Test
  BOTOFILE = <<~BOTOFILE
    solution "loja"
    project "dominio", template: :library
    project "pedidos", template: :webapi, refs: %w[dominio]
    project "clientes", template: :webapi
  BOTOFILE
  PEDIDOS_GEMFILE = <<~RUBY
    gem "vendored", path: "../../vendor/vendored"
  RUBY
  OUTSIDE_GEMFILE = <<~RUBY
    gem "outside", path: "../../../outside"
  RUBY

  def test_copies_only_the_closure_of_the_project
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)

      result = copy(root, out, "pedidos")

      assert_equal({ projects: %w[dominio pedidos], skipped: %w[clientes] }, result)
      assert_path_exists File.join(out, "apps/pedidos/src/endpoints/order.rb")
      assert_path_exists File.join(out, "libs/dominio/src/endpoints/customer.rb")
      refute_path_exists File.join(out, "apps/clientes")
    end
  end

  def test_leaves_out_tests_env_files_and_runtime_folders
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)
      %w[apps/pedidos/test/order_test.rb apps/pedidos/.env apps/pedidos/.env.example
         apps/pedidos/config/.env.production apps/pedidos/tmp/cache apps/pedidos/log/dev.log
         apps/pedidos/node_modules/vite/index.js apps/pedidos/dist/index.html
         apps/pedidos/db/development.sqlite3 apps/pedidos/db/test.sqlite3-wal].each do |file|
        write(root, file, "x")
      end

      copy(root, out, "pedidos")

      assert_path_exists File.join(out, "apps/pedidos/config/app.rb")
      %w[test/order_test.rb .env .env.example config/.env.production tmp/cache log/dev.log node_modules/vite/index.js
         dist/index.html db/development.sqlite3 db/test.sqlite3-wal].each do |file|
        refute_path_exists File.join(out, "apps/pedidos", file)
      end
    end
  end

  def test_keeps_the_encrypted_credentials_and_leaves_out_the_master_key
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)
      write(root, "apps/pedidos/config/master.key", "secret")
      write(root, "apps/pedidos/config/credentials.yml.enc", "encrypted")

      copy(root, out, "pedidos")

      assert_path_exists File.join(out, "apps/pedidos/config/credentials.yml.enc")
      refute_path_exists File.join(out, "apps/pedidos/config/master.key")
    end
  end

  def test_copies_root_files
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)

      copy(root, out, "pedidos")

      %w[Gemfile Gemfile.projects Gemfile.lock .ruby-version config/credentials/x.yml.enc].each do |file|
        assert_path_exists File.join(out, file)
      end
    end
  end

  def test_writes_botofile_with_only_the_closure
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)

      copy(root, out, "pedidos")

      expected = <<~BOTOFILE
        solution "loja"
        project "dominio", template: :library
        project "pedidos", template: :webapi, refs: %w[dominio]
      BOTOFILE
      assert_equal expected, File.read(File.join(out, "Botofile"))
    end
  end

  def test_gateway_ships_alone_without_the_services_it_routes
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)
      write(root, "Botofile", BOTOFILE + %(project "borda", template: :gateway, refs: %w[pedidos clientes] # dev\n))
      write(root, "apps/borda/config/plugins.rb", "x")

      result = copy(root, out, "borda")

      assert_equal %w[borda], result[:projects]
      refute_path_exists File.join(out, "apps/pedidos")
      assert_equal %(solution "loja"\nproject "borda", template: :gateway # dev\n),
                   File.read(File.join(out, "Botofile"))
    end
  end

  def test_frontend_ships_alone_without_the_refs_it_consumes
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)
      write(root, "Botofile", BOTOFILE + %(project "painel", template: :spa, refs: %w[pedidos] # front\n))
      write(root, "apps/painel/src/main.tsx", "x")

      result = copy(root, out, "painel")

      assert_equal %w[painel], result[:projects]
      refute_path_exists File.join(out, "apps/pedidos")
      assert_path_exists File.join(out, "apps/painel/src/main.tsx")
      assert_equal %(solution "loja"\nproject "painel", template: :spa # front\n), File.read(File.join(out, "Botofile"))
    end
  end

  def test_copies_gem_folder_declared_with_path_inside_the_solution
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root, pedidos_gemfile: PEDIDOS_GEMFILE)
      write(root, "vendor/vendored/lib/vendored.rb", "module Vendored; end\n")

      copy(root, out, "pedidos")

      assert_path_exists File.join(out, "vendor/vendored/lib/vendored.rb")
    end
  end

  def test_gem_path_outside_the_solution_raises
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root, pedidos_gemfile: OUTSIDE_GEMFILE)

      error = assert_raises(Boto::CLI::Error) { copy(root, out, "pedidos") }
      assert_equal %(gem "outside" in apps/pedidos/Gemfile uses path "../outside", ) +
                   "outside the solution; it cannot go into the image", error.message
    end
  end

  def test_ships_the_storage_config_but_not_the_disk_roots
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)
      write(root, "apps/pedidos/config/storage.yml", "local:\n  service: Disk\n  root: uploads\n")
      write(root, "apps/pedidos/uploads/photo.png", "x")
      write(root, "apps/pedidos/storage/old.png", "x")

      copy(root, out, "pedidos")

      assert_path_exists File.join(out, "apps/pedidos/config/storage.yml")
      refute_path_exists File.join(out, "apps/pedidos/uploads/photo.png")
      refute_path_exists File.join(out, "apps/pedidos/storage/old.png")
    end
  end

  def test_a_storage_yml_without_disk_keeps_the_other_folders
    Dir.mktmpdir do |base|
      root, out = paths(base)
      write_solution(root)
      write(root, "apps/pedidos/config/storage.yml", "amazon:\n  service: S3\n  bucket: shop\n")
      write(root, "apps/pedidos/uploads/photo.png", "x")

      copy(root, out, "pedidos")

      assert_path_exists File.join(out, "apps/pedidos/uploads/photo.png")
    end
  end

  private

  def paths(base)
    [File.join(base, "loja"), File.join(base, "deploy")]
  end

  def write_solution(root, pedidos_gemfile: nil)
    write(root, "Botofile", BOTOFILE)
    write(root, "libs/dominio/src/endpoints/customer.rb", "class Dominio::Customer; end\n")
    write(root, "libs/dominio/test/customer_test.rb", "x")
    write(root, "apps/pedidos/src/endpoints/order.rb", "class Pedidos::Order; end\n")
    write(root, "apps/pedidos/config/app.rb", "Boto.configure {}\n")
    write(root, "apps/pedidos/Gemfile", pedidos_gemfile) if pedidos_gemfile
    write(root, "apps/clientes/src/endpoints/client.rb", "class Clientes::Client; end\n")
    %w[Gemfile Gemfile.projects Gemfile.lock .ruby-version].each { write(root, it, "x") }
    write(root, "config/credentials/x.yml.enc", "x")
  end

  def write(root, relative_path, content)
    path = File.join(root, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end

  def copy(root, out, project_name)
    solution = Boto::Botofile.load(File.join(root, "Botofile"))
    Boto::CLI::Deployment::GemBundle.new(root: root, solution: solution, project_name: project_name, out: out).copy
  end
end
