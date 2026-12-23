# frozen_string_literal: true

module FiqAutomation
  # Builds the short scenario list for one drug group. Trying every
  # combination of the screen's features is thousands of runs; most bugs come
  # from two features interacting, so the list covers every PAIR of values of
  # these factors at least once (pairwise testing):
  #
  #   criteria  highest_margin, percent_margin, low_cost
  #   filters   none, hospital, product, payer, department, two filters, all four
  #   bulk %    none, global (before filtering), filtered (after filtering)
  #   row edit  none, percentage, product
  #
  # The 7 x 3 filter/bulk grid gives 21 rows. The edit and the criterion are
  # (bulk + filter) mod 3 and (bulk + 2 * filter) mod 3, an orthogonal layout in
  # which every pair of the four factors appears together. With full: true each
  # row runs once per criterion instead (63 rows).
  #
  # FOCUSED scenarios follow: sequences that have broken before and that a
  # pairwise row can not express (edit under a filter then clear it, bulk after
  # an edit, reset row edits, criteria switch on a saved version, edit and
  # resave a version, open a version over live bulk work, a save from an
  # out-of-date tab, View Saved listing only the screen's quarter).
  #
  # Filter values come from the anchor: the hospital, department, payer and
  # product of the most common line in the group, so the four-filter scenario
  # still has rows. The same catalog, anchor and strategies always give the
  # same list.
  class ScenarioGenerator
    FILTER_LEVELS = [
      [ "none", [] ],
      [ "hospital", %w[hospitals] ],
      [ "product", %w[products] ],
      [ "payer", %w[payors] ],
      [ "department", %w[departments] ],
      [ "two_filters", %w[hospitals payors] ],
      [ "all_four", %w[hospitals departments payors products] ]
    ].freeze

    TIERS = %w[pairwise focused].freeze

    BULK_LEVELS = %w[none global filtered].freeze
    EDIT_LEVELS = %w[none percent product].freeze

    FOCUSED = %w[
      edit_under_filter_then_clear
      bulk_after_edit
      reset_row_edits
      version_strategy_switch
      version_edit_resave
      open_version_over_live_bulk
      save_from_stale_tab
      saved_list_by_quarter
    ].freeze

    Entry = Struct.new(:tier, :filters, :filter_count, :strategy, :scenario, keyword_init: true)
    Result = Struct.new(:entries, :tiers, :catalog_sizes, :anchor, keyword_init: true)

    def initialize(catalog:, anchor:, strategies:, full: false, focused: true)
      @catalog = FiqAutomation::FILTER_KEYS.index_with { |key| Array((catalog || {})[key] || (catalog || {})[key.to_sym]).map(&:to_s) }
      @anchor = resolve_anchor((anchor || {}).to_h.stringify_keys)
      @strategies = Array(strategies).map(&:to_s) & FiqAutomation::STRATEGIES.keys
      raise ArgumentError, "at least one known strategy is needed" if @strategies.empty?

      @full = full
      @focused = focused
    end

    def call
      pairwise = pairwise_entries
      focused = @focused ? focused_entries : []
      Result.new(
        entries: pairwise + focused,
        tiers: {
          "pairwise" => { "planned" => pairwise.size, "generated" => pairwise.size, "cut" => 0 },
          "focused" => { "planned" => focused.size, "generated" => focused.size, "cut" => 0 }
        },
        catalog_sizes: @catalog.transform_values(&:size),
        anchor: @anchor
      )
    end

    private

    # An anchor value the filter panel does not list is replaced by the panel's
    # first value, so a filter is never applied with a value FIQ can not tick.
    # Products are listed as "brand;generic;package_size-N"; the anchor brand
    # picks the first option of that brand.
    def resolve_anchor(raw)
      FiqAutomation::FILTER_KEYS.index_with do |key|
        options = @catalog[key]
        wanted = raw[key].to_s
        match = if key == "products"
                  options.find { |option| option == wanted } || options.find { |option| option.split(";").first.to_s.casecmp?(wanted) }
                else
                  options.find { |option| option.squish.casecmp?(wanted.squish) }
                end
        match || options.first
      end
    end

    def levels
      @levels ||= FILTER_LEVELS.filter_map do |name, keys|
        usable = keys.select { |key| @anchor[key].present? }
        next if keys.any? && usable.empty?

        [ name, filters_for(usable) ]
      end.uniq { |_name, filters| filters }
    end

    def filters_for(keys)
      FiqAutomation::FILTER_KEYS.index_with { |key| keys.include?(key) ? [ @anchor[key] ] : [] }
    end

    def level(name)
      levels.find { |level_name, _filters| level_name == name } || levels.first
    end

    def pairwise_entries
      seq = 0
      levels.each_with_index.flat_map do |(level_name, filters), f|
        BULK_LEVELS.each_with_index.flat_map do |bulk, b|
          edit = EDIT_LEVELS[(b + f) % 3]
          strategies = @full ? @strategies : [ @strategies[((b + 2 * f) % 3) % @strategies.size] ]
          seq += 1
          strategies.map do |strategy|
            scenario = {
              "kind" => "pairwise",
              "name" => format("P%02d %s, bulk %s, edit %s", seq, level_name.tr("_", " "), bulk, edit),
              "filter_level" => level_name,
              "bulk" => bulk,
              "bulk_percent" => bulk_percent(bulk),
              "edit" => edit,
              "edit_percent" => edit == "none" ? nil : FiqAutomation::ROW_EDIT_PERCENT
            }.compact
            entry("pairwise", filters, strategy, scenario)
          end
        end
      end
    end

    def bulk_percent(bulk)
      case bulk
      when "global" then FiqAutomation::GLOBAL_BULK_PERCENT
      when "filtered" then FiqAutomation::FILTERED_BULK_PERCENT
      end
    end

    def focused_entries
      main = @strategies.first
      other = (FiqAutomation::STRATEGIES.keys - [ main ]).find { |key| key == "low_cost" } || (FiqAutomation::STRATEGIES.keys - [ main ]).first
      FOCUSED.map do |name|
        filter_level, extra = focused_shape(name, other)
        _level_name, filters = level(filter_level)
        entry("focused", filters, main, { "kind" => "focused", "name" => "F #{name.tr('_', ' ')}", "focus" => name, "filter_level" => filter_level }.merge(extra))
      end
    end

    def focused_shape(name, other)
      case name
      when "edit_under_filter_then_clear"
        [ "payer", { "edit" => "percent", "edit_percent" => FiqAutomation::ROW_EDIT_PERCENT } ]
      when "bulk_after_edit"
        [ "none", { "bulk" => "global", "bulk_percent" => FiqAutomation::FILTERED_BULK_PERCENT, "second_bulk_percent" => FiqAutomation::SECOND_BULK_PERCENT,
                    "edit" => "percent", "edit_percent" => FiqAutomation::ROW_EDIT_PERCENT } ]
      when "reset_row_edits"
        [ "none", { "bulk" => "global", "bulk_percent" => FiqAutomation::FILTERED_BULK_PERCENT, "edit" => "percent", "edit_percent" => FiqAutomation::ROW_EDIT_PERCENT } ]
      when "version_strategy_switch"
        [ "two_filters", { "switch_to" => other } ]
      when "version_edit_resave"
        [ "product", { "version_edit_percent" => FiqAutomation::VERSION_EDIT_PERCENT } ]
      when "open_version_over_live_bulk"
        [ "none", { "live_bulk_percent" => FiqAutomation::LIVE_BULK_BEFORE_VERSION,
                    "live_row_edit_percent" => FiqAutomation::LIVE_ROW_EDIT_BEFORE_VERSION } ]
      when "save_from_stale_tab"
        [ "none", { "other_tab_bulk_percent" => FiqAutomation::OTHER_TAB_BULK_PERCENT,
                    "other_tab_edit_percent" => FiqAutomation::OTHER_TAB_EDIT_PERCENT,
                    "other_tab_second_edit_percent" => FiqAutomation::OTHER_TAB_SECOND_EDIT_PERCENT,
                    "stale_tab_edit_percent" => FiqAutomation::STALE_TAB_EDIT_PERCENT } ]
      when "saved_list_by_quarter"
        [ "none", {} ]
      end
    end

    def entry(tier, filters, strategy, scenario)
      Entry.new(tier: tier, filters: filters, filter_count: filters.count { |_key, values| values.any? }, strategy: strategy, scenario: scenario)
    end
  end
end
