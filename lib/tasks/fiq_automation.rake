# frozen_string_literal: true

namespace :fiq_automation do
  desc "List the FIQ combinations without saving anything. " \
       "TEAM=147 GROUPS='Pegfilgrastim' QUARTER='Quarter 3 2026' SEED=1 MAX=300 STRATEGIES=highest_margin,percent_margin,low_cost"
  task dry_run: :environment do
    team_id = ENV.fetch("TEAM", "147")
    fiq = FiqAutomation.environment_for(team_id)
    fiq.credentials
    abort "A FIQ run is already in progress." if FiqAutomationRun.in_progress?

    run = FiqAutomationRun.create!(
      team_id: team_id,
      base_url: fiq.base_url,
      status: :pending,
      visible: false,
      dry_run: true,
      groups: ENV.fetch("GROUPS", FiqAutomation::DEFAULT_GROUPS.join(",")).split(",").map(&:squish).compact_blank,
      quarter: ENV.fetch("QUARTER", "Quarter 3 2026"),
      strategies: ENV.fetch("STRATEGIES", FiqAutomation::STRATEGIES.keys.join(",")).split(",").map(&:squish),
      seed: ENV.fetch("SEED", "1"),
      max_combinations: ENV.fetch("MAX", FiqAutomation::DEFAULT_MAX_COMBINATIONS.to_s),
      progress_message: "Queued"
    )

    FiqAutomation::Runner.new(run).call
    run.reload
    puts "Run ##{run.id}: #{run.status}. #{run.progress_message}"
    abort run.error_message.to_s if run.failed?

    puts "Seed #{run.seed}, max #{run.max_combinations} per group and conversion criterion, #{run.quarter}"
    run.tier_counts.each do |group, info|
      puts
      puts "#{group}: #{FiqAutomation::FILTER_KEYS.map { |key| "#{info['catalog'][key]} #{key}" }.join(', ')}"
      puts format("  %-15s %8s %10s %8s", "tier", "planned", "generated", "cut")
      FiqAutomation::CombinationGenerator::TIERS.each do |tier|
        counts = info["tiers"].fetch(tier)
        puts format("  %-15s %8d %10d %8d", tier, counts["planned"], counts["generated"], counts["cut"])
      end
      puts format("  %-15s %8s %10d", "per criterion", "", info["per_strategy"])
    end
    puts
    puts "Combinations stored for the run: #{run.status_counts.values.sum} (#{run.strategies.join(', ')}). Nothing was saved in FIQ."
  end

  desc "Run the scenario checks in the foreground (export vs screen, version vs live). " \
       "TEAM=147 GROUPS='Pegfilgrastim' QUARTER='Quarter 3 2026' STRATEGIES=highest_margin,percent_margin,low_cost " \
       "FULL=0 (1 = every pairwise row on every criterion) CLEANUP=0 (1 = delete the versions it saves; by default they are kept) " \
       "ROW_TOL=0.02 TOTAL_TOL=1 VISIBLE=0 DRY_RUN=0 RESUME=<run id>"
  task scenarios: :environment do
    truthy = ->(name, default) { ActiveModel::Type::Boolean.new.cast(ENV.fetch(name, default)) }
    abort "A FIQ run is already in progress." if FiqAutomationRun.in_progress?

    if ENV["RESUME"].present?
      run = FiqAutomationRun.find(ENV["RESUME"])
      abort "Run ##{run.id} has no pending scenarios to resume." unless run.scenarios? && run.resumable?
      run.update!(status: :pending, stop_requested: false, error_message: nil, finished_at: nil, progress_message: "Resuming")
    else
      team_id = ENV.fetch("TEAM", "147")
      fiq = FiqAutomation.environment_for(team_id)
      fiq.credentials
      run = FiqAutomationRun.create!(
        team_id: team_id,
        base_url: fiq.base_url,
        mode: "scenarios",
        status: :pending,
        visible: truthy.call("VISIBLE", "0"),
        dry_run: truthy.call("DRY_RUN", "0"),
        full_criteria: truthy.call("FULL", "0"),
        cleanup_versions: truthy.call("CLEANUP", "0"),
        row_tolerance: ENV.fetch("ROW_TOL", "0.02"),
        total_tolerance: ENV.fetch("TOTAL_TOL", "1"),
        groups: ENV.fetch("GROUPS", FiqAutomation::DEFAULT_GROUPS.join(",")).split(",").map(&:squish).compact_blank,
        quarter: ENV.fetch("QUARTER", "Quarter 3 2026"),
        strategies: ENV.fetch("STRATEGIES", FiqAutomation::STRATEGIES.keys.join(",")).split(",").map(&:squish),
        seed: 1,
        max_combinations: FiqAutomation::MAX_COMBINATIONS_LIMIT,
        progress_message: "Queued"
      )
    end

    puts "Run ##{run.id}: scenarios for #{run.groups.join(', ')}, #{run.quarter}, on #{run.base_url}"
    FiqAutomation::ScenarioRunner.new(run).call
    run.reload
    FiqAutomation::ScenarioReport.new(run).print($stdout)
    abort run.error_message.to_s if run.failed?
    exit 1 if FiqAutomation::ScenarioReport.new(run).findings?
  end

  desc "AI review of a finished scenario run's failures (names masked before sending). RUN=<id>"
  task review: :environment do
    run = FiqAutomationRun.find(ENV.fetch("RUN"))
    abort "Run ##{run.id} is not a finished scenario run." unless run.scenarios? && run.finished?

    review = FiqAutomation::AiReview.new(run).call
    puts "AI review of run ##{run.id}: #{review['status']}#{" (#{review['model']})" if review['model']}"
    puts review["error"] if review["error"]
    puts review["overview"] if review["overview"]
    abort if %w[failed unavailable].include?(review["status"])
  end

  desc "Print a run's scenario results. RUN=<id> FORMAT=text|json"
  task report: :environment do
    run = FiqAutomationRun.find(ENV.fetch("RUN") { FiqAutomationRun.order(:id).last&.id })
    report = FiqAutomation::ScenarioReport.new(run)
    ENV["FORMAT"] == "json" ? puts(JSON.pretty_generate(report.as_json)) : report.print($stdout)
  end
end
