# frozen_string_literal: true

module FiqAutomation
  module Selenium
    # Page actions for FIQ's Utilization Reports screen. Everything that knows a
    # selector lives here, so the rest of the automation never touches the page.
    #
    # FIQ changes the page in two ways: Turbo/soft navigation swaps the screen
    # without a full load, and Save Version posts a form and redirects. In both
    # cases the page is marked before the click and the action waits for the mark
    # to disappear, so a result is never read from the page that was just left.
    class UtilizationScreen
      CHECKBOX_NAMES = {
        "hospitals" => "filtered_sites[]",
        "departments" => "administration_departments[]",
        "payors" => "payor_name[]",
        "products" => "extracted_brand_name[]"
      }.freeze

      SELECT_ALL_IDS = {
        "hospitals" => "select_all_hospitals",
        "departments" => "select_all_administration_departments",
        "payors" => "select_all_payors",
        "products" => "select_all_products"
      }.freeze

      MARK_SCRIPT = <<~'JS'
        const rail = document.getElementById('uc-rail');
        if (rail) rail.dataset.ozMarker = '1';
        return !!rail;
      JS

      # True once the page that was marked has been replaced by a new one.
      REPLACED_SCRIPT = <<~'JS'
        if (document.readyState !== 'complete') return false;
        if (window.ucUtilizationSoftNavInFlight) return false;
        const rail = document.getElementById('uc-rail');
        return !(rail && rail.dataset.ozMarker);
      JS

      # True when a replaced page is the finished Utilization Reports screen.
      READY_SCRIPT = <<~'JS'
        if (document.readyState !== 'complete') return false;
        if (window.ucUtilizationSoftNavInFlight) return false;
        const rail = document.getElementById('uc-rail');
        if (!rail || rail.dataset.ozMarker) return false;
        if (document.querySelector('.uc-conversion-card--loading')) return false;
        const processing = document.getElementById('processingCard');
        if (processing && !processing.classList.contains('hidden')) return false;
        return !!document.getElementById('strategyForm') && !!document.querySelector('.uc-totals-float-anchor');
      JS

      QUARTERS_SCRIPT = <<~'JS'
        const norm = (value) => (value || '').replace(/\s+/g, ' ').trim();
        return [...document.querySelectorAll('#monthFilterDropdown a.uc-quarter-option')].map((link) => {
          const url = new URL(link.href, window.location.origin);
          return {
            name: norm(link.textContent),
            id: url.searchParams.get('quarter'),
            active: link.classList.contains('uc-quarter-option--active')
          };
        });
      JS

      CATALOG_SCRIPT = <<~'JS'
        const names = arguments[0];
        const result = {};
        Object.keys(names).forEach((key) => {
          const seen = [];
          document.querySelectorAll('input[type="checkbox"]').forEach((box) => {
            if (box.name === names[key] && !seen.includes(box.value)) seen.push(box.value);
          });
          result[key] = seen;
        });
        return result;
      JS

      FIND_CHECKBOX_SCRIPT = <<~'JS'
        const [name, value] = arguments;
        return [...document.querySelectorAll('input[type="checkbox"]')].find((box) => box.name === name && box.value === value) || null;
      JS

      # What the page says is selected: URL, ticked boxes, the hidden fields of
      # the Save Version form and the active strategy.
      STATE_SCRIPT = <<~'JS'
        const names = arguments[0];
        const params = new URL(window.location.href).searchParams;
        const unique = (list) => [...new Set(list)].sort();
        const saveForm = document.getElementById('save-version-dropdown');
        const result = { url: {}, checked: {}, save_form: {} };
        Object.keys(names).forEach((key) => {
          const name = names[key];
          result.url[key] = unique(params.getAll(name));
          result.checked[key] = unique([...document.querySelectorAll('input[type="checkbox"]')]
            .filter((box) => box.name === name && box.checked).map((box) => box.value));
          result.save_form[key] = saveForm
            ? unique([...saveForm.querySelectorAll('input[type="hidden"]')].filter((input) => input.name === name).map((input) => input.value))
            : null;
        });
        const strategyForm = document.getElementById('strategyForm');
        const saveStrategy = saveForm ? saveForm.querySelector('input[name="strategy"]') : null;
        result.strategy = {
          url: params.get('strategy'),
          form: strategyForm ? (strategyForm.dataset.initialStrategy || '') : null,
          save_form: saveStrategy ? saveStrategy.value : null
        };
        result.group = params.get('group');
        result.quarter = params.get('quarter');
        result.version_name = params.get('version_name');
        result.history_id = params.get('history_id');
        result.href = window.location.href;
        result.has_save_button = !!document.getElementById('save-version-btn');
        return result;
      JS

      TOTALS_SCRIPT = <<~'JS'
        const norm = (value) => (value || '').replace(/\s+/g, ' ').trim();
        const anchor = document.querySelector('.uc-totals-float-anchor');
        const inAnchor = (selector) => {
          const node = anchor ? anchor.querySelector(selector) : null;
          return node ? norm(node.textContent) : null;
        };
        const text = (selector) => {
          const node = document.querySelector(selector);
          return node ? norm(node.textContent) : null;
        };
        const rows = [...document.querySelectorAll('.uc-conversion-table-wrap tbody tr')]
          .filter((row) => !row.classList.contains('uc-compare-row'));
        const summary = text('.uc-pagination-summary');
        const match = summary ? summary.match(/of\s+([\d,]+)\s+records/i) : null;
        return {
          has_anchor: !!anchor,
          total_units: inAnchor('th.total_units .bold-black'),
          blended_conversion_cost_diff: inAnchor('.blended_conversion_cost_diff'),
          blended_conversion_margin_diff: inAnchor('.conversion_blended_margin_diff'),
          total_purchase_cost: text('.cost-dose-total'),
          total_margin: text('.margin-dose-total'),
          visible_rows: rows.length,
          records_total: match ? parseInt(match[1].replace(/,/g, ''), 10) : null
        };
      JS

      FLASH_SCRIPT = <<~'JS'
        return {
          href: window.location.href,
          ready: document.readyState === 'complete',
          flash: [...document.querySelectorAll('[data-controller="flash"]')]
            .map((node) => (node.textContent || '').replace(/\s+/g, ' ').trim()).filter(Boolean).join(' | ')
        };
      JS

      attr_reader :base_url

      def initialize(driver, base_url:, wait_seconds: 60)
        @driver = driver
        @base_url = base_url.to_s.chomp("/")
        @wait_seconds = wait_seconds
      end

      # Step 1: the live screen, with no version and no filters.
      def open_live(group:, quarter_id: nil)
        navigate(live_url(group: group, quarter_id: quarter_id))
        wait_ready("The Utilization Reports screen for #{group} did not finish loading.")
      end

      def live_url(group:, quarter_id: nil)
        "#{@base_url}/utilization_reports?#{{ group: group, quarter: quarter_id }.compact_blank.to_query}"
      end

      # [{ "name" => "Quarter 3 2026", "id" => "123", "active" => true }, ...]
      def quarter_options
        Array(@driver.execute_script(QUARTERS_SCRIPT))
      end

      def catalog
        @driver.execute_script(CATALOG_SCRIPT, CHECKBOX_NAMES)
      end

      # Step 2: pick the conversion criterion. A card click already applies it;
      # when the page does not move, Apply is pressed.
      def choose_strategy(strategy)
        card = find_element(css: %(#strategyForm [data-strategy="#{strategy}"]), what: "the #{strategy} conversion button")
        mark_page
        click(card)
        unless wait_replaced(timeout: 4)
          apply = find_element(css: "#strategySubmitBtn", what: "the conversion Apply button")
          click(apply) if apply.enabled?
        end
        wait_ready("FIQ did not finish applying the #{strategy} conversion criterion.", timeout: [ @wait_seconds, 180 ].max)
      end

      # Step 3: tick the values and press Apply. Nothing to do for the baseline.
      def apply_filters(filters, tier:)
        wanted = FiqAutomation::FILTER_KEYS.select { |key| Array(filters[key]).any? }
        return if wanted.empty?

        open_filter_drawer
        wanted.each do |key|
          if tier == "select_all"
            tick_select_all(key)
          else
            Array(filters[key]).each { |value| tick(key, value) }
          end
        end
        mark_page
        click(find_element(css: ".uc-conversion-filter-submit", what: "the filter Apply button"))
        wait_ready("FIQ did not finish applying the filters.")
      end

      def state
        @driver.execute_script(STATE_SCRIPT, CHECKBOX_NAMES)
      end

      # Counts and totals as displayed. Missing values stay nil, never zero.
      def totals
        raw = @driver.execute_script(TOTALS_SCRIPT)
        values = FiqAutomationCombination::COMPARED_TOTALS.to_h do |key|
          [ key, FiqAutomation.decimal_string(FiqAutomation.parse_money(raw[key])) ]
        end
        values.merge(
          "visible_rows" => raw["visible_rows"].to_i,
          "records_total" => raw["records_total"],
          "raw" => raw.slice(*FiqAutomationCombination::COMPARED_TOTALS)
        )
      end

      # Step 7: Save Version. Returns the redirect URL, flash text, version name
      # and history id. A refused name comes back with a flash and no history id.
      def save_version(name:, version_name:)
        click(find_element(css: "#save-version-btn", what: "the Save Version button"))
        open_save_dropdown
        fill("#save-version-dropdown input[name=\"name\"]", name)
        fill("#save-version-dropdown input[name=\"version_name\"]", version_name)
        submit = find_element(css: "#save-version-dropdown button[type=\"submit\"]", what: "the Save button")
        mark_page
        click(submit)
        unless wait_replaced(timeout: @wait_seconds)
          raise ScreenError, "FIQ did not respond to Save Version."
        end

        outcome = @driver.execute_script(FLASH_SCRIPT)
        params = query_params(outcome["href"])
        {
          "url" => outcome["href"],
          "flash" => outcome["flash"].presence,
          "history_id" => params["history_id"].presence,
          "version_name" => params["version_name"].presence
        }
      end

      # Step 8: open the saved version with the same filters.
      def open_saved(group:, quarter_id:, strategy:, filters:, version_name:, history_id:)
        query = { group: group, quarter: quarter_id, version_name: version_name, history_id: history_id, strategy: strategy }.compact_blank
        array_query = FiqAutomation::FILTER_KEYS.to_h { |key| [ CHECKBOX_NAMES.fetch(key).delete_suffix("[]"), Array(filters[key]) ] }
                                                .reject { |_name, values| values.empty? }
        url = "#{@base_url}/utilization_reports?#{Rack::Utils.build_nested_query(query.merge(array_query))}"
        navigate(url)
        wait_ready("The saved version #{version_name} did not finish loading.")
        url
      end

      def current_url
        @driver.current_url.to_s
      end

      def screenshot_png
        @driver.screenshot_as(:png)
      rescue StandardError
        nil
      end

      private

      def navigate(url)
        @driver.navigate.to(url)
      rescue ::Selenium::WebDriver::Error::UnexpectedAlertOpenError
        @driver.switch_to.alert.accept
        @driver.navigate.to(url)
      end

      def mark_page
        @driver.execute_script(MARK_SCRIPT)
      end

      def wait_replaced(timeout:)
        wait(timeout: timeout) { script_true?(REPLACED_SCRIPT) }
        true
      rescue ::Selenium::WebDriver::Error::TimeoutError
        false
      end

      def wait_ready(message, timeout: @wait_seconds)
        wait(timeout: timeout) do
          guard_path!
          script_true?(READY_SCRIPT)
        end
      rescue ::Selenium::WebDriver::Error::TimeoutError
        raise ScreenError, message
      end

      def wait(timeout:, &block)
        ::Selenium::WebDriver::Wait.new(timeout: timeout, interval: 0.25).until(&block)
      end

      # A page that is unloading can not run scripts; that just means "not yet".
      def script_true?(script)
        @driver.execute_script(script) == true
      rescue ::Selenium::WebDriver::Error::WebDriverError
        false
      end

      def guard_path!
        path = URI.parse(@driver.current_url.to_s).path.to_s
        return if path.blank? || path == "/utilization_reports" || path == "/update_utilization_versions"
        raise FatValidation::AuthenticationError, "FIQ login was lost; it asked for /login." if path == "/login"

        raise ScreenError, "Stopped because FIQ is on #{path}, not Utilization Reports."
      rescue URI::InvalidURIError
        raise ScreenError, "Stopped because the FIQ page URL was not readable."
      end

      def open_filter_drawer
        panel = -> { @driver.execute_script("var p = document.getElementById('uc-rail-filter-panel'); return !!p && !p.hidden;") }
        return if panel.call

        click(find_element(css: "#uc-rail-filter-toggle", what: "the Filter button"))
        wait(timeout: 10) { panel.call }
      rescue ::Selenium::WebDriver::Error::TimeoutError
        raise ScreenError, "The filter panel did not open."
      end

      def tick(key, value)
        box = checkbox(key, value)
        click(box) unless box.selected?
        raise ScreenError, "Could not tick #{key} value #{value.inspect}." unless box.selected?
      end

      def tick_select_all(key)
        box = find_element(css: "##{SELECT_ALL_IDS.fetch(key)}", what: "Select All for #{key}")
        click(box) unless box.selected?
      end

      def checkbox(key, value)
        box = @driver.execute_script(FIND_CHECKBOX_SCRIPT, CHECKBOX_NAMES.fetch(key), value)
        raise ScreenError, "FIQ no longer lists #{key} value #{value.inspect}." if box.nil?

        box
      end

      def open_save_dropdown
        visible = -> { @driver.execute_script("var d = document.getElementById('save-version-dropdown'); return !!d && !d.classList.contains('hidden');") }
        return if visible.call

        begin
          wait(timeout: 3) { visible.call }
        rescue ::Selenium::WebDriver::Error::TimeoutError
          # The toggle is bound by the page's script; show the dropdown directly when it is not.
          @driver.execute_script("document.getElementById('save-version-dropdown').classList.remove('hidden');")
        end
      end

      def fill(css, value)
        field = find_element(css: css, what: "the field #{css}")
        field.clear
        field.send_keys(value)
      end

      def find_element(what:, **locator)
        @driver.find_element(**locator)
      rescue ::Selenium::WebDriver::Error::NoSuchElementError
        raise ScreenError, "FIQ did not show #{what}."
      end

      def click(element)
        element.click
      rescue ::Selenium::WebDriver::Error::ElementClickInterceptedError, ::Selenium::WebDriver::Error::ElementNotInteractableError
        @driver.execute_script("arguments[0].scrollIntoView({block: 'center'}); arguments[0].click();", element)
      end

      def query_params(url)
        Rack::Utils.parse_nested_query(URI.parse(url.to_s).query.to_s)
      rescue URI::InvalidURIError
        {}
      end
    end
  end
end
