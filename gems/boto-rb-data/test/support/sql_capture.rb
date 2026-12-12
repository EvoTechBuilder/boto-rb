# frozen_string_literal: true

# A pool without a database: the DDL of a dialect is generated and its statements are kept, so a test can read
# the SQL of a dialect that has no server in the test run.
class SqlCapture
  attr_reader :dialect, :sqls

  def initialize(dialect)
    @dialect = dialect
    @sqls = []
  end

  def ddl = @ddl ||= Boto::Orm::Ddl.new(self)

  def transaction = yield

  def execute(sql, _binds = [])
    @sqls << sql
  end
end
