# frozen_string_literal: true

require "minitest/autorun"
require "rack/mock"
require "securerandom"
require "boto"

SOLUTION_ROOT = File.expand_path("../../..", __dir__)
# Fixed values for the tests only: the admin secret signs the admin tokens, and BOTO_DEMO=1 turns the demo on.
# The tests that need the demo off call the operations with demo_enabled: false, because one process boots once.
TEST_ENV = { "ADMIN_JWT_SECRET" => "test-admin-secret-for-clinic-tests-only-0123456789abcdef", "BOTO_DEMO" => "1" }.freeze
BOOT = Boto::Boot.new(Boto::Botofile.load(File.join(SOLUTION_ROOT, "Botofile")), root: SOLUTION_ROOT, env: TEST_ENV)
APP = BOOT.app("scheduling", env_name: "test")

# Fixtures built with the app's own repositories, and requests that carry a partner key or an admin token.
module SchedulingSupport
  PASSWORD = "password-for-tests-1"
  ADMIN_TOKEN_SECONDS = 3600

  def new_specialty(name: "Cardiologia") = Scheduling::SpecialtyRepository.create(name:)

  def new_doctor(specialty: new_specialty, price: BigDecimal("150.00"), slot_minutes: 60, work_start: 9, work_end: 12)
    Scheduling::DoctorRepository.create(name: "Dra. Lima", specialty_id: specialty.id, price:, slot_minutes:,
                                        work_start:, work_end:)
  end

  def new_appointment(doctor, starts_at:)
    Scheduling::AppointmentRepository.create(doctor_id: doctor.id, patient_name: "Ana", starts_at:,
                                             ends_at: starts_at + 3600, price: doctor.price)
  end

  # The key comes back only here, as it does once in the admin endpoint: the database keeps the digest.
  def issue_partner(name: "Parceiro #{SecureRandom.hex(4)}") = Scheduling::Partners::Issue.call(name).value

  def partner_key = @partner_key ||= issue_partner[:key]

  def new_administrator(password: PASSWORD, demo: false)
    Scheduling::AdministratorRepository.create(email: "admin-#{SecureRandom.hex(6)}@example.test", demo:,
                                               password_digest: Boto::Security::Password.hash(password))
  end

  def admin_token(admin) = Scheduling.app.plugin(:auth).issue_token({ sub: admin.id, role: "admin" },
                                                                    expires_in: ADMIN_TOKEN_SECONDS, strategy: :admin)

  # Attack tokens: signed with another secret, or issued in the past so they are already expired (no sleep needed).
  def token_signed_with(secret) = forged_token(secret:)

  def expired_admin_token = forged_token(clock: Struct.new(:now).new(Time.now - (ADMIN_TOKEN_SECONDS * 2)))

  def forged_token(secret: TEST_ENV.fetch("ADMIN_JWT_SECRET"), clock: Time)
    Boto::Security::Token.issue({ sub: 1, role: "admin" }, expires_in: ADMIN_TOKEN_SECONDS, algorithm: "HS256",
                                                           secret:, clock:)
  end

  def http(method, path, body: nil, key: partner_key, token: nil)
    env = { "CONTENT_TYPE" => "application/json" }
    env["HTTP_X_API_KEY"] = key if key
    env["HTTP_AUTHORIZATION"] = "Bearer #{token}" if token
    env[:input] = JSON.generate(body) if body
    Rack::MockRequest.new(APP).request(method.to_s.upcase, path, env)
  end

  def json(response) = JSON.parse(response.body)
end

# Every test runs in a transaction that is rolled back, so the rows of one test never reach the next.
module RollbackEachTest
  def run(...) = Scheduling::DoctorRepository.test_transaction { super }
end

Minitest::Test.include(SchedulingSupport)
Minitest::Test.prepend(RollbackEachTest)
