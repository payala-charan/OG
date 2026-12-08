# frozen_string_literal: true

require "sidekiq/api"

# Checks Cost Analytics grand totals against the Margin Report for one FAT
# environment. Both screens are read-only; the only form submitted is login.
module CostAnalyticsValidation
  class Error < StandardError; end
  class MissingReportError < Error; end
  class EmptyReportError < Error; end

  ENVIRONMENTS = %w[staging production].freeze
  CHARGE_CLASS = "Outpatient"

  # Six Cost Analytics tables, in screen order. Each grand total has a baseline
  # and a comparator value, which is the twelve Margin Report figures per group.
  METRICS = [
    { key: "total_units", label: "Total Units Used", cost: /\Atotal units\z/i, margin: /\Atotal units used\b/i },
    { key: "drug_spend", label: "Drug Spend", cost: /\Atotal product cost\z/i, margin: /\Adrug spend\b/i },
    { key: "product_cost_per_unit", label: "Product Cost Per Unit", cost: /\Aproduct cost per unit\z/i, margin: /\Aproduct cost per unit\b/i },
    { key: "total_margin", label: "Total Margin", cost: /\Atotal margin\z/i, margin: /\Atotal margin\b/i },
    { key: "margin_per_unit", label: "Margin Per Unit", cost: /\Amargin per unit\z/i, margin: /\Amargin per unit\b/i },
    { key: "margin_percent", label: "Margin as % of Drug Cost", cost: /\Amargin as a percentage of cost\z/i, margin: /\Amargin as % of drug cost\b/i }
  ].freeze

  # Margin Report prints whole dollars and whole percents. Cost Analytics keeps
  # cents. A total still aligns when it rounds to the Margin Report figure.
  ROUNDING_NOTE = "Margin Report shows whole dollars and whole percents. Cost Analytics grand totals align when they round to that displayed number (half-up or half-even)."

  Group = Struct.new(:name, :metrics, :url, keyword_init: true)

  def self.storage_dir
    Rails.root.join(ENV.fetch("COST_ANALYTICS_VALIDATIONS_DIR", "app/validations/Cost Analytics"))
  end

  # "Quarter 2 2026" and "Q2 2026" become the same token used in Margin Report headers.
  def self.quarter_token(label)
    label.to_s.downcase.gsub(/[[:space:]]+/, " ").strip.sub(/\Aquarter\s+(\d)\b/, 'q\1')
  end

  def self.worker_running?
    Sidekiq::ProcessSet.new.size.positive?
  rescue StandardError
    false
  end
end
