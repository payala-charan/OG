# frozen_string_literal: true

module CostAnalyticsValidation
  module Selenium
    # Opens quarterly Cost Analytics and reads the Grand Total of each of the
    # six comparison tables. Proof tables are ignored: their label is
    # "Grand Total (matches table above)", not "Grand Total".
    class GrandTotalExtractor
      COUNT_SCRIPT = <<~JS.freeze
        const norm = (value) => (value || '').replace(/\\s+/g, ' ').trim();
        return [...document.querySelectorAll('table')].filter((table) =>
          [...table.rows].some((row) => row.cells[0] && norm(row.cells[0].innerText) === 'Grand Total')
        ).length;
      JS

      TABLE_SCRIPT = <<~JS.freeze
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
        return [...document.querySelectorAll('table')].flatMap((table) => {
          const grand = [...table.rows].find((row) => row.cells[0] && norm(row.cells[0].innerText) === 'Grand Total');
          if (!grand) return [];
          const headerRow = (table.tHead && table.tHead.rows[0]) || table.rows[0];
          return [{
            title: titleFor(table),
            headers: [...headerRow.cells].map((cell) => norm(cell.innerText)),
            cells: [...grand.cells].map((cell) => norm(cell.innerText))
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
        wait_for_tables
        payload = @driver.execute_script(TABLE_SCRIPT)
        Group.new(name: name, metrics: Metrics.from_tables(payload, baseline: baseline, comparator: comparator), url: url)
      rescue ::Selenium::WebDriver::Error::TimeoutError
        Group.new(name: name, metrics: {}, url: url)
      end

      def wait_for_tables
        previous = nil
        stable = 0
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        ::Selenium::WebDriver::Wait.new(timeout: @wait_seconds, interval: 0.4).until do
          count = @driver.execute_script(COUNT_SCRIPT).to_i
          stable = count == previous ? stable + 1 : 0
          previous = count
          elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          (count >= METRICS.size && stable >= 1) || (count.zero? && stable >= 4 && elapsed > 2)
        end
      rescue ::Selenium::WebDriver::Error::TimeoutError
        nil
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
