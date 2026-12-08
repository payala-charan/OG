# frozen_string_literal: true

require "caxlsx"

module CostAnalyticsValidation
  # Saves the Cost Analytics grand totals as displayed, one generic group per row.
  class SheetWriter
    DATA_SHEET = "Cost Analytics"
    INFO_SHEET = "Info"

    def initialize(groups, team_id:, environment:, baseline_quarter:, comparitor_quarter:)
      @groups = groups
      @team_id = team_id
      @environment = environment
      @baseline_quarter = baseline_quarter
      @comparitor_quarter = comparitor_quarter
    end

    def write(path)
      FileUtils.mkdir_p(File.dirname(path))
      package = Axlsx::Package.new
      package.use_shared_strings = true
      workbook = package.workbook
      header = workbook.styles.add_style(b: true, font_name: "Arial", sz: 10, fg_color: "FFFFFF", bg_color: "2B2D42",
                                         alignment: { horizontal: :center, vertical: :center, wrap_text: true },
                                         border: { style: :thin, color: "BFBFBF" })
      cell = workbook.styles.add_style(font_name: "Arial", sz: 10, border: { style: :thin, color: "DDDDDD" })
      label = workbook.styles.add_style(b: true, font_name: "Arial", sz: 10)
      plain = workbook.styles.add_style(font_name: "Arial", sz: 10)
      headers = column_headers

      workbook.add_worksheet(name: DATA_SHEET) do |sheet|
        types = Array.new(headers.size, :string)
        sheet.add_row(headers, style: header, types: types, height: 42)
        @groups.each do |group|
          sheet.add_row(row_for(group), style: cell, types: types)
        end
        sheet.column_widths(*([ 26 ] + Array.new(headers.size - 2, 18) + [ 54 ]))
        sheet.sheet_view.pane do |pane|
          pane.state = :frozen
          pane.top_left_cell = "B2"
          pane.x_split = 1
          pane.y_split = 1
        end
      end

      workbook.add_worksheet(name: INFO_SHEET) do |sheet|
        info_rows.each { |key, value| sheet.add_row([ key, value.to_s ], style: [ label, plain ], types: [ :string, :string ]) }
        sheet.column_widths(22, 80)
      end

      package.serialize(path.to_s)
      path
    end

    private

    def column_headers
      [ "Generic Group" ] + value_headers + [ "URL" ]
    end

    def value_headers
      [ @baseline_quarter, @comparitor_quarter ].flat_map do |quarter|
        METRICS.map { |metric| "#{metric[:label]} (#{quarter})" }
      end
    end

    def row_for(group)
      values = [ @baseline_quarter, @comparitor_quarter ].flat_map.with_index do |_quarter, index|
        side = index.zero? ? "baseline" : "comparator"
        METRICS.map { |metric| group.metrics.dig(metric[:key], side).to_s }
      end
      [ group.name, *values, group.url.to_s ]
    end

    def info_rows
      [
        [ "Environment", @environment ],
        [ "Team", @team_id ],
        [ "Baseline quarter", @baseline_quarter ],
        [ "Comparator quarter", @comparitor_quarter ],
        [ "Charge class", CHARGE_CLASS ],
        [ "Generic groups", @groups.size ],
        [ "Extracted at", Time.current.iso8601 ]
      ]
    end
  end
end
