# frozen_string_literal: true

# Idempotent: running it again keeps the same rows and resets the demo administrator's password.
class Scheduling::Demo::Seed < Boto::Operation
  SPECIALTIES = %w[Cardiologia Dermatologia Pediatria].freeze
  # Shifts are whole hours; slot_minutes is the length of one appointment.
  DOCTORS = [
    { name: "Dra. Lima", specialty: "Cardiologia", price: BigDecimal("150.00"), slot_minutes: 60, work_start: 9,
      work_end: 12 },
    { name: "Dr. Souza", specialty: "Dermatologia", price: BigDecimal("120.00"), slot_minutes: 30, work_start: 14,
      work_end: 18 },
    { name: "Dra. Ramos", specialty: "Pediatria", price: BigDecimal("100.00"), slot_minutes: 40, work_start: 8,
      work_end: 12 },
    { name: "Dr. Alves", specialty: "Pediatria", price: BigDecimal("110.00"), slot_minutes: 30, work_start: 13,
      work_end: 17 }
  ].map(&:freeze).freeze

  def initialize(env:)
    super()
    @env = env
  end

  def call
    return failure(:demo_disabled, "set BOTO_DEMO=1 to seed the demo data") unless Scheduling::Demo::Accounts.enabled?(@env)

    SPECIALTIES.each { |name| find_or_create_specialty(name) }
    DOCTORS.each { |entry| seed_doctor(entry) }
    seed_partner
    seed_administrator
  end

  private

  def find_or_create_specialty(name)
    Scheduling::SpecialtyRepository.find_by(:name, name) || Scheduling::SpecialtyRepository.create(name:)
  end

  def seed_doctor(entry)
    return if Scheduling::DoctorRepository.find_by(:name, entry[:name])

    specialty = find_or_create_specialty(entry[:specialty])
    Scheduling::DoctorRepository.create(**entry.except(:specialty), specialty_id: specialty.id)
  end

  def seed_partner
    digest = Scheduling::Partners::Key.digest(Scheduling::Demo::Accounts::PARTNER_KEY)
    Scheduling::PartnerRepository.find_by(:key_digest, digest) ||
      Scheduling::PartnerRepository.create(name: "Demo partner", key_digest: digest, demo: true)
  end

  def seed_administrator
    attrs = { password_digest: Boto::Security::Password.hash(Scheduling::Demo::Accounts::ADMIN_PASSWORD), demo: true }
    admin = Scheduling::AdministratorRepository.find_by(:email, Scheduling::Demo::Accounts::ADMIN_EMAIL)
    return Scheduling::AdministratorRepository.update(admin.id, **attrs) if admin

    Scheduling::AdministratorRepository.create(email: Scheduling::Demo::Accounts::ADMIN_EMAIL, **attrs)
  end
end
