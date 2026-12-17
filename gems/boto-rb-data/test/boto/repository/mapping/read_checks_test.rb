# frozen_string_literal: true

require "test_helper"

# The per-field decision of a read: a field is trusted only when the dialect guarantees each rule the model puts on
# it. The definitions and columns are built by hand, so each rule is tested alone.
class ReadChecksTest < Minitest::Test
  READ_CHECKS = Boto::Repository::Mapping::ReadChecks
  POSTGRES = Boto::Orm::Dialects::Postgres::INSTANCE.enforces
  SQLITE = Boto::Orm::Dialects::Sqlite::INSTANCE.enforces

  def test_postgres_trusts_a_required_field_on_a_not_null_varchar_within_max
    assert trusted?(definition(:name, String, max: 255), column("character varying(255)"), POSTGRES)
  end

  def test_postgres_does_not_trust_a_required_field_on_a_nullable_column
    refute trusted?(definition(:name, String), column("character varying(255)", null: true), POSTGRES)
  end

  def test_postgres_trusts_an_optional_field_on_a_nullable_column
    assert trusted?(definition(:note, String, required: false), column("text", null: true), POSTGRES)
  end

  def test_postgres_trusts_max_only_when_the_varchar_is_no_longer_than_max
    assert trusted?(definition(:code, String, max: 100), column("varchar(100)"), POSTGRES)
    refute trusted?(definition(:code, String, max: 100), column("varchar(255)"), POSTGRES)
  end

  def test_max_on_a_text_column_is_checked
    refute trusted?(definition(:body, String, max: 100), column("text"), POSTGRES)
  end

  def test_postgres_trusts_precision_and_scale_only_when_numeric_matches
    decimal = definition(:price, BigDecimal, precision: 10, scale: 2)

    assert trusted?(decimal, column("numeric(10,2)"), POSTGRES)
    refute trusted?(decimal, column("numeric(12,2)"), POSTGRES)
    refute trusted?(decimal, column("numeric(10,3)"), POSTGRES)
    refute trusted?(decimal, column("numeric"), POSTGRES)
  end

  def test_other_constraints_are_always_checked
    refute trusted?(definition(:status, String, in: %w[open closed]), column("text"), POSTGRES)
    refute trusted?(definition(:qty, Integer, min: 0), column("integer"), POSTGRES)
  end

  def test_max_on_a_non_string_field_is_checked
    refute trusted?(definition(:qty, Integer, max: 9), column("integer"), POSTGRES)
  end

  def test_sqlite_never_trusts_a_field_because_its_type_is_not_enforced
    refute trusted?(definition(:name, String, max: 255), column("varchar(255)"), SQLITE)
    refute trusted?(definition(:qty, Integer), column("integer"), SQLITE)
  end

  def test_sqlite_skips_the_required_rule_only_with_not_null
    assert READ_CHECKS.required_guaranteed?(definition(:name, String), column("varchar(255)"), SQLITE)
    refute READ_CHECKS.required_guaranteed?(definition(:name, String), column("varchar(255)", null: true), SQLITE)
  end

  def test_sqlite_cannot_skip_the_varchar_or_numeric_rules
    refute READ_CHECKS.max_guaranteed?(definition(:name, String, max: 5), column("varchar(5)"), SQLITE)
    refute READ_CHECKS.precision_guaranteed?(definition(:price, BigDecimal, precision: 10, scale: 2),
                                             column("numeric(10,2)"), SQLITE)
  end

  def test_trusted_lists_only_the_fields_the_database_guarantees
    model = Data.define(:field_definitions).new(field_definitions: [
                                                  definition(:name, String, max: 255),
                                                  definition(:note, String, required: false)
                                                ])
    columns = { name: column("varchar(255)"), note: column("text", null: true) }

    trusted = READ_CHECKS.trusted(model, columns, POSTGRES)

    assert_equal %i[name note], trusted
    assert_predicate trusted, :frozen?
  end

  def test_a_field_without_a_column_is_not_trusted
    model = Data.define(:field_definitions).new(field_definitions: [definition(:name, String, max: 255)])

    assert_empty READ_CHECKS.trusted(model, {}, POSTGRES)
  end

  private

  def definition(name, type, required: true, precision: nil, scale: nil, **constraints)
    Boto::Model::FieldDeclaration::Definition.new(name:, type:, scalar: nil, required:, constraints:,
                                                  precision:, scale:, text: false)
  end

  def column(db_type, null: false)
    Boto::Orm::Column.new(name: :column, type: nil, db_type:, null:, default: nil, primary_key: false)
  end

  def trusted?(definition, column, enforces) = READ_CHECKS.guaranteed?(definition, column, enforces)
end
