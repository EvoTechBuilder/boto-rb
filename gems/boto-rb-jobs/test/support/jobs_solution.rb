# frozen_string_literal: true

require "fileutils"
require "net/http"
require "rbconfig"
require "socket"
require "tmpdir"

# A solution on disk with one webapi that runs jobs, and `boto deploy` running it as real processes: two web workers and
# one jobs process. The test stops it with stop, or the teardown kills what is left of its process group.
class JobsSolution
  GEMS_ROOT = File.expand_path("../../..", __dir__)
  EXECUTABLE = File.join(GEMS_ROOT, "boto-rb-cli", "exe", "boto")
  HOST = "127.0.0.1"
  PROJECT = "shop"
  TABLES = %w[effects items].freeze
  POLL = 0.05
  WAIT = 30

  FILES = {
    "Botofile" => %(solution "jobs_e2e"\nproject "#{PROJECT}", template: :webapi\n),
    "config/plugins.rb" => <<~RUBY,
      Boto::Plugin.configure do |plugin|
        plugin.use :health
        plugin.use :jobs, queues: { default: 2, batch: 1 }
      end
    RUBY
    "config/database.yml" => %(production:\n  url: "<%= env.fetch("DATABASE_URL") %>"\n  pool: 5\n),
    "db/migrations/20261224000000_create_tables.rb" => <<~RUBY,
      Boto::Migration.define do
        create_table(:effects, timestamps: false) do |t|
          t.string :name, null: false
          t.integer :pid, null: false
        end
        create_table(:items, timestamps: false) { |t| t.integer :number, null: false }
      end
    RUBY
    "src/models/effect.rb" => "class Shop::Effect < Boto::Model\n  field :name, String\n  field :pid, Integer\nend\n",
    "src/models/item.rb" => "class Shop::Item < Boto::Model\n  field :number, Integer\nend\n",
    "src/repositories/effect_repository.rb" => <<~RUBY,
      class Shop::EffectRepository < Boto::Repository
        entity Shop::Effect
        table :effects
      end
    RUBY
    "src/repositories/item_repository.rb" => <<~RUBY,
      class Shop::ItemRepository < Boto::Repository
        entity Shop::Item
        table :items
      end
    RUBY
    "src/jobs/note.rb" => <<~RUBY,
      class Shop::Jobs::Note < Boto::Job
        repository :effect_repository
        param :seconds, Float

        def perform(seconds:)
          sleep seconds
          effect_repository.create(name: "note", pid: Process.pid)
        end
      end
    RUBY
    "src/jobs/burn.rb" => <<~RUBY,
      class Shop::Jobs::Burn < Boto::Job
        repository :effect_repository
        param :seconds, Float

        def perform(seconds:)
          effect_repository.create(name: "burning", pid: Process.pid)
          deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
          nil while Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
          effect_repository.create(name: "burned", pid: Process.pid)
        end
      end
    RUBY
    "src/jobs/import.rb" => <<~RUBY,
      class Shop::Jobs::Import < Boto::Job
        queue :batch
        param :seconds, Float
        step Shop::Steps::ImportItems
      end
    RUBY
    "src/steps/import_items.rb" => <<~RUBY,
      class Shop::Steps::ImportItems < Boto::Job::Step
        chunk 5
        reader Shop::Readers::Numbers
        writer Shop::Writers::Items
      end
    RUBY
    "src/readers/numbers.rb" => <<~RUBY,
      class Shop::Readers::Numbers < Boto::Job::ItemReader
        def open(checkpoint) = @last = checkpoint || 0
        def read = @last < 100 ? { number: @last += 1 } : nil
        def checkpoint = @last
      end
    RUBY
    "src/writers/items.rb" => <<~RUBY,
      class Shop::Writers::Items < Boto::Job::ItemWriter
        repository :item_repository

        def write(items)
          item_repository.insert_many(items)
          sleep 0.01 while items.first[:number] > 50 && File.exist?("hold")
        end
      end
    RUBY
    "src/endpoints/job_requests/create.rb" => <<~RUBY
      class Shop::JobRequests::Create < Boto::Endpoint
        JOBS = { "note" => Shop::Jobs::Note, "burn" => Shop::Jobs::Burn, "import" => Shop::Jobs::Import }.freeze
        post "/jobs/:name"
        param :name, String
        param :seconds, Float

        def call(name:, seconds:) = { id: JOBS.fetch(name).perform_later(seconds: seconds), pid: Process.pid }
      end
    RUBY
  }.freeze

  attr_reader :pool, :pid

  def initialize(database_url: nil)
    @root = Dir.mktmpdir("boto-jobs-e2e")
    @database_url = database_url || "sqlite://#{File.join(@root, 'shop.sqlite3')}"
    @port = free_port
    write_files
    @pool = Boto::Orm.connect(@database_url)
    drop_tables
  end

  def start
    run_command("db", "migrate", PROJECT)
    @pid = spawn_boto("deploy")
    wait_until("the API to answer") do
      raise "boto deploy exited\n#{log}" if Process.wait(@pid, Process::WNOHANG)

      get("/health/live")
    end
    self
  end

  # The exit status of the supervisor, or nil when it is still running after WAIT.
  def stop
    Process.kill("TERM", @pid)
    wait_until("the supervisor to exit") { Process.wait(@pid, Process::WNOHANG) }
    @pid = nil
    $CHILD_STATUS.exitstatus
  end

  def close
    kill_group if @pid
    drop_tables
    @pool.disconnect
    FileUtils.remove_entry(@root)
  end

  # While held, the import stops after its item 50, inside the transaction of the next chunk.
  def hold = FileUtils.touch(File.join(@root, "hold"))
  def release = FileUtils.rm(File.join(@root, "hold"))

  def enqueue(name, seconds: 0.0)
    response = Net::HTTP.post(URI("http://#{HOST}:#{@port}/jobs/#{name}?seconds=#{seconds}"), "")
    raise "POST /jobs/#{name}: #{response.code} #{response.body}\n#{log}" unless response.is_a?(Net::HTTPSuccess)

    JSON.parse(response.body)
  end

  def get(path)
    Net::HTTP.get_response(URI("http://#{HOST}:#{@port}#{path}")).is_a?(Net::HTTPSuccess)
  rescue Errno::ECONNREFUSED, Errno::ECONNRESET, EOFError
    false
  end

  def effects = @pool.select("SELECT name, pid FROM effects ORDER BY id")
  def numbers = @pool.select("SELECT number FROM items ORDER BY id").flatten
  def job(id) = @pool.select("SELECT status, deaths FROM boto_jobs WHERE id = #{id}").first
  def owner_pid(id) = @pool.select("SELECT owner FROM boto_jobs WHERE id = #{id}").flatten.first.split(":")[-2].to_i

  def wait_until(what)
    deadline = now + WAIT
    loop do
      value = yield
      return value if value
      raise "timed out waiting for #{what}\n#{log}" if now > deadline

      sleep POLL
    end
  end

  def log = File.exist?(log_path) ? File.read(log_path) : ""

  private

  def write_files
    FILES.each do |path, content|
      full = path == "Botofile" ? File.join(@root, path) : File.join(@root, "apps", PROJECT, path)
      FileUtils.mkdir_p(File.dirname(full))
      File.write(full, content)
    end
  end

  def run_command(*args)
    Process.wait(spawn_boto(*args))
    raise "boto #{args.join(' ')} failed\n#{log}" unless $CHILD_STATUS.success?
  end

  # Its own process group, so close can kill all of it and nothing else.
  def spawn_boto(*)
    env = { "BOTO_ENV" => "production", "BOTO_PROJECT" => PROJECT, "BOTO_PROCESSES" => "2", "PORT" => @port.to_s,
            "DATABASE_URL" => @database_url, "BOTO_SECRET_KEY" => "a" * 64, "BOTO_DISPATCHED" => "1" }
    Process.spawn(env, RbConfig.ruby, "-I", File.join(GEMS_ROOT, "boto-rb-cli", "lib"), EXECUTABLE, *,
                  chdir: @root, pgroup: true, out: [log_path, "a"], err: %i[child out])
  end

  def kill_group
    Process.kill("KILL", -@pid)
    Process.wait(@pid)
  rescue Errno::ESRCH, Errno::ECHILD
    nil
  end

  def drop_tables
    JobDatabases.reset(@pool)
    existing = @pool.schema.tables
    [*TABLES, "schema_migrations"].each { @pool.ddl.drop_table(it.to_sym) if existing.include?(it.to_sym) }
  end

  def log_path = File.join(@root, "boto.log")

  def free_port
    server = TCPServer.new(HOST, 0)
    server.addr[1]
  ensure
    server&.close
  end

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
end
