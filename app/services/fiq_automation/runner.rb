# frozen_string_literal: true

module FiqAutomation
  # Signs in to FIQ on this computer, lists every combination to save, then saves
  # them one after another in a single Selenium session.
  #
  # The list is written to OG's database before anything is saved, so a stopped
  # or failed run resumes from the pending rows and never saves a row twice.
  class Runner
    # Stop the run when this many combinations in a row fail. FIQ is probably
    # down or the screen changed, and every further try would only add noise.
    MAX_CONSECUTIVE_ERRORS = 5

    FATAL_ERRORS = [
      FatValidation::AuthenticationError,
      ::Selenium::WebDriver::Error::InvalidSessionIdError,
      ::Selenium::WebDriver::Error::NoSuchWindowError
    ].freeze

    DUPLICATE_FLASH = /already exists|already taken|taken by one of your team/i

    class Aborted < Error; end

    def initialize(run, browser: nil, screen_factory: nil, screenshot_dir: nil)
      @run = run
      @browser = browser || FatValidation::Selenium::SeleniumRunner.new(visible: run.visible)
      @screen_factory = screen_factory || ->(driver, base_url) { Selenium::UtilizationScreen.new(driver, base_url: base_url) }
      @screenshot_dir = screenshot_dir || Rails.root.join("storage", "fiq_automation", "run_#{run.id}")
      @consecutive_errors = 0
    end

    def call
      # Checked before anything else, so a wrong address never reaches the browser.
      fiq = FiqAutomation.environment_for(@run.team_id)
      @base_url = FiqAutomation.assert_local_url!(@run.base_url)
      raise ConfigurationError, "The stored FIQ address no longer matches the configured one." unless @base_url == fiq.base_url
      return unless mark_running

      driver = @browser.start
      FatValidation::Selenium::AuthenticationHandler.new(driver, fiq).login
      @screen = @screen_factory.call(driver, @base_url)

      plan_combinations
      save_combinations unless @run.dry_run
      finish!
    rescue StandardError => e
      fail!(e)
    ensure
      @browser.quit
    end

    private

    # ---- the list ---------------------------------------------------------

    def plan_combinations
      return if @run.combinations.exists?

      plans = {}
      quarter_ids = {}
      @run.groups.each_with_index do |group, index|
        progress("Reading filter options for #{group} (#{index + 1}/#{@run.groups.size})")
        quarter_ids[group] = open_quarter(group)
        plans[group] = CombinationGenerator.new(
          catalog: @screen.catalog, seed: @run.seed, max_combinations: @run.max_combinations
        ).call
      end

      store_plan(plans, quarter_ids)
    end

    # Opens the group on the chosen quarter. The URL holds the accounting period
    # id, so the id is read from the "Select period" panel, never guessed.
    def open_quarter(group)
      @screen.open_live(group: group)
      options = @screen.quarter_options
      match = options.find { |option| option["name"].to_s.squish.casecmp?(@run.quarter.squish) }
      if match.nil? || match["id"].blank?
        listed = options.map { |option| option["name"] }.join(", ").presence || "none"
        raise Error, "FIQ does not list #{@run.quarter} for #{group}. Quarters listed: #{listed}."
      end

      @screen.open_live(group: group, quarter_id: match["id"])
      active = @screen.quarter_options.find { |option| option["active"] }
      unless active && active["id"].to_s == match["id"].to_s
        raise Error, "FIQ did not open #{@run.quarter} for #{group}."
      end

      match["id"].to_s
    end

    def store_plan(plans, quarter_ids)
      now = Time.current
      rows = []
      tier_counts = {}
      seq = 0
      plans.each do |group, plan|
        tier_counts[group] = {
          "tiers" => plan.tiers,
          "catalog" => plan.catalog_sizes,
          "per_strategy" => plan.entries.size
        }
        @run.strategies.each do |strategy|
          plan.entries.each do |entry|
            seq += 1
            rows << {
              run_id: @run.id, seq: seq, group: group, quarter: @run.quarter, strategy: strategy,
              tier: entry.tier, filters: entry.filters, filter_count: entry.filter_count,
              status: "pending", created_at: now, updated_at: now
            }
          end
        end
      end

      FiqAutomationRun.transaction do
        rows.each_slice(500) { |slice| FiqAutomationCombination.insert_all!(slice) }
        @run.update!(quarter_ids: quarter_ids, tier_counts: tier_counts)
        @run.refresh_status_counts!
      end
    end

    # ---- the saves --------------------------------------------------------

    def save_combinations
      ids = @run.combinations.pending.order(:seq).pluck(:id)
      total = @run.combinations.count
      ids.each do |id|
        break if stop_requested?

        combination = @run.combinations.find(id)
        next unless combination.pending?

        if combination.save_attempted_at
          unresolved(combination)
        else
          progress("Combination #{combination.seq}/#{total}: #{combination.group}, #{FiqAutomation::STRATEGY_LABELS[combination.strategy]}, #{combination.tier.humanize.downcase}")
          process(combination)
        end
        @run.refresh_status_counts!
        raise Aborted, "Stopped after #{MAX_CONSECUTIVE_ERRORS} errors in a row. Resume the run once FIQ is working." if @consecutive_errors >= MAX_CONSECUTIVE_ERRORS
      end
    end

    # A save was started on an earlier try but its result was not recorded. It
    # may exist in FIQ, so it is never saved again.
    def unresolved(combination)
      combination.update!(
        status: "error", finished_at: Time.current,
        error_message: "A save was started earlier but its result was not recorded. Look for version #{combination.fiq_version_name} in FIQ before saving this combination again."
      )
    end

    def process(combination)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      combination.update!(started_at: Time.current, error_message: nil)
      outcome = attempt(combination)
      @consecutive_errors = outcome == "error" ? @consecutive_errors + 1 : 0
    rescue *FATAL_ERRORS
      raise
    rescue StandardError => e
      record_error(combination, e)
      @consecutive_errors += 1
    ensure
      combination.update!(duration_ms: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round, finished_at: Time.current)
    end

    def attempt(combination)
      quarter_id = @run.quarter_ids.fetch(combination.group)
      filters = combination.filters

      @screen.open_live(group: combination.group, quarter_id: quarter_id)
      @screen.choose_strategy(combination.strategy)
      @screen.apply_filters(filters, tier: combination.tier)

      problems = filter_problems(combination, @screen.state, quarter_id)
      if problems.any?
        return finish(combination, "filter_mismatch", error_message: problems.join(" "), page_url: @screen.current_url, screenshot: true)
      end

      live = @screen.totals
      combination.assign_attributes(totals_live: live, row_count: live["records_total"] || live["visible_rows"])
      if live["visible_rows"].zero? && live["records_total"].to_i.zero?
        return finish(combination, "skipped_empty", page_url: @screen.current_url)
      end

      save(combination, live, quarter_id)
    end

    def save(combination, live, quarter_id)
      version_name = FiqAutomation.version_name(run_id: @run.id, seq: combination.seq, strategy: combination.strategy)
      # Written before the click so a crash can never lead to a second save.
      combination.update!(save_attempted_at: Time.current, fiq_version_name: version_name)

      saved = @screen.save_version(name: FiqAutomation::SAVE_NAME, version_name: version_name)
      combination.assign_attributes(flash_message: saved["flash"], page_url: saved["url"])

      if saved["history_id"].blank?
        return finish(combination, "duplicate_name", error_message: saved["flash"]) if saved["flash"].to_s.match?(DUPLICATE_FLASH)

        return finish(combination, "error", screenshot: true,
                                             error_message: "Save Version did not create a version. FIQ said: #{saved['flash'].presence || 'nothing'}.")
      end

      combination.assign_attributes(fiq_version_name: saved["version_name"].presence || version_name, fiq_history_id: saved["history_id"])
      combination.update!(status: "saved") # the version exists now, even if the checks below fail
      compare_saved(combination, live, quarter_id)
    end

    # Step 8: open the saved version with the same filters and read the totals again.
    def compare_saved(combination, live, quarter_id)
      combination.page_url = @screen.open_saved(
        group: combination.group, quarter_id: quarter_id, strategy: combination.strategy,
        filters: combination.filters, version_name: combination.fiq_version_name, history_id: combination.fiq_history_id
      )
      combination.totals_saved = @screen.totals

      unless FiqAutomationCombination.totals_equal?(live, combination.totals_saved)
        return finish(combination, "totals_mismatch", error_message: "The saved version shows different totals than the live screen.")
      end

      note = select_all_difference(combination, live)
      return finish(combination, "totals_mismatch", error_message: note) if note

      finish(combination, "saved")
    rescue StandardError => e
      # The version was created; only the re-read failed.
      raise if FATAL_ERRORS.any? { |klass| e.is_a?(klass) }

      finish(combination, "totals_mismatch", screenshot: true,
                                             error_message: "The version was saved, but it could not be reopened to compare totals: #{safe_message(e)}")
    end

    # Select All on one filter must show the same totals as no filter at all.
    def select_all_difference(combination, live)
      return unless combination.tier == "select_all"

      baseline = @run.combinations.find_by(group: combination.group, strategy: combination.strategy, tier: "baseline")
      return if baseline.nil? || baseline.totals_live.nil?
      return if FiqAutomationCombination.totals_equal?(baseline.totals_live, live)

      "Select All gave different totals than the baseline for #{combination.strategy}."
    end

    def filter_problems(combination, state, quarter_id)
      problems = []
      FiqAutomation::FILTER_KEYS.each do |key|
        expected = combination.filter_values(key).sort
        name = Selenium::UtilizationScreen::CHECKBOX_NAMES.fetch(key)
        { "the URL" => state.dig("url", key), "the ticked boxes" => state.dig("checked", key), "the Save Version form" => state.dig("save_form", key) }.each do |where, actual|
          next if actual.nil? # no Save Version form to read
          next if actual.sort == expected

          problems << "#{name} in #{where} is #{actual.inspect}, expected #{expected.inspect}."
        end
      end

      strategy = state["strategy"] || {}
      { "the URL" => strategy["url"], "the conversion panel" => strategy["form"], "the Save Version form" => strategy["save_form"] }.each do |where, actual|
        next if actual == combination.strategy

        problems << "strategy in #{where} is #{actual.inspect}, expected #{combination.strategy.inspect}."
      end

      problems << "group is #{state['group'].inspect}, expected #{combination.group.inspect}." unless state["group"] == combination.group
      problems << "quarter id is #{state['quarter'].inspect}, expected #{quarter_id.inspect}." unless state["quarter"].to_s == quarter_id.to_s
      problems << "the screen is a saved version (#{state['version_name']}), not the live screen." if state["version_name"].present?
      problems << "the Save Version button is not shown." unless state["has_save_button"]
      problems
    end

    def finish(combination, status, error_message: nil, page_url: nil, screenshot: false)
      combination.status = status
      combination.error_message = error_message if error_message
      combination.page_url = page_url if page_url
      capture_screenshot(combination) if screenshot
      combination.save!
      status
    end

    def record_error(combination, error)
      combination.status = "error" unless combination.status == "saved" || combination.status == "totals_mismatch"
      message = safe_message(error)
      if combination.save_attempted_at && combination.fiq_history_id.blank?
        message += " The save may have gone through; look for version #{combination.fiq_version_name} in FIQ."
      end
      combination.error_message = message
      combination.page_url = begin
        @screen.current_url
      rescue StandardError
        combination.page_url
      end
      capture_screenshot(combination)
      combination.save!
    end

    def capture_screenshot(combination)
      png = @screen.screenshot_png
      return if png.blank?

      FileUtils.mkdir_p(@screenshot_dir)
      path = File.join(@screenshot_dir, "combination_#{combination.seq}.png")
      File.binwrite(path, png)
      combination.screenshot_path = Pathname.new(path).relative_path_from(Rails.root).to_s
    rescue StandardError
      nil
    end

    # ---- the run ----------------------------------------------------------

    def stop_requested?
      @run.reload.stop_requested?
    end

    def mark_running
      @run.with_lock do
        next false unless @run.pending?

        @run.update!(status: :running, started_at: @run.started_at || Time.current, finished_at: nil, error_message: nil, progress_message: "Opening FIQ on #{@run.base_url}")
        true
      end
    end

    def finish!
      counts = @run.refresh_status_counts!
      pending = counts["pending"].to_i
      if @run.dry_run
        @run.update!(status: :completed, finished_at: Time.current, progress_message: "Dry run: #{counts.values.sum} combinations listed. Nothing was saved.")
      elsif @run.stop_requested? && pending.positive?
        @run.update!(status: :stopped, finished_at: Time.current, progress_message: "Stopped with #{pending} combinations still pending.")
      else
        @run.update!(status: :completed, finished_at: Time.current, progress_message: "Finished #{counts.values.sum} combinations.")
      end
    end

    def fail!(error)
      @run.reload.with_lock do
        # Not update!: a run that failed because it is invalid must still be marked failed.
        @run.update_columns(
          status: FiqAutomationRun.statuses.fetch("failed"),
          error_message: @run.error_message.presence || safe_message(error),
          progress_message: "Failed",
          finished_at: Time.current,
          updated_at: Time.current
        )
      end
      @run.refresh_status_counts!
      Rails.logger.error("[FiqAutomation] run=#{@run.id} failed: #{error.class.name}")
    end

    def progress(message)
      @run.update_column(:progress_message, message) unless @run.reload.finished?
    end

    def safe_message(error)
      text = "#{error.class.name.demodulize}: #{error.message}"
      (FatValidation::FatEnvironment.secret_values + [ ENV["FIQ_AUTOMATION_PASSWORD"] ]).compact_blank.each { |secret| text = text.gsub(secret, "[filtered]") }
      text.truncate(500)
    end
  end
end
