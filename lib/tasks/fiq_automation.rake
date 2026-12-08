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
end
