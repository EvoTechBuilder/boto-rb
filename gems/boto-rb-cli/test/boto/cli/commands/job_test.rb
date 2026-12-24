# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"

# Named outside Commands: any constant there is listed as a command by the runner. The console and the boot are
# doubles, so no database and no job class is needed: the gem that owns them is not in this bundle.
class Boto::CLI::JobCommandTest < Minitest::Test
  SOLUTION_NAME = "loja"
  PROJECT = "pedidos"
  PLAIN = "catalogo"
  REFUSED = "Boto::Jobs::Console::Refused"
  ORM_ERROR = "Boto::Orm::Error"
  Row = Struct.new(:id, :job, :queue, :status, :attempts, :time)
  Detail = Struct.new(:id, :job, :queue, :status, :attempts, :deaths, :run_at, :started_at, :finished_at, :error,
                      :param_names, :instance, :steps)
  Result = Struct.new(:status, :record, :error, :signal)
  Record = Struct.new(:id, :job)
  JobError = Struct.new(:class_name, :code, :location)
  ErrorInfo = Struct.new(:error_class, :code, :location)
  Refused = Class.new(StandardError) { def self.name = REFUSED }

  # Records what the command asked; answers with the data the real console returns, or raises the given error.
  class FakeConsole
    attr_reader :calls, :run_args

    def initialize(answers = {})
      @answers = answers
      @calls = []
    end

    def prepare = @calls << :prepare

    def jobs(**options) = answer(:jobs, options)

    def detail(id) = answer(:detail, id)

    def requeue(id) = answer(:requeue, id)

    def run(job, **options)
      @run_args = [job, options]
      answer(:run, options)
    end

    def prune(older_than:) = answer(:prune, older_than)

    private

    def answer(name, input)
      @calls << [name, input]
      result = @answers.fetch(name)
      raise result if result.is_a?(Exception)

      result
    end
  end

  # The app of a boot answers `plugins`; only the plugin of the jobs has a runner and processes.
  FakeApp = Struct.new(:plugins)
  FakePlugin = Struct.new(:console, :runner, :processes)

  # Records each app it boots and whether it was shut down.
  class FakeBoot
    attr_reader :apps, :shut_down

    def initialize(plugin)
      @plugin = plugin
      @apps = []
      @shut_down = false
    end

    def app(name, env_name:)
      @apps << [name, env_name]
      FakeApp.new([@plugin].compact)
    end

    def shutdown = @shut_down = true
  end

  def setup
    @root = Dir.mktmpdir
    @dir = create_solution(@root)
    @out = StringIO.new
    @err = StringIO.new
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_without_a_subcommand_prints_the_usage
    error = assert_raises(Boto::CLI::Error) { job([]) }

    assert_equal Boto::CLI::Commands::Job::USAGE, error.message
  end

  def test_a_project_without_the_jobs_plugin_says_what_to_add
    error = assert_raises(Boto::CLI::Error) { job(%w[list pedidos], boot: FakeBoot.new(nil)) }

    assert_equal %(project "pedidos" has no :jobs (add plugin.use :jobs to its config/plugins.rb)), error.message
  end

  def test_without_a_project_or_a_default_it_says_how_to_name_one
    error = assert_raises(Boto::CLI::Error) { job(%w[list]) }

    assert_equal "no project: name one, run from its folder, or set BOTO_PROJECT", error.message
  end

  def test_boto_project_is_the_default_and_the_app_boots_with_the_env
    console = FakeConsole.new(jobs: [])
    boot = FakeBoot.new(plugin(console))

    job(%w[list], boot:, env: { "BOTO_PROJECT" => PROJECT })

    assert_equal [[PROJECT, "development"]], boot.apps
    assert_equal [:prepare, [:jobs, { status: nil, job: nil, limit: 20 }]], console.calls
  end

  # Runs the command and returns the env its project booted with; a run stops at the console, which raises.
  def boot_env_of(argv, env:)
    seen = nil
    boot = FakeBoot.new(plugin(FakeConsole.new(jobs: [], run: RuntimeError.new("stop"))))
    build = lambda do |_plan, **boot_options|
      seen = boot_options.fetch(:env)
      boot
    end
    Boto::CLI::Commands::Job.new(argv, out: @out, err: @err, cwd: @dir, env:, boot: build).call
    seen
  rescue RuntimeError
    seen
  end

  def test_run_sends_its_batches_to_the_panel_on_this_machine
    env = boot_env_of(%w[run pedidos Report], env: {})

    assert_equal "http://127.0.0.1:3900", env["BOTO_DEVELOPMENT_PANEL"]
  end

  def test_run_uses_the_management_port_of_the_environment
    env = boot_env_of(%w[run pedidos Report], env: { "BOTO_MANAGEMENT_PORT" => "3950" })

    assert_equal "http://127.0.0.1:3950", env["BOTO_DEVELOPMENT_PANEL"]
  end

  def test_run_keeps_a_monitor_url_and_token_it_was_given
    env = boot_env_of(%w[run pedidos Report],
                      env: { "BOTO_MONITOR_URL" => "http://borda:3000", "BOTO_MONITOR_TOKEN" => "given" })

    assert_equal ["http://borda:3000", "given"], env.values_at("BOTO_MONITOR_URL", "BOTO_MONITOR_TOKEN")
  end

  def test_the_other_subcommands_send_nothing
    env = boot_env_of(%w[list pedidos], env: {})

    assert_nil env["BOTO_DEVELOPMENT_PANEL"]
  end

  def test_the_boot_is_shut_down_after_the_command
    boot = FakeBoot.new(plugin(FakeConsole.new(jobs: [])))

    job(%w[list pedidos], boot:)

    assert_predicate boot, :shut_down
  end

  def test_the_boot_is_shut_down_when_the_console_raises
    boot = FakeBoot.new(plugin(FakeConsole.new(jobs: RuntimeError.new("boom"))))

    assert_raises(RuntimeError) { job(%w[list pedidos], boot:) }
    assert_predicate boot, :shut_down
  end

  def test_list_prints_the_rows_and_no_param_values
    row = Row.new(id: 7, job: "Pedidos::Jobs::Close", queue: "default", status: "failed", attempts: 2, time: 0)
    job(%w[list pedidos], boot: FakeBoot.new(plugin(FakeConsole.new(jobs: [row]))))

    assert_match(/\AID .*JOB/, @out.string)
    assert_match(/^7 .*Pedidos::Jobs::Close .*failed .*2 /, @out.string)
  end

  def test_list_with_no_rows_says_so
    job(%w[list pedidos], boot: FakeBoot.new(plugin(FakeConsole.new(jobs: []))))

    assert_equal "no jobs\n", @out.string
  end

  def test_status_prints_the_names_of_the_params_and_the_error
    detail = Detail.new(id: 3, job: "X", queue: "default", status: "failed", attempts: 1, deaths: 0, run_at: nil,
                        started_at: nil, finished_at: nil, error: JobError.new("Boom", "E1", "x.rb:4"),
                        param_names: %w[day], instance: nil, steps: [])
    job(%w[status pedidos 3], boot: FakeBoot.new(plugin(FakeConsole.new(detail:))))

    assert_includes @out.string, "params:    day\n"
    assert_includes @out.string, "error:     Boom code=E1 at x.rb:4\n"
  end

  def test_a_refused_request_is_a_usage_error_with_its_message
    console = FakeConsole.new(detail: Refused.new("no job with id 9"))

    error = assert_raises(Boto::CLI::Error) { job(%w[status pedidos 9], boot: FakeBoot.new(plugin(console))) }
    assert_equal "no job with id 9", error.message
  end

  def test_retry_says_the_job_is_back
    console = FakeConsole.new(requeue: :retried)

    assert_equal 0, job(%w[retry pedidos 5], boot: FakeBoot.new(plugin(console)))
    assert_equal "job 5 is back in the queue, ready now\n", @out.string
  end

  def test_run_passes_the_params_and_exits_zero_when_completed
    console = FakeConsole.new(run: Result.new(status: :completed, record: Record.new(id: 11, job: "X")))

    status = job(%w[run pedidos close_day day=2026-12-24 --again], boot: FakeBoot.new(plugin(console)))

    assert_equal [0, "close_day", { params: { "day" => "2026-12-24" }, again: true }],
                 [status, console.run_args[0], console.run_args[1].slice(:params, :again)]
    assert_equal "job 11 (X) completed\n", @out.string
  end

  def test_run_exits_zero_when_the_batch_was_already_completed
    result = Result.new(status: :already_completed, record: Record.new(id: 1, job: "X"))

    assert_equal 0, job(%w[run pedidos close_day], boot: FakeBoot.new(plugin(FakeConsole.new(run: result))))
  end

  def test_run_exits_one_when_the_job_failed
    error = ErrorInfo.new("Boom", nil, "x.rb:2")
    result = Result.new(status: :failed, record: Record.new(id: 2, job: "X"), error:)

    assert_equal 1, job(%w[run pedidos close_day], boot: FakeBoot.new(plugin(FakeConsole.new(run: result))))
    assert_equal "job 2 (X) failed (Boom at x.rb:2)\n", @out.string
  end

  def test_run_says_the_api_will_retry_and_exits_one
    result = Result.new(status: :retried, record: Record.new(id: 4, job: "X"))

    assert_equal 1, job(%w[run pedidos close_day], boot: FakeBoot.new(plugin(FakeConsole.new(run: result))))
    assert_equal "job 4 (X) failed; the API will run it again\n", @out.string
  end

  def test_run_stopped_by_a_signal_exits_with_its_code
    record = Record.new(id: 6, job: "X")
    int = Result.new(status: :released, record:, signal: :int)
    term = Result.new(status: :released, record:, signal: :term)

    assert_equal 130, job(%w[run pedidos close_day], boot: FakeBoot.new(plugin(FakeConsole.new(run: int))))
    assert_equal "job 6 (X) stopped by INT, back in the queue\n", @out.string
    assert_equal 143, job(%w[run pedidos close_day], boot: FakeBoot.new(plugin(FakeConsole.new(run: term))))
  end

  def test_run_restores_the_signal_handlers_it_replaced
    original = trap("INT", "IGNORE")
    result = Result.new(status: :completed, record: Record.new(id: 1, job: "X"))
    job(%w[run pedidos close_day], boot: FakeBoot.new(plugin(FakeConsole.new(run: result))))

    assert_equal "IGNORE", trap("INT", original)
  end

  def test_prune_prints_the_count_and_the_warning
    job(%w[prune pedidos --older-than 90d], boot: FakeBoot.new(plugin(FakeConsole.new(prune: 4))))

    assert_equal "4 completed batch instances deleted, with their steps\n" \
                 "a deleted batch can run again with the same params\n", @out.string
  end

  def test_a_database_error_names_its_class_only
    orm_error = Class.new(StandardError) { def self.name = ORM_ERROR }
    db_error = Class.new(orm_error) { def self.name = "Boto::Orm::UniqueViolation" }
    console = FakeConsole.new(requeue: db_error.new("secret: x"))

    error = assert_raises(Boto::CLI::Error) { job(%w[retry pedidos 5], boot: FakeBoot.new(plugin(console))) }
    assert_equal "database error: Boto::Orm::UniqueViolation", error.message
  end

  private

  def plugin(console) = FakePlugin.new(console)

  def job(argv, boot: FakeBoot.new(nil), env: {})
    Boto::CLI::Commands::Job.new(argv, out: @out, err: @err, cwd: @dir, env:, boot: ->(*, **) { boot }).call
  end

  def create_solution(root)
    quiet = { out: StringIO.new, err: StringIO.new }
    Boto::CLI::Commands::New.new([SOLUTION_NAME], cwd: root, **quiet).call
    dir = File.join(root, SOLUTION_NAME)
    Boto::CLI::Commands::Add.new(["webapi", PROJECT], cwd: dir, **quiet).call
    Boto::CLI::Commands::Add.new(["webapi", PLAIN], cwd: dir, **quiet).call
    dir
  end
end
