# frozen_string_literal: true

module FiqAutomation
  # The drug groups (generic name groups) a team has in FIQ, read-only from
  # FIQ's own database through OG's FIQ connection (FatRecord, FAT_DATABASE).
  # Only the lines the Utilization Reports screen counts are used: the team's
  # rows with no category. Group names are kept exactly as FIQ stores them,
  # because the screen matches the name exactly ("Leuprolide acetate" and
  # "Leuprolide Acetate" are two groups).
  class GroupCatalog
    Result = Struct.new(:groups, :error, keyword_init: true)

    CACHE_TTL = 10.minutes

    SQL = <<~SQL.squish
      SELECT DISTINCT generic_name_group FROM utilization_reports
      WHERE team_id = ? AND category IS NULL AND generic_name_group IS NOT NULL AND generic_name_group <> ''
      ORDER BY generic_name_group
    SQL

    def self.for_team(team_id, connection: nil)
      new(connection: connection).for_team(team_id)
    end

    def initialize(connection: nil)
      @connection = connection
    end

    def for_team(team_id)
      groups = Rails.cache.fetch([ "fiq_automation/groups", database_name, team_id.to_s ], expires_in: CACHE_TTL) do
        connection.select_values(ActiveRecord::Base.sanitize_sql_array([ SQL, team_id.to_s ]))
      end
      Result.new(groups: groups, error: nil)
    rescue ActiveRecord::ActiveRecordError, PG::Error => e
      Result.new(groups: [], error: "Could not read FIQ's drug groups from database #{database_name.inspect}: #{e.message.lines.first.to_s.strip}")
    end

    private

    def connection
      @connection || FatRecord.connection
    end

    def database_name
      FatRecord.connection_db_config.database
    rescue StandardError
      "unknown"
    end
  end
end
