# frozen_string_literal: true

module FiqAutomation
  # A run's scenario results as text (for the terminal) or as data (for the
  # Claude Code skill that starts the run and explains the failures).
  class ScenarioReport
    DIFFS_SHOWN = 10

    def initialize(run)
      @run = run
    end

    def findings?
      combinations.any? { |combination| FiqAutomationCombination::FAILED_SCENARIO_STATUSES.include?(combination.status) || combination.status == "error" }
    end

    def as_json(*)
      {
        "run" => @run.id,
        "status" => @run.status,
        "mode" => @run.mode,
        "groups" => @run.groups,
        "quarter" => @run.quarter,
        "strategies" => @run.strategies,
        "row_tolerance" => @run.row_tolerance.to_s("F"),
        "total_tolerance" => @run.total_tolerance.to_s("F"),
        "cleanup_versions" => @run.cleanup_versions,
        "status_counts" => @run.status_counts,
        "anchors" => @run.tier_counts.transform_values { |info| info["anchor"] },
        "error" => @run.error_message,
        "scenarios" => combinations.map { |combination| scenario_json(combination) }
      }
    end

    def print(io)
      io.puts "Run ##{@run.id} #{@run.status}: #{@run.progress_message}"
      io.puts "Error: #{@run.error_message}" if @run.error_message.present?
      @run.tier_counts.each do |group, info|
        anchor = info["anchor"] || {}
        io.puts "#{group} filter values used: #{FiqAutomation::FILTER_KEYS.map { |key| "#{key}=#{anchor[key].inspect}" }.join(', ')}"
      end
      io.puts
      io.puts format("%-4s %-46s %-17s %-19s %s", "Seq", "Scenario", "Criterion", "Status", "Failed checks")
      combinations.each do |combination|
        io.puts format("%-4d %-46s %-17s %-19s %s", combination.seq, combination.scenario_name.to_s.truncate(46),
                       FiqAutomation::STRATEGY_LABELS.fetch(combination.strategy, combination.strategy),
                       FiqAutomationCombination::STATUS_LABELS.fetch(combination.status, combination.status),
                       combination.failed_checks.join(", "))
      end
      io.puts
      io.puts "Totals: #{@run.status_counts.map { |status, count| "#{count} #{FiqAutomationCombination::STATUS_LABELS.fetch(status, status).downcase}" }.join(', ')}"

      failed = combinations.reject { |combination| %w[passed pending].include?(combination.status) }
      return if failed.empty?

      io.puts
      io.puts "Details"
      failed.each do |combination|
        io.puts "##{combination.seq} #{combination.scenario_name} (#{combination.strategy}) — #{combination.status}"
        io.puts "  filters: #{combination.filters_summary}"
        io.puts "  error: #{combination.error_message}" if combination.error_message.present?
        Array(combination.diffs).first(DIFFS_SHOWN).each do |diff|
          io.puts "  #{diff['warning'] ? 'warning' : 'diff'} [#{diff['check']}] row #{diff['row'] || '-'}#{" (id #{diff['id']})" if diff['id']} #{diff['field']}: expected #{diff['expected']}, got #{diff['actual']}"
        end
        io.puts "  files: #{combination.artifacts_path}" if combination.artifacts_path.present?
        io.puts "  screenshot: #{combination.screenshot_path}" if combination.screenshot_path.present?
      end
    end

    private

    def combinations
      @combinations ||= @run.combinations.order(:seq).to_a
    end

    def scenario_json(combination)
      {
        "seq" => combination.seq,
        "group" => combination.group,
        "name" => combination.scenario_name,
        "scenario" => combination.scenario,
        "strategy" => combination.strategy,
        "filters" => combination.filters,
        "status" => combination.status,
        "failed_checks" => combination.failed_checks,
        "checks" => combination.checks,
        "diffs" => Array(combination.diffs).first(DIFFS_SHOWN),
        "rows" => combination.row_count,
        "totals_live" => combination.totals_live,
        "totals_saved" => combination.totals_saved,
        "fiq_version_name" => combination.fiq_version_name,
        "fiq_history_id" => combination.fiq_history_id,
        "error" => combination.error_message,
        "artifacts_path" => combination.artifacts_path,
        "screenshot_path" => combination.screenshot_path,
        "page_url" => combination.page_url
      }
    end
  end
end
