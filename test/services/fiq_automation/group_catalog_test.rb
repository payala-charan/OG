# frozen_string_literal: true

require "test_helper"

class FiqAutomation::GroupCatalogTest < ActiveSupport::TestCase
  class FakeConnection
    attr_reader :sql

    def initialize(values = nil, error: nil)
      @values = values
      @error = error
    end

    def select_values(sql)
      @sql = sql
      raise @error if @error

      @values
    end
  end

  setup { Rails.cache.clear }

  test "lists the team's groups, passing the team id as text" do
    connection = FakeConnection.new([ "Leuprolide Acetate", "Leuprolide acetate", "Pegfilgrastim" ])
    result = FiqAutomation::GroupCatalog.for_team(198, connection: connection)

    assert_equal [ "Leuprolide Acetate", "Leuprolide acetate", "Pegfilgrastim" ], result.groups
    assert_nil result.error
    assert_includes connection.sql, "team_id = '198'"
    assert_includes connection.sql, "category IS NULL"
  end

  test "a database error gives an empty list and the reason" do
    result = FiqAutomation::GroupCatalog.for_team("147", connection: FakeConnection.new(error: ActiveRecord::StatementInvalid.new("no such table")))

    assert_equal [], result.groups
    assert_match "no such table", result.error
  end
end
