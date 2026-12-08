# frozen_string_literal: true

require "set"

module FiqAutomation
  # Builds the filter combinations to save for one drug group. The same seed and
  # the same catalog always give the same list in the same order.
  #
  # Every possible subset is not feasible (7 hospitals, 12 departments, 46 payors
  # and 6 products is 2^71 subsets), so the list is built in tiers, in this
  # order, and stops at max_combinations:
  #
  #   baseline       no filters
  #   one_value      one filter, one value, for every value of every filter
  #   two_values     one filter, two values: every pair, except payors, which
  #                  get a seeded sample of pairs
  #   select_all     one filter with Select All, which must match the baseline
  #   two_filters    two filters active, 1 or 2 values each (seeded sample)
  #   three_filters  three filters active, 1 or 2 values each (seeded sample)
  #   four_filters   all four filters, 1 or 2 values each (seeded sample)
  class CombinationGenerator
    TIERS = %w[baseline one_value two_values select_all two_filters three_filters four_filters].freeze

    DEFAULT_SAMPLES = {
      payor_pairs: 50,
      two_filters: 40,
      three_filters: 25,
      four_filters: 15
    }.freeze

    Entry = Struct.new(:tier, :filters, :filter_count, keyword_init: true)
    Result = Struct.new(:entries, :tiers, :catalog_sizes, keyword_init: true)

    SAMPLED_TIERS = { "two_filters" => 2, "three_filters" => 3, "four_filters" => 4 }.freeze

    def initialize(catalog:, seed:, max_combinations: FiqAutomation::DEFAULT_MAX_COMBINATIONS, samples: {}, include_all_four: true)
      @seed = Integer(seed)
      @max = Integer(max_combinations)
      raise ArgumentError, "max_combinations must be positive" unless @max.positive?

      @samples = DEFAULT_SAMPLES.merge(samples.to_h.symbolize_keys)
      @include_all_four = include_all_four
      @catalog = normalize(catalog)
      @positions = @catalog.transform_values { |values| values.each_with_index.to_h }
    end

    def call
      planned = TIERS.index_with { |tier| build_tier(tier) }
      entries = []
      tiers = {}
      TIERS.each do |tier|
        list = planned.fetch(tier)
        room = [ @max - entries.size, 0 ].max
        kept = list.first(room)
        entries.concat(kept)
        tiers[tier] = { "planned" => list.size, "generated" => kept.size, "cut" => list.size - kept.size }
      end
      Result.new(entries: entries, tiers: tiers, catalog_sizes: @catalog.transform_values(&:size))
    end

    private

    def normalize(catalog)
      source = (catalog || {}).to_h.stringify_keys
      FiqAutomation::FILTER_KEYS.index_with do |key|
        Array(source[key]).map(&:to_s).reject(&:empty?).uniq.sort_by { |value| [ value.downcase, value ] }
      end
    end

    def build_tier(tier)
      case tier
      when "baseline" then [ entry(tier, blank_filters) ]
      when "one_value" then one_value_entries
      when "two_values" then two_value_entries
      when "select_all" then select_all_entries
      when *SAMPLED_TIERS.keys then sampled_entries(tier)
      end
    end

    def blank_filters
      FiqAutomation::FILTER_KEYS.index_with { [] }
    end

    def entry(tier, filters)
      Entry.new(tier: tier, filters: filters, filter_count: filters.count { |_key, values| values.any? })
    end

    def active_keys
      FiqAutomation::FILTER_KEYS.select { |key| @catalog[key].any? }
    end

    def one_value_entries
      active_keys.flat_map do |key|
        @catalog[key].map { |value| entry("one_value", blank_filters.merge(key => [ value ])) }
      end
    end

    def two_value_entries
      active_keys.flat_map do |key|
        pairs = key == "payors" ? sample_pairs(@catalog[key], @samples[:payor_pairs], rng_for("two_values")) : @catalog[key].combination(2).to_a
        pairs.map { |pair| entry("two_values", blank_filters.merge(key => pair)) }
      end
    end

    def select_all_entries
      active_keys.map { |key| entry("select_all", blank_filters.merge(key => @catalog[key].dup)) }
    end

    def sampled_entries(tier)
      count = SAMPLED_TIERS.fetch(tier)
      return [] if tier == "four_filters" && !@include_all_four

      size = @samples[tier.to_sym].to_i
      key_sets = active_keys.combination(count).to_a
      return [] if size <= 0 || key_sets.empty?

      rng = rng_for(tier)
      seen = Set.new
      entries = []
      attempts = 0
      while entries.size < size && attempts < size * 50
        keys = key_sets[attempts % key_sets.size]
        attempts += 1
        filters = blank_filters
        keys.each { |key| filters[key] = pick_values(key, rng) }
        next unless seen.add?(filters.values)

        entries << entry(tier, filters)
      end
      entries
    end

    # One or two values of a filter, kept in catalog order.
    def pick_values(key, rng)
      values = @catalog[key]
      take = [ 1 + rng.rand(2), values.size ].min
      values.sample(take, random: rng).sort_by { |value| @positions[key].fetch(value) }
    end

    # Seeded pairs without building every pair. Takes all of them when the
    # sample is at least as big as the pair count.
    def sample_pairs(values, size, rng)
      total = values.size * (values.size - 1) / 2
      return values.combination(2).to_a if size >= total

      seen = Set.new
      while seen.size < size
        a = rng.rand(values.size)
        b = rng.rand(values.size)
        next if a == b

        seen << [ [ a, b ].min, [ a, b ].max ]
      end
      seen.to_a.sort.map { |a, b| [ values[a], values[b] ] }
    end

    # Each tier has its own generator, so a bigger sample in one tier does not
    # change the combinations picked in another.
    def rng_for(tier)
      Random.new(@seed + (TIERS.index(tier) + 1) * 1_000_003)
    end
  end
end
