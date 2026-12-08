# frozen_string_literal: true

module MarginReportValidation
  module Selenium
    # Reads every header and row of #marginReportTable as the user sees it.
    # Header cells span two rows (quarter groups over metric names), so the
    # header grid is rebuilt from rowSpan/colSpan.
    class ReportExtractor
      SCRIPT = <<~JS.freeze
        const table = document.querySelector('#marginReportTable');
        if (!table || !table.tHead) return null;
        const text = (cell) => {
          const copy = cell.cloneNode(true);
          copy.querySelectorAll('button, [role="listbox"], [aria-hidden="true"], svg, script, style').forEach((node) => node.remove());
          return copy.textContent.replace(/[\\u25B2\\u25BC]/g, '').replace(/\\s+/g, ' ').trim();
        };
        const grid = [];
        [...table.tHead.rows].forEach((tr, r) => {
          grid[r] = grid[r] || [];
          let c = 0;
          [...tr.cells].forEach((cell) => {
            while (grid[r][c] !== undefined) c++;
            const value = text(cell);
            for (let dr = 0; dr < cell.rowSpan; dr++) {
              grid[r + dr] = grid[r + dr] || [];
              for (let dc = 0; dc < cell.colSpan; dc++) grid[r + dr][c + dc] = value;
            }
            c += cell.colSpan;
          });
        });
        const last = grid[grid.length - 1] || [];
        const columns = last.map((name, c) => ({ name: name, group: grid[0][c] }));
        const rows = [];
        [...table.tBodies].forEach((body) => {
          [...body.rows].forEach((tr) => {
            if (tr.cells.length !== columns.length) return;
            rows.push([...tr.cells].map(text));
          });
        });
        return {
          columns: columns,
          rows: rows,
          baseline_quarter: (document.querySelector('#baselineQuarterBtn') || {}).innerText || null,
          comparitor_quarter: (document.querySelector('#comparitorQuarterBtn') || {}).innerText || null
        };
      JS

      ROW_COUNT_SCRIPT = "const t = document.querySelector('#marginReportTable'); return t ? t.querySelectorAll('tbody tr').length : -1;"

      def initialize(driver, environment, wait_seconds: 90)
        @driver = driver
        @environment = environment
        @wait_seconds = wait_seconds
      end

      def extract(baseline_quarter: nil, comparitor_quarter: nil)
        url = @environment.margin_report_url(baseline_quarter: baseline_quarter, comparitor_quarter: comparitor_quarter)
        @driver.navigate.to(url)
        guard_report_path!
        wait_for_stable_rows

        payload = @driver.execute_script(SCRIPT)
        raise MissingReportError, "Margin Report table was not found on #{@environment.environment}." if payload.blank?

        columns = Array(payload["columns"]).map { |column| { name: column["name"].to_s, group: column["group"].to_s } }
        rows = Array(payload["rows"]).map { |row| Array(row).map(&:to_s) }
        raise EmptyReportError, "Margin Report on #{@environment.environment} has no rows." if rows.empty?

        Table.new(
          environment: @environment.environment,
          headers: Table.unique_headers(columns),
          rows: rows,
          baseline_quarter: payload["baseline_quarter"].to_s.strip.presence,
          comparitor_quarter: payload["comparitor_quarter"].to_s.strip.presence,
          url: url,
          extracted_at: Time.current
        )
      rescue ::Selenium::WebDriver::Error::TimeoutError
        raise MissingReportError, "Margin Report on #{@environment.environment} did not finish loading."
      end

      private

      def wait_for_stable_rows
        wait = ::Selenium::WebDriver::Wait.new(timeout: @wait_seconds, interval: 0.5)
        previous = nil
        wait.until do
          count = @driver.execute_script(ROW_COUNT_SCRIPT).to_i
          stable = count.positive? && count == previous
          previous = count
          stable
        end
      end

      def guard_report_path!
        path = URI.parse(@driver.current_url.to_s).path.to_s
        return if path.blank? || path == "/margin_report"
        raise FatValidation::AuthenticationError, "FAT login failed for team #{@environment.team_id} on #{@environment.environment}." if path == "/login"

        raise FatValidation::ReadOnlyError, "Stopped because #{@environment.environment} is on #{path}, not the Margin Report."
      rescue URI::InvalidURIError
        raise FatValidation::ReadOnlyError, "Stopped because the FAT page URL was not readable."
      end
    end
  end
end
