# frozen_string_literal: true

require "test_helper"
require "json"
require "rack/mock_request"

# The jobs key the real agent sends must pass the panel's schema and reach the Jobs tab, and what the panel asks (retry,
# delete) must run in the project's queue and come back. The same cycle over the ingest (production) and in-process
# (development): each gem tests its own side, and this test holds the two to one contract.
class JobsBatchContractTest < Minitest::Test
  ManagementUi = Boto::ManagementUi
  SERVICE = "pedidos"
  TOKEN = "panel-token"
  BATCH_JOB = "CloseDay"
  HOST = "painel.loja"

  def setup
    begin
      require "boto/jobs"
      require "boto/telemetry"
    rescue LoadError
      skip "boto-rb-jobs or boto-rb-telemetry is not in the bundle"
    end
    @pool = Boto::Orm.connect("sqlite::memory:")
    Boto::Jobs::Schema.apply(@pool)
    @queue = Boto::Jobs::Queue.new(@pool)
    @panel_database = Boto::Orm.connect("sqlite::memory:")
    ManagementUi::Monitor::Schema.apply(@panel_database)
    @store = ManagementUi::Monitor::SqlStore.new(database: @panel_database)
  end

  def teardown
    [@pool, @panel_database].compact.each(&:disconnect)
  end

  def test_the_batch_of_the_agent_reaches_the_jobs_tab
    enqueue("Report")
    enqueue("Later", wait: 600)
    failed = failed_job("Report", params: '{"order_id":7,"api_token":"abc123"}')
    over_http(&:flush)

    tab = jobs_tab
    item = tab["failed"]["items"].first

    assert tab["panel_actions"]
    assert_equal 1, tab["queues"].find { it["queue"] == "default" }["waiting"]
    assert_equal [failed, "RuntimeError", nil], item.values_at("id", "error_class", "action")
    assert_equal 7, item["params"]["order_id"]
    refute_includes JSON.generate(tab), "abc123"
  end

  %i[over_http in_process].each do |transport|
    define_method(:"test_a_delete_runs_in_the_project_and_its_result_comes_back_#{transport}") do
      id = failed_job("Report")
      cycle(transport, id, "delete")

      assert_nil status_of(id)
      assert_equal "done", request_status(id)
    end

    define_method(:"test_a_retry_puts_the_job_back_in_the_queue_#{transport}") do
      id = failed_job("Report")
      cycle(transport, id, "retry")

      assert_equal "queued", status_of(id)
      assert_equal "done", request_status(id)
    end

    define_method(:"test_a_batch_is_never_deleted_#{transport}") do
      id = failed_job(BATCH_JOB)
      cycle(transport, id, "delete")

      assert_equal "failed", status_of(id)
      assert_equal "refused", request_status(id)
    end
  end

  def test_a_project_without_panel_actions_is_never_asked
    id = failed_job("Report")
    over_http(panel_actions: false) do |project|
      project.flush

      assert_equal 403, ask(id, "delete")
      @store.request_job_action(SERVICE, id, "delete", "joao", now: Time.now)
      project.flush
    end

    assert_equal "failed", status_of(id)
    assert_equal "pending", request_status(id)
  end

  private

  # The first batch tells the panel about the project; the second brings the request back, the third its result.
  def cycle(transport, id, action)
    send(transport) do |project|
      project.flush

      assert_equal 202, ask(id, action)
      2.times { project.flush }
    end
  end

  # What the tab shows of a job is gone once the job is, so the request is read from the store.
  def request_status(id) = @store.latest_job_actions(SERVICE, [id], now: Time.now).fetch(id)["status"]

  def over_http(panel_actions: true, &)
    ingest = ManagementUi::Monitor::Ingest.new(store: @store, token: TOKEN)
    post = lambda do |_uri, body, headers, _timeout|
      status, _headers, reply = ingest.call(ingest_env(body, headers))
      [status, reply.join]
    end
    sender = Boto::Telemetry::Delivery::Sender.new(url: "http://#{HOST}", token: TOKEN, http: post,
                                                   sleeper: ->(_seconds, wakeup) { wakeup.pop })
    # The sender only delivers on its own interval: the test asks for each delivery, on the same code.
    sender.define_singleton_method(:flush) { deliver }
    run_project(sender, panel_actions, &)
  end

  def in_process(&)
    receiver = ManagementUi::InProcessReceiver.new(store: @store)
    transport = ->(batch) { receiver.ingest(JSON.parse(JSON.generate(batch)), received_at: Time.now) }
    delivery = Boto::Telemetry::Delivery::Destination.new(env: {}, env_name: "development", transport:).build
    run_project(delivery, true, &)
  end

  def ingest_env(body, headers)
    Rack::MockRequest.env_for("/ingest", method: "POST", input: body, "CONTENT_TYPE" => headers["Content-Type"],
                                         "HTTP_CONTENT_ENCODING" => headers["Content-Encoding"],
                                         "HTTP_AUTHORIZATION" => headers["Authorization"])
  end

  # Yields the running agent of a project whose process runs jobs. Each flush reads a new picture of the queue.
  def run_project(delivery, panel_actions)
    monitor = job_monitor(panel_actions)
    agent = build_agent(delivery, monitor)
    agent.start
    yield Project.new(agent, monitor)
  ensure
    agent&.stop
  end

  Project = Struct.new(:agent, :monitor) do
    def flush
      Sync { |task| task.async { monitor.keep_fresh }.stop }
      agent.flush
    end
  end

  def job_monitor(panel_actions)
    snapshot = Boto::Jobs::Monitor::Snapshot.new(pool: -> { @pool }, queues: %w[default], schedules: [],
                                                 batch_names: [BATCH_JOB])
    actions = Boto::Jobs::PanelActions.new(queue: -> { @queue }, batch_jobs: [BATCH_JOB], enabled: panel_actions,
                                           output: StringIO.new)
    Boto::Jobs::Monitor.new(snapshot:, panel_actions:, actions:).tap do |monitor|
      monitor.watch(interval: 60, mask: Boto::Telemetry::Filter.new)
      monitor.activate(takes_actions: true)
    end
  end

  def build_agent(delivery, jobs)
    Boto::Telemetry::Agent.new(
      service: SERVICE, routes: [], sampler: Boto::Telemetry::Tracing::Sampler.new(sample: 0.0, slow: 0.5),
      delivery:, project_dir: "", boto_version: Boto::VERSION, jobs:,
      pool: Boto::Telemetry::Metrics::DatabasePool.new(nil)
    )
  end

  def ask(id, action)
    request = ManagementUi::JobRequest.new(store: -> { @store }, guard: ManagementUi::JobRequest::Guard.new)
    env = Rack::MockRequest.env_for("/monitor/services/#{SERVICE}/jobs/#{id}/#{action}", method: "POST")
    request.call(env.merge("HTTP_X_BOTO_PANEL" => "1", "HTTP_ORIGIN" => "https://#{HOST}", "HTTP_HOST" => HOST),
                 user: "joao").first
  end

  def jobs_tab = ManagementUi::Monitor::Queries.new(store: @store).jobs(service: SERVICE, period: "1h")

  def enqueue(job, params: "{}", **) = @queue.enqueue(job:, params:, queue: "default", **)

  def failed_job(job, **)
    enqueue(job, **).tap do |id|
      @pool.execute("UPDATE boto_jobs SET status = 'failed', attempts = 1, error_class = 'RuntimeError', " \
                    "error_location = 'report.rb:3', finished_at = ? WHERE id = ?", [Time.now.to_i - 60, id])
    end
  end

  def status_of(id) = @pool.select("SELECT status FROM boto_jobs WHERE id = ?", [id]).flatten.first
end
