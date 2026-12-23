# frozen_string_literal: true

module FiqAutomation
  # Runs the scenario list (ScenarioGenerator) in FIQ on this computer. Each
  # scenario starts from a clean live screen on its criterion (row edits reset,
  # bulk back to 100%), applies its features, then checks:
  #
  #   live_export      the live screen against its Roll up and Each line exports
  #   expectations     rows show the bulk % and the row edits the scenario made
  #   version_export   the saved version's screen against its exports
  #   version_vs_live  the saved version against the live screen it was saved
  #                    from, row by row and on totals, same filters and criterion
  #
  # Signing in, the local-only guard, stop and resume, and "a save is never
  # tried twice" come from Runner. The scenario resets the signed-in FIQ user's
  # live row edits and bulk % for the group, so run it with a test user.
  class ScenarioRunner < Runner
    # Check name prefix => status, in the order a failure is reported.
    FAILURE_STATUSES = [
      [ "expectations", "expectation_failed" ],
      [ "version_vs_live", "version_mismatch" ],
      [ "version_export", "export_mismatch" ],
      [ "live_export", "export_mismatch" ]
    ].freeze

    ANCHOR_COLUMNS = {
      "hospitals" => "HOSPITAL_NAME",
      "departments" => "ADMINISTRATION_DEPARTMENT",
      "payors" => "BENEFIT PLAN NAME",
      "products" => "BRAND NAME"
    }.freeze

    private

    # ---- the list ---------------------------------------------------------

    def plan_combinations
      return if @run.combinations.exists?

      plans = {}
      quarter_ids = {}
      @run.groups.each_with_index do |group, index|
        progress("Reading filter options and the most common line for #{group} (#{index + 1}/#{@run.groups.size})")
        quarter_ids[group] = open_quarter(group)
        catalog = @screen.catalog
        anchor = anchor_from(ExportReader.read(@screen.download_export("individual")))
        plans[group] = ScenarioGenerator.new(catalog: catalog, anchor: anchor, strategies: @run.strategies, full: @run.full_criteria).call
      end

      store_scenarios(plans, quarter_ids)
    end

    # The hospital, department, payer and product of the most common line, so
    # filtering on all four still leaves rows. Ties go to the first in order.
    def anchor_from(export)
      counts = Hash.new(0)
      export.rows.each do |row|
        key = ANCHOR_COLUMNS.values.map { |header| row[header].to_s.strip }
        counts[key] += 1 if key.all?(&:present?)
      end
      best = counts.min_by { |key, count| [ -count, key.map(&:downcase) ] }
      best ? ANCHOR_COLUMNS.keys.zip(best.first).to_h : {}
    end

    def store_scenarios(plans, quarter_ids)
      now = Time.current
      rows = []
      tier_counts = {}
      seq = 0
      plans.each do |group, plan|
        tier_counts[group] = { "tiers" => plan.tiers, "catalog" => plan.catalog_sizes, "per_strategy" => plan.entries.size, "anchor" => plan.anchor }
        plan.entries.each do |entry|
          seq += 1
          rows << {
            run_id: @run.id, seq: seq, group: group, quarter: @run.quarter, strategy: entry.strategy,
            tier: entry.tier, filters: entry.filters, filter_count: entry.filter_count, scenario: entry.scenario,
            status: "pending", created_at: now, updated_at: now
          }
        end
      end

      FiqAutomationRun.transaction do
        rows.each_slice(500) { |slice| FiqAutomationCombination.insert_all!(slice) }
        @run.update!(quarter_ids: quarter_ids, tier_counts: tier_counts)
        @run.refresh_status_counts!
      end
    end

    # ---- one scenario -----------------------------------------------------

    def attempt(combination)
      @combination = combination
      @quarter_id = @run.quarter_ids.fetch(combination.group)
      @scenario = combination.scenario || {}
      @checks = []
      @captures = {}

      outcome = case @scenario["focus"]
                when nil then pairwise
                when "edit_under_filter_then_clear" then edit_under_filter_then_clear
                when "bulk_after_edit" then bulk_after_edit
                when "reset_row_edits" then reset_after_edit
                when "version_strategy_switch" then version_strategy_switch
                when "version_edit_resave" then version_edit_resave
                when "open_version_over_live_bulk" then open_version_over_live_bulk
                when "save_from_stale_tab" then save_from_stale_tab
                when "saved_list_by_quarter" then saved_list_by_quarter
                else raise Error, "Unknown scenario #{@scenario['focus'].inspect}."
                end
      return outcome if outcome

      conclude
    rescue NothingToEdit => e
      finish(combination, "not_applicable", error_message: "Skipped: #{e.message}", page_url: (@screen.current_url rescue nil))
      "not_applicable"
    ensure
      cleanup_version
    end

    def pairwise
      prepare_live
      apply_bulk if @scenario["bulk"] == "global"
      return filter_mismatch if apply_scenario_filters

      apply_bulk if @scenario["bulk"] == "filtered"
      edited = apply_scenario_edit

      live = capture("live")
      return skipped_empty(live) if live["rows"].empty?

      check_export("live_export", live)
      check(checks.expectations("expectations", screen: live, percent: @scenario["bulk_percent"], rows: edited))
      save_and_compare(live, filters: @combination.filters)
    end

    def edit_under_filter_then_clear
      prepare_live
      return filter_mismatch if apply_scenario_filters

      edited = apply_scenario_edit
      @screen.open_live(group: @combination.group, quarter_id: @quarter_id, strategy: @combination.strategy)
      live = capture("live")
      return skipped_empty(live) if live["rows"].empty?

      check_export("live_export", live)
      check(checks.expectations("expectations after clearing the filter", screen: live, rows: edited))
      save_and_compare(live, filters: blank_filters)
    end

    def bulk_after_edit
      prepare_live
      apply_bulk
      edited = apply_scenario_edit
      @screen.apply_bulk_percentage(@scenario["second_bulk_percent"])
      live = capture("live")
      return skipped_empty(live) if live["rows"].empty?

      check_export("live_export", live)
      check(checks.expectations("expectations", screen: live, percent: @scenario["second_bulk_percent"], rows: edited))
      save_and_compare(live, filters: @combination.filters)
    end

    def reset_after_edit
      prepare_live
      apply_bulk
      apply_scenario_edit
      @screen.reset_row_edits
      live = capture("live")
      return skipped_empty(live) if live["rows"].empty?

      check_export("live_export", live)
      check(checks.expectations("expectations after reset", screen: live, percent: @scenario["bulk_percent"]))
      save_and_compare(live, filters: @combination.filters)
    end

    def version_strategy_switch
      other = @scenario["switch_to"]
      prepare_live
      return filter_mismatch if apply_scenario_filters

      live = capture("live")
      return skipped_empty(live) if live["rows"].empty?

      check_export("live_export", live)
      @screen.choose_strategy(other)
      live_other = capture("live_#{other}")
      check_export("live_export #{other}", live_other)
      @screen.choose_strategy(@combination.strategy)

      saved = save_version or return @save_outcome

      # FIQ #3699: a version opened without a strategy in its address (the
      # saved-versions list, a bookmark) opens on the button it was saved on,
      # even when the live screen is on another button.
      @screen.open_live(group: @combination.group, quarter_id: @quarter_id, strategy: other)
      @screen.open_saved_by_address(group: @combination.group, quarter_id: @quarter_id, strategy: nil, filters: {},
                                    version_name: saved["version_name"], history_id: saved["history_id"])
      shown = (@screen.state["strategy"] || {})["form"]
      check(checks.version_strategy("expectations: the version opens on the button it was saved on",
                                    expected: @combination.strategy, shown: shown))

      open_version(saved, filters: @combination.filters, strategy: @combination.strategy)
      version = capture("version")
      check(checks.version_vs_live("version_vs_live", live: live, version: version))
      @screen.choose_strategy(other)
      version_other = capture("version_#{other}")
      check_export("version_export #{other}", version_other)
      check(checks.version_vs_live("version_vs_live #{other}", live: live_other, version: version_other))
      nil
    end

    def version_edit_resave
      prepare_live
      return filter_mismatch if apply_scenario_filters

      live = capture("live")
      return skipped_empty(live) if live["rows"].empty?

      check_export("live_export", live)
      saved = save_version or return @save_outcome
      open_version(saved, filters: @combination.filters, strategy: @combination.strategy)
      version = capture("version")
      check(checks.version_vs_live("version_vs_live", live: live, version: version))

      @screen_rows_before_edit = version["rows"]
      edit = @screen.edit_row(percent: @scenario["version_edit_percent"])
      note_edit(edit, "percent")
      resaved = @screen.resave_version
      @combination.flash_message = [ @combination.flash_message, resaved["flash"] ].compact.join(" | ")
      if resaved["history_id"].present? && resaved["history_id"] != @combination.fiq_history_id
        @extra_history_ids = [ resaved["history_id"] ]
      end
      open_version({ "version_name" => resaved["version_name"].presence || @combination.fiq_version_name,
                     "history_id" => resaved["history_id"].presence || @combination.fiq_history_id },
                   filters: @combination.filters, strategy: @combination.strategy)
      reopened = capture("version_resaved")
      check_export("version_export after resave", reopened)
      check(checks.expectations("expectations after resave", screen: reopened, rows: { edit["id"] => { "percent" => edit["percent"] } }))
      nil
    end

    def open_version_over_live_bulk
      prepare_live
      live = capture("live")
      return skipped_empty(live) if live["rows"].empty?

      saved = save_version or return @save_outcome
      @screen.open_live(group: @combination.group, quarter_id: @quarter_id, strategy: @combination.strategy)
      @screen.apply_bulk_percentage(@scenario["live_bulk_percent"])

      # FIQ #3699 item 6: the version opened by its address (a pasted link, a
      # reload) asks first and discards nothing.
      by_address = @screen.open_saved_by_address(group: @combination.group, quarter_id: @quarter_id,
                                                 strategy: @combination.strategy, filters: {},
                                                 version_name: saved["version_name"], history_id: saved["history_id"])
      check(checks.live_work_pending("expectations: a version opened by its address asks first",
                                     outcome: by_address, expect_text: "#{@scenario['live_bulk_percent']}% bulk percentage"))
      @screen.open_live(group: @combination.group, quarter_id: @quarter_id, strategy: @combination.strategy)
      kept = capture("live_after_address")
      check(checks.expectations("expectations: live bulk kept after the version was opened by its address",
                                screen: kept, percent: @scenario["live_bulk_percent"]))

      prompt = @screen.open_saved_from_list(saved["version_name"], discard: true)
      (@checks_notes ||= {})["leave_prompt_shown"] = prompt
      version = capture("version")
      check_export("version_export", version)
      check(checks.version_vs_live("version_vs_live (live bulk not carried in)", live: live, version: version))

      # Discard deletes the live work (FIQ 19255e4a, #3702): back on the live
      # screen every row is at 100%, not at the live bulk %.
      @screen.open_live(group: @combination.group, quarter_id: @quarter_id, strategy: @combination.strategy)
      back = capture("live_after_version")
      check(checks.expectations("expectations: live bulk discarded after opening the version", screen: back, percent: 100))

      # FIQ #3699 item 6: row edits alone are unsaved work too. The version
      # opened by its address asks first, names the row edit, and keeps it.
      edit = @screen.edit_row(percent: @scenario["live_row_edit_percent"])
      note_edit(edit, "percent")
      only_edit = @screen.open_saved_by_address(group: @combination.group, quarter_id: @quarter_id,
                                                strategy: @combination.strategy, filters: {},
                                                version_name: saved["version_name"], history_id: saved["history_id"])
      check(checks.live_work_pending("expectations: a version opened by its address asks first about a row edit",
                                     outcome: only_edit, expect_text: "1 row edit"))
      @screen.open_live(group: @combination.group, quarter_id: @quarter_id, strategy: @combination.strategy)
      kept = capture("live_after_address_row_edit")
      check(checks.expectations("expectations: live row edit kept after the version was opened by its address",
                                screen: kept, percent: 100, rows: { edit["id"] => { "percent" => edit["percent"] } }))
      nil
    end

    # FIQ #3699 item 5: tab A shows the live screen; tab B applies a bulk % and
    # a row edit. Save Version in tab A, not reloaded, must save nothing and ask
    # to reload. After the reload tab A shows tab B's work and saves it.
    def save_from_stale_tab
      prepare_live
      live = capture("live")
      return skipped_empty(live) if live["rows"].empty?

      edit = nil
      @screen.in_new_tab do
        @screen.open_live(group: @combination.group, quarter_id: @quarter_id, strategy: @combination.strategy)
        @screen.apply_bulk_percentage(@scenario["other_tab_bulk_percent"])
        @screen_rows_before_edit = @screen.capture_rows["rows"]
        edit = @screen.edit_row(percent: @scenario["other_tab_edit_percent"])
      end
      note_edit(edit, "percent")

      name = "#{FiqAutomation.version_name(run_id: @run.id, seq: @combination.seq, strategy: @combination.strategy)}-stale"
      stale = @screen.save_version(name: FiqAutomation::SAVE_NAME, version_name: name)
      @extra_history_ids = Array(@extra_history_ids) + [ stale["history_id"] ] if stale["history_id"].present?
      check(checks.save_refused("expectations: Save Version from the out-of-date tab is refused", saved: stale))

      # The refused save reloaded tab A. The other tab changes the row again, so
      # tab A is out of date once more, and its own row edit must be refused too.
      @screen.in_new_tab do
        @screen.open_live(group: @combination.group, quarter_id: @quarter_id, strategy: @combination.strategy)
        @screen.edit_row(percent: @scenario["other_tab_second_edit_percent"], row_id: edit["id"])
      end
      refused = @screen.edit_row_expecting_reload(row_id: edit["id"], percent: @scenario["stale_tab_edit_percent"])
      check(checks.change_refused("expectations: a row edit from the out-of-date tab is refused", outcome: refused))

      @screen.open_live(group: @combination.group, quarter_id: @quarter_id, strategy: @combination.strategy)
      reloaded = capture("live_after_reload")
      check(checks.expectations("expectations: the other tab's work after reload", screen: reloaded,
                                percent: @scenario["other_tab_bulk_percent"],
                                rows: { edit["id"] => { "percent" => @scenario["other_tab_second_edit_percent"] } }))
      check_export("live_export", reloaded)
      save_and_compare(reloaded, filters: {})
    end

    # FIQ #3801: View Saved lists only the versions saved for the quarter the
    # screen is on, under a "<quarter> versions" heading, and each version link
    # opens the version on the quarter it was saved in. A version saved on the
    # run's quarter is listed there and not on another quarter. The other
    # quarter is only read: nothing is saved or reset there.
    def saved_list_by_quarter
      prepare_live
      live = capture("live")
      return skipped_empty(live) if live["rows"].empty?

      check_export("live_export", live)
      saved = save_version or return @save_outcome
      @screen.open_live(group: @combination.group, quarter_id: @quarter_id, strategy: @combination.strategy)
      check(checks.saved_list_by_quarter("expectations: View Saved on #{@run.quarter}",
                                         list: @screen.saved_versions_list, quarter_name: @run.quarter,
                                         quarter_id: @quarter_id, version: saved, listed: true))

      other = @screen.quarter_options.find { |option| option["id"].present? && option["id"].to_s != @quarter_id.to_s }
      if other.nil?
        (@checks_notes ||= {})["other_quarter"] = "FIQ lists no other quarter for #{@combination.group}; only #{@run.quarter} was checked."
        return nil
      end

      (@checks_notes ||= {})["other_quarter"] = other["name"]
      @screen.open_live(group: @combination.group, quarter_id: other["id"], strategy: @combination.strategy)
      check(checks.saved_list_by_quarter("expectations: View Saved on #{other['name']}",
                                         list: @screen.saved_versions_list, quarter_name: other["name"],
                                         quarter_id: other["id"], version: saved, listed: false))
      nil
    end

    # ---- steps ------------------------------------------------------------

    # A clean live screen: the criterion, no filters, no row edits, bulk 100%.
    def prepare_live
      @screen.open_live(group: @combination.group, quarter_id: @quarter_id, strategy: @combination.strategy)
      @screen.ensure_strategy(@combination.strategy)
      @screen.reset_row_edits
      @screen.apply_bulk_percentage(100)
    end

    def apply_bulk
      @screen.apply_bulk_percentage(@scenario["bulk_percent"])
    end

    # Returns the problems found, or nil when the screen shows what was asked.
    def apply_scenario_filters
      @screen.apply_filters(@combination.filters, tier: @combination.tier)
      problems = filter_problems(@combination, @screen.state, @quarter_id)
      @filter_problems = problems
      problems.presence
    end

    def filter_mismatch
      finish(@combination, "filter_mismatch", error_message: @filter_problems.join(" "), page_url: @screen.current_url, screenshot: true)
    end

    # { row_id => { "percent" => 40 } } or { row_id => { "product" => "X" } }
    def apply_scenario_edit
      return {} unless %w[percent product].include?(@scenario["edit"])

      @screen_rows_before_edit = @screen.capture_rows["rows"]
      if @scenario["edit"] == "percent"
        edit = @screen.edit_row(percent: @scenario["edit_percent"])
        note_edit(edit, "percent")
        { edit["id"] => { "percent" => edit["percent"] } }
      else
        edit = @screen.edit_row(product: :other)
        note_edit(edit, "product")
        { edit["id"] => { "product" => edit["product"] } }
      end
    end

    def capture(label)
      screen = @screen.capture_rows
      screen["exports"] = {}
      @captures[label] = screen
      @combination.row_count ||= screen["rows"].size
      @combination.totals_live ||= totals_for_record(screen) if label == "live"
      @combination.totals_saved = totals_for_record(screen) if label.start_with?("version")
      screen
    end

    def check_export(name, screen)
      grouped_bytes = @screen.download_export("grouped")
      individual_bytes = @screen.download_export("individual")
      screen["exports"] = { "grouped" => grouped_bytes, "individual" => individual_bytes }
      check(checks.export_vs_screen(name, screen: screen, grouped: ExportReader.read(grouped_bytes), individual: ExportReader.read(individual_bytes)))
    end

    # Saves the live screen as a version, opens it with the same filters, and
    # checks it against the live capture and against its own export.
    def save_and_compare(live, filters:)
      saved = save_version or return @save_outcome
      open_version(saved, filters: filters, strategy: @combination.strategy)
      version = capture("version")
      check_export("version_export", version)
      check(checks.version_vs_live("version_vs_live", live: live, version: version))
      nil
    end

    # Returns the saved version, or nil with @save_outcome set to the status.
    def save_version
      name = FiqAutomation.version_name(run_id: @run.id, seq: @combination.seq, strategy: @combination.strategy)
      @combination.update!(save_attempted_at: Time.current, fiq_version_name: name)
      saved = @screen.save_version(name: FiqAutomation::SAVE_NAME, version_name: name)
      @combination.assign_attributes(flash_message: saved["flash"], page_url: saved["url"])
      if saved["history_id"].blank?
        @save_outcome = if saved["flash"].to_s.match?(DUPLICATE_FLASH)
                          finish(@combination, "duplicate_name", error_message: saved["flash"])
                        else
                          finish(@combination, "error", screenshot: true, error_message: "Save Version did not create a version. FIQ said: #{saved['flash'].presence || 'nothing'}.")
                        end
        return nil
      end

      @combination.assign_attributes(fiq_version_name: saved["version_name"].presence || name, fiq_history_id: saved["history_id"])
      @combination.update!(status: "saved") # the version exists now, even if a check below fails
      saved.merge("version_name" => @combination.fiq_version_name)
    end

    def open_version(saved, filters:, strategy:)
      @combination.page_url = @screen.open_saved(
        group: @combination.group, quarter_id: @quarter_id, strategy: strategy, filters: filters,
        version_name: saved["version_name"], history_id: saved["history_id"]
      )
    end

    def check(result)
      @checks << result
    end

    # Which rows the scenario edited, for the reproduction steps.
    def note_edit(edit, kind)
      row = Array(@screen_rows_before_edit).find { |r| r["id"].to_s == edit["id"].to_s }
      label = [ [ row&.dig("payer"), row&.dig("brand") ].compact.join(" · "), row&.dig("product") ].compact_blank.join(" → ").presence
      (@checks_notes ||= {})["edited_rows"] = Array(@checks_notes["edited_rows"]) +
                                               [ { "id" => edit["id"].to_s, "kind" => kind, "value" => edit[kind == "product" ? "product" : "percent"], "label" => label }.compact ]
    end

    def checks
      @checks_service ||= ScenarioChecks.new(row_tolerance: @run.row_tolerance, total_tolerance: @run.total_tolerance)
    end

    def skipped_empty(screen)
      @combination.row_count = 0
      finish(@combination, "skipped_empty", page_url: screen["url"])
    end

    # ---- result -----------------------------------------------------------

    # A scenario that stopped half way is an error even when its version was
    # already saved: "saved" would read as passed. What was captured is kept.
    def record_error(combination, error)
      combination.status = "error" if combination.status == "saved"
      write_artifacts if @captures.present?
      super
    end

    def conclude
      failing = @checks.reject(&:passed)
      status = "passed"
      FAILURE_STATUSES.each do |prefix, candidate|
        next unless failing.any? { |result| result.name.start_with?(prefix) }

        status = candidate
        break
      end

      @combination.checks = @checks.to_h { |result| [ result.name, result.summary ] }.merge(@checks_notes.to_h)
      all_diffs = @checks.flat_map(&:diffs)
      warnings = @checks.flat_map(&:warnings).map { |warning| warning.merge("warning" => true) }
      @combination.diffs = (all_diffs.first(ScenarioChecks::MAX_DIFFS) + warnings.first(10))
      message = failing.map { |result| "#{result.name}: #{result.diffs.size} difference#{'s' unless result.diffs.size == 1}" }.join("; ")
      write_artifacts if status != "passed"
      finish(@combination, status, error_message: message.presence, screenshot: status != "passed")
    end

    # Captures and exports of a failed scenario, kept in OG's storage (never in
    # git) for the person checking the failure.
    def write_artifacts
      dir = File.join(@screenshot_dir, "scenario_#{@combination.seq}")
      FileUtils.mkdir_p(dir)
      @captures.each do |label, screen|
        slug = label.parameterize(separator: "_")
        File.write(File.join(dir, "#{slug}_screen.json"), JSON.pretty_generate(screen.except("exports")))
        screen["exports"].to_h.each do |mode, bytes|
          File.binwrite(File.join(dir, "#{slug}_export_#{mode}.xlsx"), bytes)
        end
      end
      @combination.artifacts_path = Pathname.new(dir).relative_path_from(Rails.root).to_s
    rescue StandardError
      nil
    end

    def totals_for_record(screen)
      totals = screen["totals"] || {}
      FiqAutomationCombination::COMPARED_TOTALS.to_h { |key| [ key, FiqAutomation.decimal_string(FiqAutomation.parse_money(totals[key])) ] }
                                               .merge("visible_rows" => screen["rows"].size, "records_total" => screen["records_total"])
    end

    def blank_filters
      FiqAutomation::FILTER_KEYS.index_with { [] }
    end

    # Deletes the versions this scenario saved, when the run asked for it.
    def cleanup_version
      return unless @run.cleanup_versions
      return if @combination.nil? || @combination.fiq_history_id.blank?

      ([ @combination.fiq_history_id ] + Array(@extra_history_ids)).uniq.each { |id| @screen.delete_version(id) }
      @combination.update_columns(checks: (@combination.checks || {}).merge("version_deleted" => true))
    rescue StandardError => e
      @combination.update_columns(error_message: [ @combination.error_message, "The version could not be deleted: #{safe_message(e)}" ].compact.join(" "))
    ensure
      @extra_history_ids = nil
      @checks_notes = nil
      @screen_rows_before_edit = nil
    end
  end
end
