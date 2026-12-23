# frozen_string_literal: true

module FiqAutomation
  # Turns a scenario run into words a person can act on, without any AI:
  #
  #   * what a scenario did ("Payer filter · bulk 60% after filtering · edit
  #     one row's product")
  #   * what a check means and which values differed
  #   * the steps to reproduce the scenario by hand in FIQ
  #   * findings: failed scenarios grouped by the same differences, so ten
  #     scenarios failing on one row read as one problem, not ten
  class ScenarioExplainer
    CHECK_LABELS = {
      "live_export" => "Live screen vs its export",
      "expectations" => "Bulk % and row edits show on the rows",
      "version_export" => "Saved version vs its export",
      "version_vs_live" => "Saved version vs live screen"
    }.freeze

    CHECK_ORDER = %w[live_export expectations version_export version_vs_live].freeze

    # What the "expected" and "actual" values of a check are.
    CHECK_SIDES = {
      "live_export" => [ "Live screen", "Export" ],
      "version_export" => [ "Saved version screen", "Export" ],
      "version_vs_live" => [ "Live screen", "Saved version" ],
      "expectations" => [ "Expected", "Screen shows" ]
    }.freeze

    FIELD_LABELS = {
      "payer" => "Payer", "brand" => "Prior quarter product", "product" => "Preferred product", "units" => "Units",
      "percent" => "Conv. %", "cost_diff" => "Cost impact", "margin_diff" => "Margin impact", "row" => "Row",
      "row count" => "Row count", "pages" => "Pages", "TOTAL row" => "TOTAL row",
      "total_units" => "Total units", "total_purchase_cost" => "Total purchase cost", "total_margin" => "Total margin",
      "blended_conversion_cost_diff" => "Total cost impact", "blended_conversion_margin_diff" => "Total margin impact",
      "TOTAL UNITS" => "Export TOTAL units", "TOTAL PRODUCT COST" => "Export TOTAL product cost", "TOTAL MARGIN" => "Export TOTAL margin",
      "BLENDED CONVERSION COST DIFFERENCE" => "Export TOTAL cost impact", "BLENDED CONVERSION MARGIN DIFFERENCE" => "Export TOTAL margin impact"
    }.freeze

    MONEY_FIELDS = %w[cost_diff margin_diff total_purchase_cost total_margin blended_conversion_cost_diff blended_conversion_margin_diff
                      TOTAL\ PRODUCT\ COST TOTAL\ MARGIN BLENDED\ CONVERSION\ COST\ DIFFERENCE BLENDED\ CONVERSION\ MARGIN\ DIFFERENCE].freeze

    FOCUSED_DESCRIPTIONS = {
      "edit_under_filter_then_clear" => "Edit a row while a payer filter is on, then clear the filter",
      "bulk_after_edit" => "Bulk %, edit one row, then a second bulk %",
      "reset_row_edits" => "Bulk %, edit one row, then Reset row edits",
      "version_strategy_switch" => "Save a version, then switch its conversion criterion",
      "version_edit_resave" => "Edit a row on a saved version and Resave it",
      "open_version_over_live_bulk" => "Open a saved version while the live screen has a bulk %: by its address it asks first; from the list, Discard, then back to live",
      "save_from_stale_tab" => "Save Version and a row edit from a tab another tab changed: both refused, then saved after a reload",
      "saved_list_by_quarter" => "View Saved lists only the screen's quarter, under a quarter heading"
    }.freeze

    FILTER_NAMES = { "hospitals" => "Hospital", "departments" => "Administration department", "payors" => "Payer", "products" => "Product" }.freeze

    Finding = Struct.new(:key, :check, :title, :severity, :differences, :combinations, keyword_init: true) do
      def scenario_count = combinations.size
      def example = combinations.first
    end

    def initialize(run)
      @run = run
    end

    def self.check_family(name)
      CHECK_ORDER.find { |family| name.to_s.start_with?(family) } || name.to_s
    end

    def self.check_label(name)
      family = check_family(name)
      rest = name.to_s.delete_prefix(family).strip
      rest = "(#{rest})" if rest.present? && !rest.start_with?("(")
      [ CHECK_LABELS.fetch(family, name.to_s.humanize), rest.presence ].compact.join(" ")
    end

    def self.field_label(field)
      FIELD_LABELS.fetch(field.to_s, field.to_s.humanize)
    end

    # "live \"15.67\"" => "15.67"; "screen \"$1.00\"" => "$1.00"
    def self.clean_value(text)
      text.to_s.sub(/\A(live|version|screen|export|Roll up|Each line)\s+/i, "").delete('"')
    end

    # ---- one scenario -----------------------------------------------------

    def description(combination)
      scenario = combination.scenario || {}
      return FOCUSED_DESCRIPTIONS.fetch(scenario["focus"], scenario["name"].to_s) if scenario["focus"]

      [ filter_phrase(combination), bulk_phrase(scenario), edit_phrase(scenario) ].join(" · ")
    end

    def filters_text(combination)
      parts = FiqAutomation::FILTER_KEYS.filter_map do |key|
        values = combination.filter_values(key)
        "#{FILTER_NAMES[key]}: #{values.map { |value| display_filter_value(key, value) }.join(', ')}" if values.any?
      end
      parts.presence&.join(" · ") || "No filters"
    end

    # One sentence per failed check: what differed, in words.
    def failure_sentences(combination)
      diffs = Array(combination.diffs).reject { |diff| diff["warning"] }
      combination.failed_checks.map do |name|
        own = diffs.select { |diff| diff["check"] == name }
        rows = own.reject { |diff| diff["row"] == "TOTAL" || diff["row"].nil? }
        totals = own.select { |diff| diff["row"] == "TOTAL" }
        other = own.select { |diff| diff["row"].nil? }
        parts = []
        if rows.any?
          fields = rows.map { |diff| self.class.field_label(diff["field"]) }.uniq.join(", ")
          parts << "#{fields} on #{rows.map { |diff| diff['id'] || diff['row'] }.uniq.size} row#{'s' unless rows.map { |diff| diff['id'] || diff['row'] }.uniq.size == 1}"
        end
        parts << totals.map { |diff| self.class.field_label(diff["field"]) }.uniq.join(", ") if totals.any?
        parts.concat(other.map { |diff| "#{self.class.field_label(diff['field'])}: #{diff['expected']} vs #{diff['actual']}" })
        "#{self.class.check_label(name)}: #{parts.join('; ').presence || 'differences'} differ."
      end
    end

    def fiq_url(combination)
      quarter_id = (@run.quarter_ids || {})[combination.group]
      query = { group: combination.group, quarter: quarter_id, strategy: combination.strategy }.compact_blank
      filters = FiqAutomation::FILTER_KEYS.to_h { |key| [ FiqAutomation::Selenium::UtilizationScreen::CHECKBOX_NAMES.fetch(key).delete_suffix("[]"), combination.filter_values(key) ] }
                                         .reject { |_name, values| values.empty? }
      "#{@run.base_url}/utilization_reports?#{Rack::Utils.build_nested_query(query.merge(filters))}"
    end

    # The steps a person follows in FIQ to see what the scenario saw.
    def steps(combination)
      scenario = combination.scenario || {}
      criterion = FiqAutomation::STRATEGY_LABELS.fetch(combination.strategy, combination.strategy)
      edit = Array((combination.checks || {})["edited_rows"]).first
      steps = []
      steps << "In FIQ (#{@run.base_url}) open Utilization Reports for #{combination.group}, #{combination.quarter}."
      steps << "Choose the conversion criterion \"#{criterion}\"."
      steps << "Start clean: Conversion % → Reset row edits, then Conversion % → Default to 100% → Apply."

      case scenario["focus"]
      when nil
        steps << bulk_step(scenario["bulk_percent"], "before filtering") if scenario["bulk"] == "global"
        steps << filter_step(combination) if filtered?(combination)
        steps << bulk_step(scenario["bulk_percent"], "with the filter on, so it applies to the filtered rows") if scenario["bulk"] == "filtered"
        steps << edit_step(edit, scenario) if %w[percent product].include?(scenario["edit"])
        steps.concat(compare_steps(filters_kept: true))
      when "edit_under_filter_then_clear"
        steps << filter_step(combination)
        steps << edit_step(edit, scenario)
        steps << "Clear the filters (open Utilization Reports again without filters, same criterion)."
        steps << "Check the edited row still shows #{scenario['edit_percent']}%."
        steps.concat(compare_steps(filters_kept: false))
      when "bulk_after_edit"
        steps << bulk_step(scenario["bulk_percent"], "on all rows")
        steps << edit_step(edit, scenario)
        steps << bulk_step(scenario["second_bulk_percent"], "again")
        steps << "Check every row shows #{scenario['second_bulk_percent']}% except the edited row, which keeps #{scenario['edit_percent']}%."
        steps.concat(compare_steps(filters_kept: true))
      when "reset_row_edits"
        steps << bulk_step(scenario["bulk_percent"], "on all rows")
        steps << edit_step(edit, scenario)
        steps << "Conversion % → Reset row edits → OK."
        steps << "Check every row, including the edited one, shows #{scenario['bulk_percent']}%."
        steps.concat(compare_steps(filters_kept: true))
      when "version_strategy_switch"
        other = FiqAutomation::STRATEGY_LABELS.fetch(scenario["switch_to"], scenario["switch_to"])
        steps << filter_step(combination)
        steps << "Note the rows and totals; switch to \"#{other}\" and note them too; switch back to \"#{criterion}\"."
        steps << "Save Version, then open it with the same filters and compare it with the live screen."
        steps << "On the saved version switch to \"#{other}\": it must match the live screen's \"#{other}\" values, and its export must match it."
      when "version_edit_resave"
        steps << filter_step(combination)
        steps << "Save Version and open it with the same filters."
        steps << (edit ? "On the version, set Conv. % of row #{edit_row_name(edit)} to #{scenario['version_edit_percent']}%." : "On the version, set one row's Conv. % to #{scenario['version_edit_percent']}%.")
        steps << "Resave, open the version again, and check the row keeps #{scenario['version_edit_percent']}% on the screen and in both exports."
      when "open_version_over_live_bulk"
        steps << "Save Version (no bulk %, no filters)."
        steps << "Back on the live screen apply Conversion % → Custom #{scenario['live_bulk_percent']}% → Apply."
        steps << "Open the saved version by its address (as a pasted link or a reload): FIQ must show \"You have unsaved work on the live screen\" naming the #{scenario['live_bulk_percent']}%, and open nothing."
        steps << "Go back to the live screen: every row must still show #{scenario['live_bulk_percent']}%."
        steps << "Open the saved version from Saved versions; FIQ asks about the unsaved live work: press Discard."
        steps << "The version must show its saved values (not #{scenario['live_bulk_percent']}%) and its export must match it."
        steps << "Go back to the live screen: Discard removed the live #{scenario['live_bulk_percent']}%, so every row must show 100%."
        steps << "Set one row's Conv. % to #{scenario['live_row_edit_percent']}% (no bulk %), then open the saved version by its address: FIQ must show the \"unsaved work\" page naming 1 row edit, and open nothing."
        steps << "Go back to the live screen: that row must still show #{scenario['live_row_edit_percent']}%."
      when "save_from_stale_tab"
        steps << "Open the live screen in tab A (100%, no row edits) and leave it open."
        steps << "In a second tab, open the same screen, apply Conversion % → Custom #{scenario['other_tab_bulk_percent']}% → Apply, and set one row's Conv. % to #{scenario['other_tab_edit_percent']}%."
        steps << "Back in tab A, without reloading, Save Version: FIQ must save nothing and say the live work changed in another tab or window."
        steps << "In the second tab again, set the same row's Conv. % to #{scenario['other_tab_second_edit_percent']}%."
        steps << "Back in tab A, without reloading, set that row's Conv. % to #{scenario['stale_tab_edit_percent']}%: FIQ must make no edit, reload the page and say the change was not made."
        steps << "Tab A must then show #{scenario['other_tab_bulk_percent']}% and the #{scenario['other_tab_second_edit_percent']}% row. Save Version, then compare the version with the live screen and its export."
      when "saved_list_by_quarter"
        steps << "Save Version on the run's quarter (no bulk %, no filters)."
        steps << "Open View Saved: it must start with \"<quarter> versions\" for that quarter, list the new version, and every version link must open on that quarter."
        steps << "Switch the live screen to another quarter and open View Saved: the heading must name that quarter, the new version must not be listed, and every link must open on that quarter."
      end
      steps
    end

    # ---- findings ---------------------------------------------------------

    # Failed scenarios grouped by the differences they share. The key is the
    # set of (check, row, field) the scenario failed on.
    def findings
      failed = combinations.select { |combination| FiqAutomationCombination::FAILED_SCENARIO_STATUSES.include?(combination.status) || combination.status == "error" }
      groups = failed.group_by { |combination| signature(combination) }
      groups.map do |key, members|
        example = members.first
        differences = Array(example.diffs).reject { |diff| diff["warning"] }
        family = key == "error" ? "error" : self.class.check_family(differences.first&.dig("check"))
        Finding.new(
          key: Digest::SHA1.hexdigest(key.to_s)[0, 10],
          check: family,
          title: finding_title(example, differences, family),
          severity: severity(differences, example),
          differences: differences,
          combinations: members
        )
      end.sort_by { |finding| [ severity_rank(finding.severity), -finding.scenario_count ] }
    end

    def combinations
      @combinations ||= @run.combinations.order(:seq).to_a
    end

    private

    def signature(combination)
      return "error" if combination.status == "error"

      Array(combination.diffs).reject { |diff| diff["warning"] }
                              .map { |diff| [ self.class.check_family(diff["check"]), diff["id"] || diff["row"], diff["field"] ] }
                              .uniq.sort.inspect
    end

    def finding_title(example, differences, family)
      return "Scenarios stopped with an error: #{example.error_message.to_s.truncate(120)}" if family == "error"

      rows = differences.reject { |diff| diff["row"] == "TOTAL" || diff["row"].nil? }
      totals = differences.select { |diff| diff["row"] == "TOTAL" }
      parts = []
      if rows.any?
        named = rows.map { |diff| diff["label"].presence || "row #{diff['id'] || diff['row']}" }.uniq
        fields = rows.map { |diff| self.class.field_label(diff["field"]) }.uniq
        parts << "#{fields.join(', ')} differ on #{named.size == 1 ? named.first : "#{named.size} rows"}"
      end
      parts << "#{totals.map { |diff| self.class.field_label(diff['field']) }.uniq.join(', ')} differ" if totals.any?
      checks = differences.map { |diff| self.class.check_label(self.class.check_family(diff["check"])) }.uniq
      "#{checks.join(' and ')}: #{parts.join('; ')}"
    end

    # high: money differs; medium: a shown value (%, units, product) or a row
    # is missing; low: only row counts or pages.
    def severity(differences, example)
      return "high" if example.status == "error"
      return "high" if differences.any? { |diff| MONEY_FIELDS.include?(diff["field"]) }
      return "medium" if differences.any? { |diff| %w[percent units product payer brand row].include?(diff["field"]) }

      "low"
    end

    def severity_rank(severity)
      { "high" => 0, "medium" => 1, "low" => 2 }.fetch(severity, 3)
    end

    def filter_phrase(combination)
      keys = FiqAutomation::FILTER_KEYS.select { |key| combination.filter_values(key).any? }
      case keys.size
      when 0 then "No filters"
      when 1 then "#{FILTER_NAMES[keys.first]} filter"
      when FiqAutomation::FILTER_KEYS.size then "All four filters"
      else "#{keys.map { |key| FILTER_NAMES[key] }.join(' + ')} filters"
      end
    end

    def bulk_phrase(scenario)
      case scenario["bulk"]
      when "global" then "bulk #{scenario['bulk_percent']}% on all rows"
      when "filtered" then "bulk #{scenario['bulk_percent']}% after filtering"
      else "no bulk %"
      end
    end

    def edit_phrase(scenario)
      case scenario["edit"]
      when "percent" then "edit one row to #{scenario['edit_percent']}%"
      when "product" then "edit one row's product"
      else "no row edit"
      end
    end

    def display_filter_value(key, value)
      key == "products" ? value.to_s.split(";").first.to_s : value.to_s
    end

    def filtered?(combination)
      FiqAutomation::FILTER_KEYS.any? { |key| combination.filter_values(key).any? }
    end

    def filter_step(combination)
      "Filters → tick #{filters_text(combination)} → Apply."
    end

    def bulk_step(percent, how)
      "Conversion % → Custom #{percent}% → Apply (#{how})."
    end

    def edit_step(edit, scenario)
      if scenario["edit"] == "product" || edit&.dig("kind") == "product"
        edit ? "In row #{edit_row_name(edit)}, change the preferred product to \"#{edit['value']}\"." : "In the first row with a preferred product, choose another product."
      else
        percent = scenario["edit_percent"] || edit&.dig("value")
        edit ? "In row #{edit_row_name(edit)}, set Conv. % to #{percent}%." : "In the first row with a preferred product, set Conv. % to #{percent}%."
      end
    end

    def edit_row_name(edit)
      [ edit["label"].presence, "(row id #{edit['id']})" ].compact.join(" ")
    end

    def compare_steps(filters_kept:)
      [
        "Export → Roll up, and Export → Each line. Compare every page of the screen with the Roll up export row by row, and the totals with the TOTAL rows.",
        "Save Version, then open it from Saved versions#{filters_kept ? ' with the same filters' : ''}. Compare it with the live screen and with its own export."
      ]
    end
  end
end
