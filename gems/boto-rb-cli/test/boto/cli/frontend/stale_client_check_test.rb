# frozen_string_literal: true

require "test_helper"

class Boto::CLI::StaleClientCheckTest < Minitest::Test
  # Only what the check reads: the names of the stale files, as Frontend::ClientSync#stale gives them.
  Sync = Struct.new(:stale_files) do
    def stale(_name) = stale_files
  end
  Project = Struct.new(:name, :path)

  PAINEL = Project.new("painel", "apps/painel")
  CLIENT = "src/api/pedidos/client.ts"
  MESSAGE = <<~TEXT.chomp
    painel: src/api/ is out of date with the API of its references:
      apps/painel/src/api/pedidos/client.ts
      apps/painel/src/api/pedidos/types.ts
    Fix: boto client painel
  TEXT

  def test_fresh_client_has_no_problem
    assert_empty problems_for([])
  end

  def test_stale_files_are_listed_with_the_fix
    assert_equal [MESSAGE], problems_for([CLIENT, "src/api/pedidos/types.ts"])
  end

  private

  def problems_for(stale_files)
    Boto::CLI::Frontend::StaleClientCheck.new(project: PAINEL, sync: Sync.new(stale_files)).problems
  end
end
