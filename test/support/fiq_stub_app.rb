# frozen_string_literal: true

require "rack"
require "erb"
require "caxlsx"

# A small stand-in for FIQ's Utilization Reports screen. It has the same
# selectors and the same two ways of changing the page that FIQ has:
#
#   * strategy cards load a new page (FIQ does a Turbo visit);
#   * the filter Apply button swaps the screen in place after a fetch, and the
#     URL changes before the new screen arrives (FIQ's "soft navigation").
#
# Saving posts a form and redirects, and a name already used for the same group
# is refused with a flash, like FIQ. It holds no real data and writes nowhere.
class FiqStubApp
  ROWS = [
    { id: 1, hospital: "North Hospital", department: "Oncology", payor: "Aetna", product: "Alpha;pegfilgrastim;package_size-1", units: 10, cost: 100, margin: 25 },
    { id: 2, hospital: "North Hospital", department: "Pharmacy", payor: "Cigna", product: "Alpha;pegfilgrastim;package_size-1", units: 4, cost: 40, margin: 9 },
    { id: 3, hospital: "South Hospital", department: "Oncology", payor: "Aetna", product: "Beta;pegfilgrastim;package_size-2", units: 6, cost: 66, margin: 12 },
    { id: 4, hospital: "South Hospital", department: "Oncology", payor: "Humana", product: "Beta;pegfilgrastim;package_size-2", units: 3, cost: 30, margin: -4 }
  ].freeze

  QUARTERS = { "Quarter 2 2026" => "11", "Quarter 3 2026" => "12" }.freeze
  FILTERS = {
    "filtered_sites[]" => [ :hospital, "hospital", "select_all_hospitals" ],
    "administration_departments[]" => [ :department, "department", "select_all_administration_departments" ],
    "payor_name[]" => [ :payor, "payor", "select_all_payors" ],
    "extracted_brand_name[]" => [ :product, "brand", "select_all_products" ]
  }.freeze

  PER_PAGE = 3

  attr_reader :versions, :deleted_versions
  attr_accessor :saved_units_offset, :bulk_percent, :export_cost_offset, :no_product_ids

  def initialize
    @versions = []
    @deleted_versions = []
    @flash = nil
    @saved_units_offset = 0
    @bulk_percent = 100
    @export_cost_offset = 0
    @no_product_ids = []
  end

  def call(env)
    request = Rack::Request.new(env)
    case [ request.request_method, request.path ]
    when [ "GET", "/utilization_reports" ] then page(request)
    when [ "POST", "/update_utilization_versions" ] then save(request)
    when [ "POST", "/update_conversion_percentages" ] then bulk(request)
    when [ "POST", "/utilization_report_export" ] then export(request)
    when [ "POST", "/delete_version" ] then delete_version(request)
    else [ 404, { "content-type" => "text/plain" }, [ "not found" ] ]
    end
  end

  private

  def page(request)
    params = Rack::Utils.parse_nested_query(request.query_string)
    html = render_page(params)
    [ 200, { "content-type" => "text/html; charset=utf-8" }, [ html ] ]
  end

  def save(request)
    params = Rack::Utils.parse_nested_query(request.body.read)
    group = params["group"]
    name = params["version_name"].to_s
    if @versions.any? { |version| version[:group] == group && version[:version_name] == name }
      @flash = "#{name} already exists. Please choose another version name."
      return [ 302, { "location" => request.referer || "/" }, [] ]
    end

    id = @versions.size + 101
    @versions << { id: id, group: group, version_name: name, name: params["name"], strategy: params["strategy"], params: params }
    @flash = "Saved Version Successfully"
    query = { "group" => group, "quarter" => params["quarter"], "version_name" => name, "history_id" => id, "strategy" => params["strategy"] }
    FILTERS.each_key { |key| query[key.delete_suffix("[]")] = params[key.delete_suffix("[]")] if params[key.delete_suffix("[]")] }
    [ 302, { "location" => "/utilization_reports?#{Rack::Utils.build_nested_query(query.compact)}" }, [] ]
  end

  def bulk(request)
    params = Rack::Utils.parse_nested_query(request.body.read)
    @bulk_percent = (params["percentage_option"] == "custom" ? params["global_percentage"] : params["percentage_option"]).to_i
    [ 302, { "location" => request.referer || "/" }, [] ]
  end

  def delete_version(request)
    params = Rack::Utils.parse_nested_query(request.body.read)
    @deleted_versions << params["id"].to_s
    [ 302, { "location" => request.referer || "/" }, [] ]
  end

  # The same rows as the screen, as FIQ's export: header, rows, TOTAL row.
  def export(request)
    params = request.POST # the page posts FormData, which is multipart
    rows = matching_rows(params)
    package = Axlsx::Package.new
    package.workbook.add_worksheet(name: "UTILIZATION REPORT") do |sheet|
      sheet.add_row [ "HOSPITAL_NAME", "BRAND NAME", "BENEFIT PLAN NAME", "ADMINISTRATION_DEPARTMENT", "PRIMARY PAYOR NAME", "TOTAL UNITS",
                      "TOTAL PRODUCT COST", "TOTAL MARGIN", "CONVERSION PRODUCT", "CONVERSION PERCENTAGE",
                      "BLENDED CONVERSION COST DIFFERENCE", "BLENDED CONVERSION MARGIN DIFFERENCE" ]
      rows.each do |row|
        sheet.add_row [ row[:hospital], brand(row), row[:payor], row[:department], row[:payor], row[:units].to_f,
                        money(row[:cost]), money(row[:margin]), "Biosim", bulk_percent,
                        money(cost_diff(row) + export_cost_offset), money(margin_diff(row)) ]
      end
      sheet.add_row [ "TOTAL", "", "", "", "", rows.sum { |r| r[:units] }, money(rows.sum { |r| r[:cost] }), money(rows.sum { |r| r[:margin] }), "", "",
                      money(rows.sum { |r| cost_diff(r) } + export_cost_offset * rows.size), money(rows.sum { |r| margin_diff(r) }) ]
    end
    [ 200, { "content-type" => "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" }, [ package.to_stream.read ] ]
  end

  def brand(row)
    row[:product].split(";").first
  end

  def cost_diff(row)
    row[:cost] / 10.0
  end

  def margin_diff(row)
    -row[:margin].abs.to_f
  end

  def money(value)
    format("%s$%.2f", value.negative? ? "-" : "", value.abs)
  end

  def selected(params, key)
    Array(params[key.delete_suffix("[]")]).map(&:to_s)
  end

  def matching_rows(params)
    ROWS.select do |row|
      FILTERS.all? do |key, (field, _prefix, _all)|
        wanted = selected(params, key)
        wanted.empty? || wanted.include?(row[field])
      end
    end
  end

  def options(field)
    ROWS.map { |row| row[field] }.uniq
  end

  def render_page(params)
    all_rows = matching_rows(params)
    pages = [ (all_rows.size.to_f / PER_PAGE).ceil, 1 ].max
    page = [ [ params["page"].to_i, 1 ].max, pages ].min
    rows = all_rows.slice((page - 1) * PER_PAGE, PER_PAGE) || []
    saved = params["version_name"].present?
    offset = saved ? saved_units_offset : 0
    strategy = params["strategy"].to_s
    flash = @flash
    @flash = nil
    quarter = params["quarter"].presence || "12"
    ERB.new(TEMPLATE).result(binding)
  end

  def h(value)
    ERB::Util.html_escape(value)
  end

  TEMPLATE = <<~'HTML'
    <!doctype html>
    <html><head><meta charset="utf-8"><title>Stub FIQ</title></head>
    <body>
    <% if flash %><div data-controller="flash" class="flash"><div><%= h(flash) %></div></div>
    <script>setTimeout(function () { document.querySelectorAll('[data-controller="flash"]').forEach(function (n) { n.remove(); }); }, 2500);</script><% end %>
    <div class="uc-payer-workspace">
    <div id="uc-utilization-main-view">
      <div class="uc-page-header">
        <% unless saved %>
          <div id="monthFilterDropdown" class="hidden">
            <% QUARTERS.each do |name, id| %>
              <a class="uc-quarter-option <%= 'uc-quarter-option--active' if id == quarter %>" href="/utilization_reports?group=<%= h(params['group']) %>&quarter=<%= id %>&quarter_name=<%= h(name) %>"><span><%= h(name) %></span></a>
            <% end %>
          </div>
          <button id="save-version-btn" type="button">Save Version</button>
          <div id="save-version-dropdown" class="hidden">
            <form action="/update_utilization_versions" method="post">
              <input type="hidden" name="group" value="<%= h(params['group']) %>">
              <input type="hidden" name="quarter" value="<%= h(quarter) %>">
              <% FILTERS.each_key do |key| %><% selected(params, key).each do |value| %><input type="hidden" name="<%= key %>" value="<%= h(value) %>"><% end %><% end %>
              <% if strategy != '' %><input type="hidden" name="strategy" value="<%= h(strategy) %>"><% end %>
              <input type="text" name="name" required>
              <input type="text" name="version_name" required>
              <button type="submit">Save</button>
            </form>
          </div>
        <% else %>
          <p>Version: <%= h(params['version_name']) %></p>
        <% end %>
      </div>
      <aside id="uc-rail" class="uc-rail">
        <div id="strategyDropdown">
          <form id="strategyForm" data-initial-strategy="<%= h(strategy) %>">
            <input type="hidden" id="uc_strategy_value" value="<%= h(strategy) %>">
            <% %w[highest_margin percent_margin low_cost].each do |key| %>
              <button type="button" class="uc-strategy-card" data-strategy="<%= key %>"><%= key %></button>
            <% end %>
            <button type="submit" id="strategySubmitBtn" disabled>Apply</button>
          </form>
        </div>
        <div id="uc-rail-filter-mount"><button type="button" id="uc-rail-filter-toggle" aria-expanded="false">Filter</button></div>
        <form id="uc-conversion-filter-form" action="/utilization_reports" method="get">
          <input type="hidden" name="group" value="<%= h(params['group']) %>">
          <input type="hidden" name="quarter" value="<%= h(quarter) %>">
          <% if strategy != '' %><input type="hidden" name="strategy" value="<%= h(strategy) %>"><% end %>
        </form>
      </aside>
      <div class="uc-main-panel">
        <p class="cost-dose-total">$<%= all_rows.sum { |r| r[:cost] } %></p>
        <p class="margin-dose-total">$<%= all_rows.sum { |r| r[:margin] } %></p>
        <div class="uc-conversion-table-wrap"><table><tbody>
          <% rows.each do |row| %><tr>
            <td class="payor_name table-cell"><%= h(row[:payor]) %></td>
            <td class="uc-quarter-col table-cell"><%= h(brand(row)) %></td>
            <td class="conversion_product"><span class="uc-preferred-name">Biosim</span>
              <% if no_product_ids.include?(row[:id]) %><select class="conversion-product" data-id="<%= row[:id] %>"><option value="no_product" selected>no_product</option></select><% else %><select class="conversion-product" data-id="<%= row[:id] %>"><option value="Biosim">Biosim</option><option value="Other">Other</option></select><% end %></td>
            <td class="total_units table-cell"><%= row[:units].to_f.round(2) %></td>
            <td class="conversion_percentage"><span class="uc-conv-cell"><input type="range" class="uc-row-percent-range" value="<%= bulk_percent %>">
              <input type="hidden" class="conversion-percentage" id="conversion_percentage_<%= row[:id] %>" data-id="<%= row[:id] %>" value="<%= bulk_percent %>"></span></td>
            <td><div class="blended-cost-diff-value"><%= money(cost_diff(row)) %></div></td>
            <td><div class="conversion-blended-margin-diff-value"><%= money(margin_diff(row)) %></div></td>
          </tr><% end %>
        </tbody></table></div>
        <div class="uc-totals-float-anchor"><table class="uc-totals-float-table"><tfoot><tr>
          <th class="table-cell total_units"><div class="bold-black"><%= all_rows.sum { |r| r[:units] } + (all_rows.empty? ? 0 : offset) %></div></th>
          <th><div class="blended_conversion_cost_diff bold-black"><%= all_rows.empty? ? '' : "$#{all_rows.sum { |r| r[:cost] } / 10}" %></div></th>
          <th><div class="conversion_blended_margin_diff bold-black"><%= all_rows.empty? ? '' : "-$#{all_rows.sum { |r| r[:margin].abs }}" %></div></th>
        </tr></tfoot></table></div>
        <p class="uc-pagination-summary">Showing <%= rows.empty? ? 0 : (page - 1) * PER_PAGE + 1 %>-<%= (page - 1) * PER_PAGE + rows.size %> of <%= all_rows.size %> records</p>
        <div class="uc-pagination-nav"><% (1..pages).each do |number| %><a href="?<%= h(Rack::Utils.build_nested_query(params.merge('page' => number))) %>"><%= number %></a><% end %></div>
        <p class="uc-pagination-page">Page <%= page %> of <%= pages %></p>
        <form id="export_xlsx_form" action="/utilization_report_export" method="post">
          <input type="hidden" name="group" value="<%= h(params['group']) %>">
          <% FILTERS.each_key do |key| %><% selected(params, key).each do |value| %><input type="hidden" name="<%= key %>" value="<%= h(value) %>"><% end %><% end %>
          <input type="radio" name="export_mode" value="grouped" checked><input type="radio" name="export_mode" value="individual">
          <input type="text" name="custom_filename">
        </form>
        <div id="percentageDropdown">
          <form id="percentageForm" action="/update_conversion_percentages" method="post">
            <input type="radio" name="percentage_option" value="custom" id="custom_percentage">
            <input type="number" name="global_percentage" id="percentageInput" disabled>
            <input type="radio" name="percentage_option" value="100" id="default_percentage">
            <button type="submit" id="applyBtn">Apply</button>
          </form>
        </div>
      </div>
    </div>
    <div id="uc-rail-filter-panel" hidden>
      <% FILTERS.each do |key, (field, prefix, all_id)| %>
        <div>
          <input type="checkbox" id="<%= all_id %>">
          <% options(field).each do |value| %>
            <input type="checkbox" form="uc-conversion-filter-form" name="<%= key %>" value="<%= h(value) %>" class="<%= prefix %>-checkbox" <%= 'checked' if selected(params, key).include?(value) %>>
          <% end %>
        </div>
      <% end %>
      <button type="submit" class="uc-conversion-filter-submit" form="uc-conversion-filter-form">Apply</button>
    </div>
    </div>
    <script>
      window.ucUtilizationSoftNavInFlight = false;
      document.addEventListener('click', function (event) {
        var card = event.target.closest('.uc-strategy-card');
        if (card) {
          var url = new URL(window.location.href);
          url.searchParams.set('strategy', card.dataset.strategy);
          window.location.assign(url.toString());
          return;
        }
        if (event.target.closest('#uc-rail-filter-toggle')) {
          var panel = document.getElementById('uc-rail-filter-panel');
          panel.hidden = !panel.hidden;
          return;
        }
        if (event.target.closest('#save-version-btn')) {
          document.getElementById('save-version-dropdown').classList.toggle('hidden');
          return;
        }
        if (event.target.closest('.uc-conversion-filter-submit')) {
          event.preventDefault();
          softNavigate();
        }
      });
      document.addEventListener('change', function (event) {
        var all = event.target.closest('input[id^="select_all_"]');
        if (!all) return;
        all.parentElement.querySelectorAll('input[name]').forEach(function (box) { box.checked = all.checked; });
      });
      function softNavigate() {
        var form = document.getElementById('uc-conversion-filter-form');
        var next = new URL(form.action, window.location.origin);
        next.search = new URLSearchParams(new FormData(form)).toString();
        history.pushState(null, '', next.pathname + next.search);
        window.ucUtilizationSoftNavInFlight = true;
        fetch(next.toString()).then(function (r) { return r.text(); }).then(function (html) {
          return new Promise(function (resolve) { setTimeout(function () { resolve(html); }, 400); });
        }).then(function (html) {
          var doc = new DOMParser().parseFromString(html, 'text/html');
          document.getElementById('uc-utilization-main-view').innerHTML = doc.getElementById('uc-utilization-main-view').innerHTML;
          document.getElementById('uc-rail-filter-panel').replaceWith(document.importNode(doc.getElementById('uc-rail-filter-panel'), true));
          window.ucUtilizationSoftNavInFlight = false;
        });
      }
    </script>
    </body></html>
  HTML
end
