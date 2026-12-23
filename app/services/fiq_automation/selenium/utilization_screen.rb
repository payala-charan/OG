# frozen_string_literal: true

require "base64"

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

      # Every row of every page, read from fresh copies of the pages (the screen
      # shows 10 rows a page). Page links tell the page parameter; a redirect
      # that drops it is reported instead of read as page 1 again.
      CAPTURE_ROWS_SCRIPT = <<~'JS'
        const done = arguments[arguments.length - 1];
        const norm = (value) => (value || '').replace(/\s+/g, ' ').trim();
        const rowsOf = (doc) => [...doc.querySelectorAll('.uc-conversion-table-wrap tbody tr')]
          .filter((tr) => !tr.classList.contains('uc-compare-row') && tr.querySelector('td.payor_name'))
          .map((tr) => {
            const cell = (selector) => { const node = tr.querySelector(selector); return node ? norm(node.textContent) : null; };
            const idNode = tr.querySelector('input.conversion-percentage[data-id]') || tr.querySelector('select.conversion-product[data-id]');
            const percent = tr.querySelector('input.conversion-percentage');
            return {
              id: idNode ? idNode.dataset.id : null,
              grouped: tr.classList.contains('uc-grouped-conversion-row'),
              payer: cell('td.payor_name'),
              brand: cell('td.uc-quarter-col'),
              product: cell('.uc-preferred-name'),
              units: cell('td.total_units'),
              percent: percent ? percent.value : cell('.uc-conv-value'),
              cost_diff: cell('.blended-cost-diff-value'),
              margin_diff: cell('.conversion-blended-margin-diff-value')
            };
          });
        const pageCount = (doc) => {
          const text = norm((doc.querySelector('.uc-pagination-page') || {}).textContent);
          const match = text.match(/of\s+(\d+)/i);
          return match ? parseInt(match[1], 10) : 1;
        };
        const recordsTotal = (doc) => {
          const text = norm((doc.querySelector('.uc-pagination-summary') || {}).textContent);
          const match = text.match(/of\s+([\d,]+)\s+records/i);
          return match ? parseInt(match[1].replace(/,/g, ''), 10) : null;
        };
        const totalsOf = (doc) => {
          const anchor = doc.querySelector('.uc-totals-float-anchor') || doc;
          const inAnchor = (selector) => { const node = anchor.querySelector(selector); return node ? norm(node.textContent) : null; };
          const text = (selector) => { const node = doc.querySelector(selector); return node ? norm(node.textContent) : null; };
          return {
            total_units: inAnchor('th.total_units .bold-black'),
            blended_conversion_cost_diff: inAnchor('.blended_conversion_cost_diff'),
            blended_conversion_margin_diff: inAnchor('.conversion_blended_margin_diff'),
            total_purchase_cost: text('.cost-dose-total'),
            total_margin: text('.margin-dose-total')
          };
        };
        const fetchPage = async (page) => {
          const url = new URL(window.location.href);
          url.searchParams.set('page', String(page));
          const response = await fetch(url.toString(), { credentials: 'same-origin', headers: { Accept: 'text/html' } });
          const finalPage = new URL(response.url).searchParams.get('page');
          const doc = new DOMParser().parseFromString(await response.text(), 'text/html');
          const error = !response.ok ? `page ${page} answered ${response.status}`
            : (page > 1 && finalPage !== String(page) ? `page ${page} was redirected to ${response.url}` : null);
          return { doc, error };
        };
        (async () => {
          const first = await fetchPage(1);
          const pages = pageCount(first.doc);
          const result = { rows: rowsOf(first.doc), totals: totalsOf(first.doc), records_total: recordsTotal(first.doc),
                           pages: pages, page_errors: first.error ? [first.error] : [], url: window.location.href };
          for (let page = 2; page <= pages; page += 1) {
            const next = await fetchPage(page);
            if (next.error) { result.page_errors.push(next.error); continue; }
            result.rows.push(...rowsOf(next.doc));
          }
          done(result);
        })().catch((error) => done({ error: String(error) }));
      JS

      # Posts the page's own export form (so it carries the screen's filters,
      # criterion, sort and version) and hands back the xlsx bytes as base64.
      EXPORT_SCRIPT = <<~'JS'
        const mode = arguments[0];
        const done = arguments[arguments.length - 1];
        const form = document.getElementById('export_xlsx_form');
        if (!form) { done({ error: 'The export form is not on the page.' }); return; }
        const data = new FormData(form);
        data.set('export_mode', mode);
        data.delete('custom_filename');
        fetch(form.action, { method: 'POST', body: data, credentials: 'same-origin' })
          .then(async (response) => {
            const bytes = new Uint8Array(await response.arrayBuffer());
            let binary = '';
            for (let i = 0; i < bytes.length; i += 0x8000) binary += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
            done({ status: response.status, type: response.headers.get('content-type'), b64: btoa(binary) });
          })
          .catch((error) => done({ error: String(error) }));
      JS

      # Fills the Conversion % panel and submits it through the page's handler,
      # which posts it and reloads the screen.
      BULK_SCRIPT = <<~'JS'
        const percent = arguments[0];
        const form = document.getElementById('percentageForm');
        if (!form) return 'The Conversion % form is not on the page.';
        const fire = (node, type) => node.dispatchEvent(new Event(type, { bubbles: true }));
        const custom = document.getElementById('custom_percentage');
        const fallback = document.getElementById('default_percentage');
        const input = document.getElementById('percentageInput');
        if (percent === 100 && fallback) {
          fallback.checked = true; fire(fallback, 'change');
        } else {
          if (!custom || !input) return 'The custom percentage field is not on the page.';
          custom.checked = true; fire(custom, 'change');
          input.disabled = false; input.value = String(percent); fire(input, 'input');
        }
        const button = document.getElementById('applyBtn');
        if (button) button.disabled = false;
        form.requestSubmit();
        return null;
      JS

      # Picks the row to edit: the given id, or the first row of the page with a
      # preferred product. Reports its products so a product edit can choose one.
      EDIT_TARGET_SCRIPT = <<~'JS'
        const wanted = arguments[0];
        const needOther = arguments[1];
        const rows = [...document.querySelectorAll('.uc-conversion-table-wrap tbody tr')].filter((tr) => tr.querySelector('input.conversion-percentage[data-id]'));
        const usable = (tr) => {
          const select = tr.querySelector('select.conversion-product');
          if (!(select && select.value && select.value !== 'Select Products' && select.value !== 'no_product')) return false;
          return !needOther || [...select.options].some((option) => option.value && option.value !== select.value && option.value !== 'Select Products' && option.value !== 'no_product');
        };
        const row = wanted ? rows.find((tr) => tr.querySelector('input.conversion-percentage').dataset.id === String(wanted)) : rows.find(usable);
        if (!row) return null;
        const select = row.querySelector('select.conversion-product');
        return {
          id: row.querySelector('input.conversion-percentage').dataset.id,
          product: select ? select.value : null,
          products: select ? [...select.options].map((option) => option.value).filter((value) => value && value !== 'Select Products' && value !== 'no_product') : [],
          percent: row.querySelector('input.conversion-percentage').value
        };
      JS

      # A row edit goes through the page's own handlers, which PATCH the row.
      EDIT_SCRIPT = <<~'JS'
        const [id, percent, product] = arguments;
        window.ozEditSent = false;
        if (window.jQuery && !window.ozAjaxHooked) {
          window.ozAjaxHooked = true;
          window.jQuery(document).on('ajaxSend', () => { window.ozEditSent = true; });
        }
        const fire = (node, type) => node.dispatchEvent(new Event(type, { bubbles: true }));
        if (product) {
          const select = document.querySelector('select.conversion-product[data-id="' + id + '"]');
          if (!select) return 'The product list of row ' + id + ' is not on the page.';
          select.value = product; fire(select, 'change');
        }
        if (percent !== null && percent !== undefined) {
          const hidden = document.getElementById('conversion_percentage_' + id);
          const slider = hidden && hidden.closest('.uc-conv-cell') ? hidden.closest('.uc-conv-cell').querySelector('.uc-row-percent-range') : null;
          if (!hidden) return 'The percentage of row ' + id + ' is not on the page.';
          if (slider) { slider.value = String(percent); fire(slider, 'input'); fire(slider, 'change'); }
          else { hidden.value = String(percent); fire(hidden, 'change'); }
        }
        return null;
      JS

      EDIT_SETTLED_SCRIPT = <<~'JS'
        return window.ozEditSent === true && (!window.jQuery || window.jQuery.active === 0);
      JS

      DELETE_VERSION_SCRIPT = <<~'JS'
        const id = arguments[0];
        const done = arguments[arguments.length - 1];
        const token = (document.querySelector('meta[name="csrf-token"]') || {}).content;
        const body = new URLSearchParams({ id: String(id), authenticity_token: token || '' });
        fetch('/delete_version', { method: 'POST', body: body, credentials: 'same-origin', redirect: 'follow' })
          .then((response) => done({ status: response.status }))
          .catch((error) => done({ error: String(error) }));
      JS

      attr_reader :base_url

      def initialize(driver, base_url:, wait_seconds: 60)
        @driver = driver
        @base_url = base_url.to_s.chomp("/")
        @wait_seconds = wait_seconds
      end

      # Step 1: the live screen, with no version and no filters.
      def open_live(group:, quarter_id: nil, strategy: nil)
        navigate(live_url(group: group, quarter_id: quarter_id, strategy: strategy))
        wait_ready("The Utilization Reports screen for #{group} did not finish loading.")
      end

      def live_url(group:, quarter_id: nil, strategy: nil)
        "#{@base_url}/utilization_reports?#{{ group: group, quarter: quarter_id, strategy: strategy }.compact_blank.to_query}"
      end

      # The View Saved list as rendered (read from the page, not opened):
      # { "heading" => "Quarter 3 2026 versions",
      #   "versions" => [{ "name" => ..., "history_id" => "9", "quarter" => "12" }] }
      SAVED_LIST_SCRIPT = <<~'JS'
        const norm = (value) => (value || '').replace(/\s+/g, ' ').trim();
        const list = document.getElementById('savedetailsdropdown');
        if (!list) return { heading: null, versions: [] };
        const heading = list.querySelector('.uc-saved-versions-heading');
        const versions = [...list.querySelectorAll('.uc-saved-version-row a.saved-version-link')].map((link) => {
          const url = new URL(link.href, window.location.origin);
          return { name: norm(link.textContent), history_id: url.searchParams.get('history_id'), quarter: url.searchParams.get('quarter') };
        });
        return { heading: heading ? norm(heading.textContent) : null, versions };
      JS

      def saved_versions_list
        @driver.execute_script(SAVED_LIST_SCRIPT) || { "heading" => nil, "versions" => [] }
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
      # Runs the block in a second tab of the same browser (same sign-in), then
      # closes it and comes back to this tab without reloading it.
      def in_new_tab
        original = @driver.window_handle
        @driver.switch_to.new_window(:tab)
        yield
      ensure
        if original
          @driver.close if @driver.window_handle != original
          @driver.switch_to.window(original)
        end
      end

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
        url = saved_url(group:, quarter_id:, strategy:, filters:, version_name:, history_id:)
        navigate(url)
        wait_ready("The saved version #{version_name} did not finish loading.")
        url
      end

      # Opens a saved version by its address, as a pasted link, a bookmark or a
      # reload does. With an unsaved live bulk % FIQ shows its "unsaved work"
      # page instead (#3699 item 6). Returns which page opened and its text.
      def open_saved_by_address(group:, quarter_id:, strategy:, filters:, version_name:, history_id:)
        navigate(saved_url(group:, quarter_id:, strategy:, filters:, version_name:, history_id:))
        begin
          wait(timeout: @wait_seconds) { pending_page? || script_true?(READY_SCRIPT) }
        rescue ::Selenium::WebDriver::Error::TimeoutError
          raise ScreenError, "The saved version #{version_name} neither opened nor asked about the live work."
        end
        text = @driver.execute_script("return document.body ? document.body.innerText : ''").to_s
        { "page" => pending_page? ? "pending" : "version", "text" => text.squish }
      end

      def saved_url(group:, quarter_id:, strategy:, filters:, version_name:, history_id:)
        query = { group: group, quarter: quarter_id, version_name: version_name, history_id: history_id, strategy: strategy }.compact_blank
        array_query = FiqAutomation::FILTER_KEYS.to_h { |key| [ CHECKBOX_NAMES.fetch(key).delete_suffix("[]"), Array(filters[key]) ] }
                                                .reject { |_name, values| values.empty? }
        "#{@base_url}/utilization_reports?#{Rack::Utils.build_nested_query(query.merge(array_query))}"
      end

      def pending_page?
        script_true?("return document.readyState === 'complete' && !!document.getElementById('uc-live-work-pending');")
      end

      # The criterion, unless the screen already shows it (a card that is
      # already active does not reload the page).
      def ensure_strategy(strategy)
        shown = state["strategy"] || {}
        return if shown["form"] == strategy && shown["url"] == strategy

        choose_strategy(strategy)
      end

      # Every row on every page plus the totals. See CAPTURE_ROWS_SCRIPT.
      def capture_rows
        result = async_script(CAPTURE_ROWS_SCRIPT)
        raise ScreenError, "Could not read the screen rows: #{result['error']}" if result.nil? || result["error"]

        result
      end

      # "grouped" (Roll up, what the screen shows) or "individual" (Each line).
      def download_export(mode)
        result = async_script(EXPORT_SCRIPT, mode.to_s)
        raise ScreenError, "The #{mode} export failed: #{result['error']}" if result.nil? || result["error"]
        raise ScreenError, "The #{mode} export answered #{result['status']}." unless result["status"].to_i == 200
        unless result["type"].to_s.include?("spreadsheetml")
          raise ScreenError, "The #{mode} export answered #{result['type'].inspect}, not an xlsx file. The login may have been lost."
        end

        Base64.decode64(result["b64"].to_s)
      end

      # Applies a bulk percentage on the screen as shown (with its filters).
      # 100 chooses "Default to 100%".
      def apply_bulk_percentage(percent)
        mark_page
        problem = @driver.execute_script(BULK_SCRIPT, Integer(percent))
        raise ScreenError, problem if problem

        raise ScreenError, "FIQ did not reload after applying #{percent}%." unless wait_replaced(timeout: [ @wait_seconds, 300 ].max)

        wait_ready("FIQ did not finish applying #{percent}%.", timeout: [ @wait_seconds, 300 ].max)
      end

      # Edits one row: its percentage, its product, or both. Without a row id
      # the first row of the page with a preferred product is edited. Returns
      # { "id", "product", "percent" } as asked for, for the expectations.
      def edit_row(percent: nil, product: :none, row_id: nil)
        need_other = product == :other
        target = @driver.execute_script(EDIT_TARGET_SCRIPT, row_id&.to_s, need_other)
        target ||= find_edit_target_on_other_pages(need_other) if row_id.nil?
        raise ScreenError, "Row #{row_id} is not on the page." if target.nil? && row_id
        if target.nil?
          raise NothingToEdit, need_other ? "No row offers a second product to switch to, on any page." : "No row has a preferred product to edit, on any page."
        end

        chosen = nil
        if product == :other
          chosen = Array(target["products"]).find { |name| name != target["product"] }
          raise ScreenError, "Row #{target['id']} offers no other product to choose." if chosen.nil?
        end

        problem = @driver.execute_script(EDIT_SCRIPT, target["id"], percent, chosen)
        raise ScreenError, problem if problem

        wait_edit_settled(target["id"])
        { "id" => target["id"], "product" => chosen, "percent" => percent }.compact
      end

      # A row edit FIQ should refuse (an out-of-date tab): the page reloads
      # instead of answering. Returns whether it reloaded and the flash after it.
      # The row is the given one when it is on this page, else the first editable row.
      def edit_row_expecting_reload(row_id:, percent:)
        target = @driver.execute_script(EDIT_TARGET_SCRIPT, row_id.to_s, false) ||
                 @driver.execute_script(EDIT_TARGET_SCRIPT, nil, false)
        raise NothingToEdit, "No row has a preferred product to edit on this page." if target.nil?

        mark_page
        problem = @driver.execute_script(EDIT_SCRIPT, target["id"], percent, nil)
        raise ScreenError, problem if problem

        begin
          wait_replaced(timeout: @wait_seconds)
        rescue ::Selenium::WebDriver::Error::TimeoutError
          return { "reloaded" => false, "flash" => nil }
        end
        wait_ready("FIQ did not finish reloading after the refused row edit.")
        { "reloaded" => true, "flash" => @driver.execute_script(FLASH_SCRIPT)["flash"].presence }
      end

      # The first page holds no row to edit: open pages 2, 3 ... until one does.
      # The page stays open, so the edit happens where the row is.
      def find_edit_target_on_other_pages(need_other)
        text = @driver.execute_script("return (document.querySelector('.uc-pagination-page') || {}).textContent || ''").to_s
        pages = text[/of\s+(\d+)/, 1].to_i
        return nil if pages < 2

        (2..pages).each do |page|
          uri = URI.parse(current_url)
          query = Rack::Utils.parse_nested_query(uri.query).merge("page" => page.to_s)
          uri.query = Rack::Utils.build_nested_query(query)
          navigate(uri.to_s)
          wait_ready("Page #{page} of the Utilization Reports screen did not finish loading.")
          target = @driver.execute_script(EDIT_TARGET_SCRIPT, nil, need_other)
          return target if target
        end
        nil
      end

      # "Reset row edits" without the page's confirm box (the form is submitted
      # directly, which skips onsubmit).
      def reset_row_edits
        mark_page
        found = @driver.execute_script(<<~JS)
          const form = document.getElementById('resetRowEditsForm');
          if (!form) return false;
          HTMLFormElement.prototype.submit.call(form);
          return true;
        JS
        raise ScreenError, "FIQ did not show Reset row edits." unless found
        raise ScreenError, "FIQ did not reload after Reset row edits." unless wait_replaced(timeout: @wait_seconds)

        wait_ready("FIQ did not finish resetting the row edits.")
      end

      # Resave on an open version. Returns the same shape as save_version.
      def resave_version
        mark_page
        found = @driver.execute_script(<<~JS)
          const button = document.querySelector("#resave-version-form button[type='submit']");
          if (!button) return false;
          button.click();
          return true;
        JS
        raise ScreenError, "FIQ did not show Resave on the version." unless found
        raise ScreenError, "FIQ did not respond to Resave." unless wait_replaced(timeout: @wait_seconds)

        wait_ready("The resaved version did not finish loading.")
        outcome = @driver.execute_script(FLASH_SCRIPT)
        params = query_params(outcome["href"])
        { "url" => outcome["href"], "flash" => outcome["flash"].presence,
          "history_id" => params["history_id"].presence, "version_name" => params["version_name"].presence }
      end

      # Opens a version from the Saved versions list on the live screen, as a
      # person does. With live work FIQ asks first; discard: true answers
      # Discard. Returns whether the prompt was shown.
      def open_saved_from_list(version_name, discard: true)
        mark_page
        clicked = @driver.execute_script(<<~'JS', version_name)
          const wanted = arguments[0];
          const norm = (value) => (value || '').replace(/\s+/g, ' ').trim();
          const link = [...document.querySelectorAll('a.saved-version-link')]
            .find((node) => { const text = norm(node.textContent); return text === wanted || text.startsWith(wanted + ' '); });
          if (!link) return false;
          link.click();
          return true;
        JS
        raise ScreenError, "FIQ does not list version #{version_name} under Saved versions." unless clicked

        modal = -> { @driver.execute_script("var m = document.getElementById('uc-unsaved-leave-modal'); return !!m && !m.classList.contains('hidden');") == true }
        begin
          wait(timeout: 10) { modal.call || script_true?(REPLACED_SCRIPT) }
        rescue ::Selenium::WebDriver::Error::TimeoutError
          raise ScreenError, "Opening version #{version_name} neither asked nor opened the version."
        end

        prompted = modal.call
        if prompted
          raise ScreenError, "FIQ asked before opening #{version_name}; the scenario does not answer Keep." unless discard

          pressed = @driver.execute_script(<<~'JS')
            const modal = document.getElementById('uc-unsaved-leave-modal');
            const button = [...modal.querySelectorAll('button')].find((node) => (node.textContent || '').trim() === 'Discard');
            if (!button) return false;
            button.click();
            return true;
          JS
          raise ScreenError, "The leave prompt has no Discard button." unless pressed
        end
        raise ScreenError, "Version #{version_name} did not open." unless wait_replaced(timeout: @wait_seconds)

        wait_ready("Version #{version_name} did not finish loading.")
        prompted
      end

      # Deletes a version this run saved. FIQ only lets the owner delete.
      def delete_version(history_id)
        result = async_script(DELETE_VERSION_SCRIPT, history_id.to_s)
        raise ScreenError, "Deleting version #{history_id} failed: #{result['error']}" if result.nil? || result["error"]

        result["status"].to_i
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

      def async_script(script, *args)
        @driver.manage.timeouts.script_timeout = [ @wait_seconds, 300 ].max
        @driver.execute_async_script(script, *args)
      rescue ::Selenium::WebDriver::Error::ScriptTimeoutError
        raise ScreenError, "The page took longer than #{[ @wait_seconds, 300 ].max} seconds to answer."
      end

      # The row edit is sent after the page's handler runs; an alert means FIQ
      # refused it.
      def wait_edit_settled(row_id)
        wait(timeout: @wait_seconds) do
          @driver.execute_script(EDIT_SETTLED_SCRIPT) == true
        rescue ::Selenium::WebDriver::Error::UnexpectedAlertOpenError
          alert = @driver.switch_to.alert
          text = alert.text
          alert.accept
          raise ScreenError, "FIQ refused the edit of row #{row_id}: #{text}"
        end
      rescue ::Selenium::WebDriver::Error::TimeoutError
        raise ScreenError, "The edit of row #{row_id} was not sent within #{@wait_seconds} seconds."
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
