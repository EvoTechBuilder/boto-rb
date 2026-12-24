# frozen_string_literal: true

require "test_helper"
require "support/fake_jobs"
require "socket"
require "stringio"
require "tmpdir"

class Boto::CLI::Server::JobsProcessForkTest < Minitest::Test
  HOST = "127.0.0.1"
  POLL = 0.01
  WAIT_POLLS = 500
  JOIN_LIMIT = 10
  INT_SETTLE = 0.1
  WEB_MARK = "web"

  # A forked process cannot hand its events back, so each event becomes a file named "<pid>-<event>".
  class FileEvents
    def initialize(dir) = @dir = dir

    def <<(event)
      File.write(File.join(@dir, "#{Process.pid}-#{event.first}"), "")
      self
    end
  end

  def setup
    skip "fork is not available here" unless Process.respond_to?(:fork)
  end

  def test_a_web_worker_and_a_jobs_process_stop_on_term_and_leave_none_running
    Dir.mktmpdir do |dir|
      port = free_port
      server, process = build(dir, port)
      pool = Boto::CLI::Server::WorkerPool.new(count: 1, timeout: JOIN_LIMIT, err: StringIO.new)

      run_pool(pool, process, web_worker(dir), server) do |thread|
        wait_until { web_pid(dir) && jobs_pid(dir, "run") }
        Process.kill("INT", jobs_pid(dir, "run"))
        sleep INT_SETTLE
        assert_alive(jobs_pid(dir, "run"))
        pool.stop
        assert_equal 0, thread.value
        assert_gone(jobs_pid(dir, "run"))
        assert_gone(web_pid(dir))
      end

      assert_path_exists File.join(dir, "#{jobs_pid(dir, 'run')}-stop_end")
      assert_port_free(port)
    end
  end

  private

  def build(dir, port)
    events = FileEvents.new(dir)
    app = FakeJobs::App.new("jobs", events, plugins: [FakeJobs::Plugin.new("jobs", events)])
    server = Boto::CLI::Server.new({ port => app }, host: HOST)
    server.bind
    jobs = Boto::CLI::Server::BackgroundJobs.new(apps: [app], out: StringIO.new)
    process = Boto::CLI::Server::JobsProcess.new(server:, jobs:, apps: [app], shutdown_timeout: 5, out: StringIO.new)
    [server, process]
  end

  def free_port = TCPServer.open(HOST, 0) { |socket| socket.addr[1] }

  # The web worker announces itself with a file, after it traps TERM, so a stop never reaches it too early.
  def web_worker(dir)
    lambda do
      trap("TERM") { exit!(0) }
      File.write(File.join(dir, "#{WEB_MARK}-#{Process.pid}"), "")
      sleep
    end
  end

  def web_pid(dir)
    name = Dir.children(dir).find { it.start_with?("#{WEB_MARK}-") }
    name.delete_prefix("#{WEB_MARK}-").to_i if name
  end

  # The pid of the jobs process that left the file "<pid>-<event>".
  def jobs_pid(dir, event)
    name = Dir.children(dir).find { it.end_with?("-#{event}") }
    name&.to_i
  end

  # The pool runs in a thread so the test can stop it; the pool and the listeners are always released, even on failure.
  def run_pool(pool, process, web, server)
    thread = Thread.new { pool.run(background: process, background_count: 1, &web) }
    yield thread
  ensure
    pool.stop if thread&.alive?
    thread&.join(JOIN_LIMIT)
    server.close_inherited_listeners
  end

  def wait_until
    WAIT_POLLS.times do
      return if yield

      sleep POLL
    end
    flunk "the condition was not reached in time"
  end

  def assert_alive(pid) = Process.kill(0, pid)

  def assert_gone(pid) = assert_raises(Errno::ESRCH) { Process.kill(0, pid) }

  def assert_port_free(port) = TCPServer.open(HOST, port) { nil }
end
