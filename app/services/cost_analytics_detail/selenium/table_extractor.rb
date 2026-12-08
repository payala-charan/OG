# frozen_string_literal: true

module CostAnalyticsDetail
  module Selenium
    # Opens Cost Analytics for each generic group and reads every row of the
    # grand-total tables (the same six tables the validation reads). Proof
    # tables are skipped: their label is "Grand Total (matches table above)".
    class TableExtractor
      COUNT_SCRIPT = <<~JS.freeze
        const norm = (value) => (value || '').replace(/\\s+/g, ' ').trim();
        return [...document.querySelectorAll('table')].filter((table) =>
          [...table.rows].some((row) => row.cells[0] && norm(row.cells[0].innerText) === 'Grand Total')
        ).length;
      JS

      TABLES_SCRIPT = <<~JS.freeze
        const norm = (value) => (value || '').replace(/\\s+/g, ' ').trim();
        const titleFor = (table) => {
          const texts = [];
          let node = table;
          for (let depth = 0; depth < 6 && node; depth += 1) {
            let sibling = node.previousElementSibling;
            while (sibling) {
              texts.push(norm(sibling.innerText).slice(0, 180));
              sibling = sibling.previousElementSibling;
            }
            node = node.parentElement;
          }
          const source = texts.find((text) => /Quarterly\\s*-/i.test(text)) || '';
          const match = source.match(/Quarterly\\s*-\\s*[A-Za-z% ]{3,80}/);
          return match ? match[0].replace(/\\s+export.*$/i, '').replace(/\\s+/g, ' ').trim() : '';
        };
        const cellsOf = (row) => [...row.cells].map((cell) => norm(cell.innerText));
        return [...document.querySelectorAll('table')].flatMap((table) => {
          const hasGrand = [...table.rows].some((row) => row.cells[0] && norm(row.cells[0].innerText) === 'Grand Total');
          if (!hasGrand) return [];
          const headRows = table.tHead ? [...table.tHead.rows] : [];
          const headerRows = headRows.length ? headRows : [table.rows[0]];
          const bodyRows = [...table.rows].filter((row) => !headerRows.includes(row));
          return [{
            title: titleFor(table),
            header_rows: headerRows.map(cellsOf),
            rows: bodyRows.map(cellsOf)
          }];
        });
      JS

      GROUPS_SCRIPT = <<~JS.freeze
        const form = document.querySelector('#quarterly-form');
        if (!form) return null;
        const norm = (value) => (value || '').replace(/\\s+/g, ' ').trim();
        const options = (selector) => [...form.querySelectorAll(selector)].map((option) => ({
          value: option.value,
          text: norm(option.textContent)
        })).filter((option) => option.value);
        return { groups: options('select#group option'), quarters: options('#quarter_name1 option').map((option) => option.value) };
      JS

      def initialize(driver, environment, wait_seconds: 45)
        @driver = driver
        @environment = environment
        @wait_seconds = wait_seconds
      end

      # Returns one hash per generic group, with string keys ready for storage.
      def extract(baseline_quarter:, comparitor_quarter:)
        open_form
        catalog = @driver.execute_script(GROUPS_SCRIPT)
        raise MissingReportError, "Cost Analytics group list was not found on #{@environment.environment}." if catalog.blank?

        quarters = Array(catalog["quarters"]).map(&:to_s)
        missing = [ baseline_quarter, comparitor_quarter ].select(&:present?).reject { |quarter| quarters.any? { |option| option.casecmp?(quarter) } }
        if missing.any?
          raise Error, "Cost Analytics does not list #{missing.join(' and ')}. Available quarters: #{quarters.join(', ')}."
        end

        names = Array(catalog["groups"]).map { |option| option["value"].to_s.strip.presence || option["text"].to_s.strip }.uniq
        raise EmptyReportError, "Cost Analytics has no generic groups on #{@environment.environment}." if names.empty?

        names.each_with_index.map do |name, index|
          yield(index + 1, names.size, name) if block_given?
          extract_group(name, baseline: baseline_quarter, comparator: comparitor_quarter)
        end
      end

      private

      def open_form
        @driver.navigate.to(@environment.cost_analytics_url)
        guard_path!
        ::Selenium::WebDriver::Wait.new(timeout: @wait_seconds, interval: 0.4).until do
          @driver.execute_script("return !!document.querySelector('#quarterly-form select#group')")
        end
      rescue ::Selenium::WebDriver::Error::TimeoutError
        raise MissingReportError, "Cost Analytics on #{@environment.environment} did not finish loading."
      end

      def extract_group(name, baseline:, comparator:)
        url = @environment.cost_analytics_url(group: name, baseline_quarter: baseline, comparitor_quarter: comparator)
        @driver.navigate.to(url)
        guard_path!
        loaded = wait_for_tables
        tables = loaded ? Tables.build(@driver.execute_script(TABLES_SCRIPT)) : []
        group_payload(name, url, tables, loaded)
      rescue ::Selenium::WebDriver::Error::TimeoutError
        group_payload(name, url, [], false)
      end

      def group_payload(name, url, tables, loaded)
        error = if !loaded then "Tables did not finish loading."
                elsif tables.empty? then "No grand-total tables on this group."
                end
        { "name" => name, "url" => url, "tables" => tables, "error" => error }
      end

      # True when the page has stopped changing. The page is done when all six
      # tables are present, or when a group has none after a short wait.
      def wait_for_tables
        previous = nil
        stable = 0
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        ::Selenium::WebDriver::Wait.new(timeout: @wait_seconds, interval: 0.4).until do
          count = @driver.execute_script(COUNT_SCRIPT).to_i
          stable = count == previous ? stable + 1 : 0
          previous = count
          elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          (count >= CostAnalyticsValidation::METRICS.size && stable >= 1) || (count.zero? && stable >= 4 && elapsed > 2)
        end
        true
      rescue ::Selenium::WebDriver::Error::TimeoutError
        false
      end

      def guard_path!
        path = URI.parse(@driver.current_url.to_s).path.to_s
        return if path.blank? || path == "/cost_analytics"
        raise FatValidation::AuthenticationError, "FAT login failed for team #{@environment.team_id} on #{@environment.environment}." if path == "/login"

        raise FatValidation::ReadOnlyError, "Stopped because #{@environment.environment} is on #{path}, not Cost Analytics."
      rescue URI::InvalidURIError
        raise FatValidation::ReadOnlyError, "Stopped because the FAT page URL was not readable."
      end
    end
  end
end
