# frozen_string_literal: true

module FiqAutomation
  # The comparisons of a scenario. Each method returns a Check: passed or not,
  # how many rows it compared, its differences and its warnings. Nothing here
  # touches a browser, so every rule is tested with plain data.
  #
  # A screen capture is what UtilizationScreen#capture_rows returns: every row of
  # every page, and the totals shown under the table and in the summary cards,
  # as the screen printed them. An export is an ExportReader::Export.
  #
  # Tolerances: row money within row_tolerance (default $0.02), units within
  # 0.01, percentages as whole numbers (the screen shows whole percentages), and
  # totals within total_tolerance (default $1, because the screen rounds totals
  # to the dollar). A value missing on the screen but $0.00 in the export is a
  # warning, not a pass and not a failure: missing and zero must stay distinct.
  class ScenarioChecks
    MAX_DIFFS = 50
    UNITS_TOLERANCE = BigDecimal("0.011")

    # What the screen prints for "no value": the dash, and the product list's
    # placeholder when no conversion product is chosen.
    BLANK_TEXT = [ "", "—", "Select Products", "no_product" ].freeze

    # screen field => [export header, kind]
    ROW_FIELDS = {
      "payer" => [ "PRIMARY PAYOR NAME", :text ],
      "brand" => [ "BRAND NAME", :text ],
      "product" => [ "CONVERSION PRODUCT", :text ],
      "units" => [ "TOTAL UNITS", :units ],
      "percent" => [ "CONVERSION PERCENTAGE", :percent ],
      "cost_diff" => [ "BLENDED CONVERSION COST DIFFERENCE", :money ],
      "margin_diff" => [ "BLENDED CONVERSION MARGIN DIFFERENCE", :money ]
    }.freeze

    # screen total => export TOTAL row header
    TOTAL_FIELDS = {
      "total_units" => "TOTAL UNITS",
      "total_purchase_cost" => "TOTAL PRODUCT COST",
      "total_margin" => "TOTAL MARGIN",
      "blended_conversion_cost_diff" => "BLENDED CONVERSION COST DIFFERENCE",
      "blended_conversion_margin_diff" => "BLENDED CONVERSION MARGIN DIFFERENCE"
    }.freeze

    # Export columns whose rows add up to the TOTAL row.
    SUMMED_COLUMNS = [ "TOTAL UNITS", "BLENDED CONVERSION COST DIFFERENCE", "BLENDED CONVERSION MARGIN DIFFERENCE" ].freeze

    Check = Struct.new(:name, :passed, :compared, :diffs, :warnings, keyword_init: true) do
      def summary
        { "passed" => passed, "compared" => compared, "diffs" => diffs.size, "warnings" => warnings.size }
      end
    end

    def initialize(row_tolerance: BigDecimal("0.02"), total_tolerance: BigDecimal("1"))
      @row_tolerance = BigDecimal(row_tolerance.to_s)
      @total_tolerance = BigDecimal(total_tolerance.to_s)
    end

    # The screen against its Roll up export (what the screen shows) and its
    # Each line export (same totals, at least as many rows).
    def export_vs_screen(name, screen:, grouped:, individual: nil)
      diffs = []
      warnings = []
      rows = Array(screen["rows"])

      Array(screen["page_errors"]).each { |error| diffs << diff(name, nil, "pages", "every page readable", error) }
      if screen["records_total"] && screen["records_total"].to_i != rows.size
        diffs << diff(name, nil, "row count", "#{screen['records_total']} records (pagination summary)", "#{rows.size} rows read from the pages")
      end
      if grouped.rows.size != rows.size
        diffs << diff(name, nil, "row count", "#{rows.size} rows on screen", "#{grouped.rows.size} rows in Roll up export")
      end

      rows.zip(grouped.rows).each_with_index do |(row, export_row), index|
        next if row.nil? || export_row.nil?

        compare_row(name, index + 1, row, export_row, diffs, warnings)
      end

      compare_totals(name, screen["totals"] || {}, grouped.total, diffs, warnings, label: "Roll up export")
      sum_against_total(name, grouped, diffs, label: "Roll up export")

      if individual
        sum_against_total(name, individual, diffs, label: "Each line export")
        TOTAL_FIELDS.each_value do |header|
          a = number(grouped.total&.dig(header))
          b = number(individual.total&.dig(header))
          next if a.nil? && b.nil?
          next if a && b && (a - b).abs <= @total_tolerance

          diffs << diff(name, "TOTAL", header, "Roll up #{a.nil? ? 'missing' : a.to_s('F')}", "Each line #{b.nil? ? 'missing' : b.to_s('F')}")
        end
        if individual.rows.size < grouped.rows.size
          diffs << diff(name, nil, "row count", "Each line has at least #{grouped.rows.size} rows", "#{individual.rows.size} rows")
        end
      end

      build(name, rows.size, diffs, warnings)
    end

    # The saved version against the live screen it was saved from, same
    # filters and criterion. Rows are matched by row id; order may differ.
    def version_vs_live(name, live:, version:)
      diffs = []
      live_rows = Array(live["rows"]).index_by { |row| row["id"].to_s }
      version_rows = Array(version["rows"]).index_by { |row| row["id"].to_s }

      (live_rows.keys - version_rows.keys).each { |id| diffs << diff(name, id, "row", "on live screen", "missing from version", label: label(live_rows[id])) }
      (version_rows.keys - live_rows.keys).each { |id| diffs << diff(name, id, "row", "missing from live screen", "on version", label: label(version_rows[id])) }

      (live_rows.keys & version_rows.keys).each do |id|
        ROW_FIELDS.each do |field, (_header, kind)|
          a = live_rows[id][field]
          b = version_rows[id][field]
          next if same?(kind, a, b)

          diffs << diff(name, id, field, "live #{a.inspect}", "version #{b.inspect}", label: label(live_rows[id]))
        end
      end

      live_totals = live["totals"] || {}
      version_totals = version["totals"] || {}
      TOTAL_FIELDS.each_key do |key|
        a = FiqAutomation.parse_money(live_totals[key])
        b = FiqAutomation.parse_money(version_totals[key])
        next if a.nil? && b.nil?
        next if a && b && (a - b).abs <= @total_tolerance

        diffs << diff(name, "TOTAL", key, "live #{live_totals[key].inspect}", "version #{version_totals[key].inspect}")
      end

      build(name, live_rows.size, diffs, [])
    end

    # Rows show the percentage the scenario set: every row with a preferred
    # product takes `percent`, except the rows in `rows`, which have their own
    # expected percentage and/or product.
    #   expectations(name, screen:, percent: 75, rows: { "123" => { "percent" => 40 } })
    def expectations(name, screen:, percent: nil, rows: {})
      diffs = []
      by_id = Array(screen["rows"]).index_by { |row| row["id"].to_s }
      compared = 0

      rows.each do |id, wanted|
        row = by_id[id.to_s]
        if row.nil?
          diffs << diff(name, id, "row", "row #{id} on the screen", "not found")
          next
        end
        compared += 1
        if wanted["percent"] && number(row["percent"])&.to_i != wanted["percent"].to_i
          diffs << diff(name, id, "percent", "#{wanted['percent']}%", row["percent"].inspect, label: label(row))
        end
        if wanted["product"] && text(row["product"]) != text(wanted["product"])
          diffs << diff(name, id, "product", wanted["product"], row["product"].inspect, label: label(row))
        end
      end

      if percent
        by_id.each do |id, row|
          next if rows.key?(id)
          next if text(row["product"]).empty?

          compared += 1
          actual = number(row["percent"])&.to_i
          diffs << diff(name, id, "percent", "#{percent}%", row["percent"].inspect, label: label(row)) unless actual == percent.to_i
        end
      end

      build(name, compared, diffs, [])
    end

    # Save Version from a tab whose live work changed in another tab must save
    # nothing and say why (FIQ #3699 item 5). `saved` is the screen's answer.
    def save_refused(name, saved:)
      diffs = []
      if saved["history_id"].present?
        diffs << diff(name, nil, "version", "no version saved", "version #{saved['history_id']} saved")
      end
      unless saved["flash"].to_s.match?(STALE_SAVE_MESSAGE)
        diffs << diff(name, nil, "message", "Your live work changed in another tab or window ...", saved["flash"].inspect)
      end
      build(name, 1, diffs, [])
    end

    STALE_SAVE_MESSAGE = /changed in another tab or window/i

    # A row edit from an out-of-date tab: FIQ writes nothing, reloads the page
    # and says why.
    def change_refused(name, outcome:)
      diffs = []
      unless outcome["reloaded"]
        diffs << diff(name, nil, "reload", "the page reloads, the edit not made", "the edit was accepted")
      end
      unless outcome["flash"].to_s.match?(STALE_CHANGE_MESSAGE)
        diffs << diff(name, nil, "message", "... so this change was not made ...", outcome["flash"].inspect)
      end
      build(name, 1, diffs, [])
    end

    STALE_CHANGE_MESSAGE = /changed in another tab or window, so this change was not made/i

    # A saved version opened with no strategy in its address shows the button
    # it was saved on.
    def version_strategy(name, expected:, shown:)
      diffs = []
      diffs << diff(name, nil, "strategy", expected, shown.inspect) unless shown.to_s == expected.to_s
      build(name, 1, diffs, [])
    end

    # A saved version opened by its address while the live screen has unsaved
    # work (a bulk %, row edits): FIQ shows its "unsaved work" page and names it.
    def live_work_pending(name, outcome:, expect_text:)
      diffs = []
      if outcome["page"] != "pending"
        diffs << diff(name, nil, "page", "the unsaved-work page", "the saved version opened")
      elsif !outcome["text"].to_s.include?(expect_text)
        diffs << diff(name, nil, "message", "names #{expect_text}", outcome["text"].to_s.first(200))
      end
      build(name, 1, diffs, [])
    end

    # View Saved on one quarter (FIQ #3801): the heading names the quarter,
    # every listed version opens on that quarter, and the version this scenario
    # saved is listed (its own quarter) or not (another quarter).
    def saved_list_by_quarter(name, list:, quarter_name:, quarter_id:, version:, listed:)
      diffs = []
      expected_heading = "#{quarter_name.to_s.squish} versions"
      heading = list["heading"].to_s.squish
      diffs << diff(name, nil, "heading", expected_heading, heading.presence || "no heading") unless heading.casecmp?(expected_heading)

      versions = Array(list["versions"])
      found = versions.any? { |row| row["history_id"].to_s == version["history_id"].to_s }
      if listed && !found
        diffs << diff(name, nil, "listed", "#{version['version_name']} listed", "not listed")
      elsif !listed && found
        diffs << diff(name, nil, "listed", "#{version['version_name']} not listed", "listed")
      end

      versions.each do |row|
        next if row["quarter"].to_s == quarter_id.to_s

        diffs << diff(name, nil, "quarter", "#{row['name']} opens on quarter #{quarter_id}", "quarter #{row['quarter'].inspect}")
      end
      build(name, [ versions.size, 1 ].max, diffs, [])
    end

    private

    def compare_row(name, position, row, export_row, diffs, warnings)
      ROW_FIELDS.each do |field, (header, kind)|
        screen_value = row[field]
        export_value = export_row[header]
        next if same?(kind, screen_value, export_value)

        if kind == :money && number(screen_value).nil? && number(export_value)&.zero?
          warnings << diff(name, position, field, "missing on screen", "#{export_value} in export", id: row["id"], label: label(row))
          next
        end
        diffs << diff(name, position, field, "screen #{screen_value.inspect}", "export #{export_value.inspect}", id: row["id"], label: label(row))
      end
    end

    def compare_totals(name, totals, export_total, diffs, warnings, label:)
      if export_total.nil?
        diffs << diff(name, "TOTAL", "TOTAL row", "a TOTAL row", "none in #{label}")
        return
      end

      TOTAL_FIELDS.each do |key, header|
        a = FiqAutomation.parse_money(totals[key])
        b = number(export_total[header])
        next if a.nil? && b.nil?
        next if a && b && (a - b).abs <= @total_tolerance

        if a.nil? && b&.zero?
          warnings << diff(name, "TOTAL", key, "missing on screen", "#{export_total[header]} in #{label}")
          next
        end
        diffs << diff(name, "TOTAL", key, "screen #{totals[key].inspect}", "#{label} #{export_total[header].inspect}")
      end
    end

    def sum_against_total(name, export, diffs, label:)
      return if export.total.nil?

      SUMMED_COLUMNS.each do |header|
        next unless export.column?(header)

        total = number(export.total[header])
        next if total.nil?

        sum = export.rows.sum { |row| number(row[header]) || 0 }
        allowed = @total_tolerance + BigDecimal("0.005") * export.rows.size
        next if (sum - total).abs <= allowed

        diffs << diff(name, "TOTAL", header, "#{label} rows add up to #{sum.round(2).to_s('F')}", "TOTAL row says #{total.to_s('F')}")
      end
    end

    def same?(kind, a, b)
      case kind
      when :text then text(a) == text(b)
      when :percent then number(a)&.to_i == number(b)&.to_i
      when :units then close?(a, b, UNITS_TOLERANCE)
      else close?(a, b, @row_tolerance)
      end
    end

    def close?(a, b, tolerance)
      x = number(a)
      y = number(b)
      return x.nil? && y.nil? if x.nil? || y.nil?

      (x - y).abs <= tolerance
    end

    def number(value)
      FiqAutomation.parse_number(value)
    rescue ArgumentError
      nil
    end

    def text(value)
      value.to_s.squish.then { |string| BLANK_TEXT.include?(string) ? "" : string }
    end

    def diff(check, row, field, expected, actual, id: nil, label: nil)
      { "check" => check, "row" => row&.to_s, "id" => id&.to_s, "label" => label, "field" => field,
        "expected" => expected.to_s, "actual" => actual.to_s }.compact
    end

    # "MEDICARE · FULPHILA → Rolvedon", how a person finds the row on screen.
    def label(row)
      return nil if row.nil?

      payer = text(row["payer"])
      brand = text(row["brand"])
      product = text(row["product"])
      [ [ payer, brand ].reject(&:empty?).join(" · "), product ].reject(&:empty?).join(" → ").presence
    end

    def build(name, compared, diffs, warnings)
      Check.new(name: name, passed: diffs.empty?, compared: compared, diffs: diffs, warnings: warnings)
    end
  end
end
