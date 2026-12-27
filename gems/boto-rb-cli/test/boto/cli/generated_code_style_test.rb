# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "json"
require "open3"
require "stringio"
require "tmpdir"

# What the generators write is code the user keeps: it must pass RuboCop with the style boto new hands out.
class Boto::CLI::GeneratedCodeStyleTest < Minitest::Test
  SOLUTION = "loja"
  PLUGIN_GEM = "boto-rb-shop"
  # The repository bundle, the one the CLI tests run with: it holds RuboCop and the gems the style inherits.
  RUBOCOP_ENV = { "BUNDLE_GEMFILE" => Bundler.default_gemfile.to_s }.freeze
  MODEL_FIELDS = %w[name:string{120} description:text? price:decimal{10,2} stock:integer? popularity:bigint?
                    weight:float? active:boolean? released_on:date? published_at:time? metadata:json?
                    external_id:uuid? category:references image:attachment?].freeze

  def setup
    skip "rubocop is not in the bundle" unless Gem.loaded_specs.key?("rubocop")

    @root = Dir.mktmpdir
    @out = StringIO.new
    @err = StringIO.new
  end

  def teardown
    FileUtils.remove_entry(@root) if @root
  end

  def test_generated_solution_code_has_no_offenses
    dir = build_solution

    assert_no_offenses(dir)
  end

  def test_generated_plugin_gem_has_no_offenses
    run_command(Boto::CLI::Commands::Plugin, %W[new #{PLUGIN_GEM} --plugin shop --template shop], cwd: @root)

    assert_no_offenses(File.join(@root, PLUGIN_GEM))
  end

  private

  # One solution with every template that writes Ruby, and one run of each generator over it.
  def build_solution
    dir = File.join(@root, SOLUTION)
    run_command(Boto::CLI::Commands::New, [SOLUTION], cwd: @root)
    cap_ruby_version(dir)
    add_projects(dir)
    generate_library(dir)
    generate_api(dir)
    generate_web(dir)
    generate_jobs(dir)
    dir
  end

  # RuboCop refuses a .ruby-version newer than the ones it knows, which is what ruby-head writes after a release.
  def cap_ruby_version(dir)
    require "rubocop"
    newest = RuboCop::TargetRuby.supported_versions.max.to_s
    return if Gem.ruby_version.segments.first(2).join(".").to_f <= newest.to_f

    File.write(File.join(dir, ".ruby-version"), "#{newest}\n")
  end

  def add_projects(dir)
    [
      %w[library dominio],
      %w[webapi pedidos --refs dominio],
      %w[web painel --refs pedidos],
      %w[spa front],
      %w[gateway borda]
    ].each { |argv| run_command(Boto::CLI::Commands::Add, argv, cwd: dir) }
  end

  def generate_library(dir)
    generate(%w[model dominio book title:string{120} pages:integer?], dir)
  end

  def generate_api(dir)
    generate(%w[model pedidos category name:string{120}], dir)
    generate(["model", "pedidos", "product", *MODEL_FIELDS], dir)
    generate(%w[model pedidos order_line quantity:integer product:references --skip-repository], dir)
    generate(%w[repository pedidos order_line], dir)
    generate(%w[migration pedidos create_reviews rating:integer comment:text? product:references], dir)
    generate(%w[storage pedidos], dir)
    generate_schemas(dir)
    generate_endpoints(dir)
    generate(%w[operation pedidos create_product], dir)
  end

  def generate_schemas(dir)
    %w[product product_input product_filter].each { |name| generate(["schema", "pedidos", name], dir) }
    generate(%w[schema pedidos order_summary total:decimal{10,2} items:integer?], dir)
  end

  def generate_endpoints(dir)
    %w[index show create update destroy search].each do |action|
      generate(["endpoint", "pedidos", "products/#{action}"], dir)
    end
  end

  def generate_web(dir)
    generate(%w[view painel orders/index], dir)
    generate(%w[view painel orders/show], dir)
    generate(%w[component painel cart name:string{40}? count:integer], dir)
    generate(%w[component painel cart_item --source orders/show], dir)
    enable_oidc(File.join(dir, "apps/painel"))
    generate(%w[oidc-login painel corp], dir)
    assert_path_exists File.join(dir, "apps/painel/src/endpoints/sessions/callback.rb"), @err.string
  end

  def generate_jobs(dir)
    project = File.join(dir, "apps/pedidos")
    File.write(File.join(project, "Gemfile"), %(gem "boto-rb-jobs"\n), mode: "a")
    plugins = "# frozen_string_literal: true\n\nBoto::Plugin.configure do |plugin|\n  plugin.use :jobs\nend\n"
    File.write(File.join(project, "config/plugins.rb"), plugins)
    generate(%w[job pedidos send_receipt order_id:integer], dir)
    generate(%w[job pedidos close_day day:date note:string? tags:[string]], dir)
    generate(%w[step pedidos invoice_orders], dir)
  end

  # The gem and the plugin line oidc-login asks for; the user writes them before running it.
  def enable_oidc(project)
    File.write(File.join(project, "Gemfile"), %(gem "boto-rb-oidc"\n), mode: "a")
    plugins = File.join(project, "config/plugins.rb")
    File.write(plugins, File.read(plugins).sub("  plugin.use :csrf\n", "  plugin.use :csrf\n  plugin.use :oidc\n"))
  end

  def generate(argv, dir)
    run_command(Boto::CLI::Commands::Generate, argv, cwd: dir, clock: Time, env: {})
  end

  def run_command(command, argv, cwd:, **)
    command.new(argv, out: @out, err: @err, cwd:, **).call
  end

  def assert_no_offenses(dir)
    offenses = rubocop_offenses(dir)

    assert_empty offenses, offenses.join("\n")
  end

  # Runs RuboCop in the directory with the repository bundle; the report lists each offense as file:line:cop: message.
  def rubocop_offenses(dir)
    stdout, stderr, status = Open3.capture3(RUBOCOP_ENV, "bundle", "exec", "rubocop", "--format", "json", ".",
                                            chdir: dir)
    assert_includes [0, 1], status.exitstatus, stderr
    JSON.parse(stdout).fetch("files").flat_map do |file|
      file.fetch("offenses").map { |offense| offense_line(file.fetch("path"), offense) }
    end
  end

  def offense_line(path, offense)
    line = offense.dig("location", "line")
    "#{path}:#{line}:#{offense.fetch('cop_name')}: #{offense.fetch('message')}"
  end
end
