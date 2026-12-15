# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::Generators::BaseTest < Minitest::Test
  LOCALS = { name: "shop", ruby_version: "4.0.0", boto_version: "0.1.0", database: :postgres,
             database_gem: %(gem "pg", "~> 1.5") }.freeze

  def test_missing_folder_raises
    error = assert_raises(Boto::CLI::Error) { Boto::CLI::Generators::Base.new("does_not_exist") }
    assert_includes error.message, "does_not_exist"
  end

  def test_generates_solution_template
    Dir.mktmpdir do |target|
      files = solution_generator.generate(target, LOCALS)

      assert_includes files, ".gitignore"
      assert_includes files, ".ruby-version"
      assert_equal %w[.dockerignore .gitignore .rubocop.yml .ruby-version AGENTS.md Botofile Gemfile
                      bin/boto bin/console bin/dev bin/setup],
                   files.sort
      assert_equal "4.0.0", File.read(File.join(target, ".ruby-version")).strip
      assert_includes File.read(File.join(target, "Botofile")), %(solution "shop")
      assert_equal files.sort, files
    end
  end

  def test_files_in_bin_are_executable_and_the_others_are_not
    Dir.mktmpdir do |source|
      FileUtils.mkdir_p(File.join(source, "bin"))
      File.write(File.join(source, "bin", "boto"), "#!/usr/bin/env ruby\n")
      File.write(File.join(source, "Gemfile"), "source 'x'\n")
      Dir.mktmpdir do |target|
        Boto::CLI::Generators::Base.new(source).generate(target, {})

        assert_equal 0o755, File.stat(File.join(target, "bin", "boto")).mode & 0o777
        refute File.executable?(File.join(target, "Gemfile"))
      end
    end
  end

  def test_gemspec_packages_dotfile_templates
    spec = Gem::Specification.load(File.expand_path("../../../../boto-rb-cli.gemspec", __dir__))
    assert_includes spec.files, "templates/solution/.gitignore"
    assert_includes spec.files, "templates/webapi/src/models/.keep"
  end

  def test_leaves_no_erb_files_behind
    Dir.mktmpdir do |target|
      solution_generator.generate(target, LOCALS)
      generated = Dir.glob("**/*", File::FNM_DOTMATCH, base: target)
                     .select { |path| File.file?(File.join(target, path)) }

      refute(generated.any? { |path| path.end_with?(".erb") })
    end
  end

  def test_renders_erb_files_from_a_source_folder
    Dir.mktmpdir do |source|
      File.write(File.join(source, "config.rb.erb"), "ns = <%= namespace %>, refs = <%= refs.inspect %>")
      Dir.mktmpdir do |target|
        files = Boto::CLI::Generators::Base.new(source).generate(target, namespace: "Shop", refs: %w[dominio])

        assert_equal %w[config.rb], files
        assert_equal %(ns = Shop, refs = ["dominio"]), File.read(File.join(target, "config.rb"))
      end
    end
  end

  def test_renders_the_file_name_with_the_locals
    Dir.mktmpdir do |source|
      FileUtils.mkdir_p(File.join(source, "lib", "boto"))
      File.write(File.join(source, "lib", "boto", "<%= extension %>.rb.erb"), "# <%= extension %>\n")
      Dir.mktmpdir do |target|
        files = Boto::CLI::Generators::Base.new(source).generate(target, extension: "gateway")

        assert_equal %w[lib/boto/gateway.rb], files
        assert_equal "# gateway\n", File.read(File.join(target, "lib", "boto", "gateway.rb"))
      end
    end
  end

  def test_refuses_a_rendered_name_that_escapes_the_target
    Dir.mktmpdir do |root|
      source = File.join(root, "src")
      target = File.join(root, "out")
      Dir.mkdir(source)
      Dir.mkdir(target)
      File.write(File.join(source, "<%= path %>"), "x")
      generator = Boto::CLI::Generators::Base.new(source)
      ["../evil.rb", File.join(root, "absolute.rb")].each do |path|
        error = assert_raises(Boto::CLI::Error) { generator.generate(target, path: path) }
        assert_includes error.message, "escapes the project folder"
      end
      refute File.exist?(File.join(root, "evil.rb"))
      refute File.exist?(File.join(root, "absolute.rb"))
    end
  end

  def test_inside_accepts_paths_under_the_folder_only
    assert Boto::CLI::Generators::Base.inside?("/a/b/apps/x/file.rb", "/a/b/apps/x")
    refute Boto::CLI::Generators::Base.inside?("/a/b/apps/x/../../evil.rb", "/a/b/apps/x")
    refute Boto::CLI::Generators::Base.inside?("/a/b/apps/xy/file.rb", "/a/b/apps/x")
  end

  private

  def solution_generator
    Boto::CLI::Generators::Base.new(Boto::CLI::Generators::Base.official_dir("solution"))
  end
end
