# frozen_string_literal: true

require "rack"
require "erb"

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
    { hospital: "North Hospital", department: "Oncology", payor: "Aetna", product: "Alpha;pegfilgrastim;package_size-1", units: 10, cost: 100, margin: 25 },
    { hospital: "North Hospital", department: "Pharmacy", payor: "Cigna", product: "Alpha;pegfilgrastim;package_size-1", units: 4, cost: 40, margin: 9 },
    { hospital: "South Hospital", department: "Oncology", payor: "Aetna", product: "Beta;pegfilgrastim;package_size-2", units: 6, cost: 66, margin: 12 },
    { hospital: "South Hospital", department: "Oncology", payor: "Humana", product: "Beta;pegfilgrastim;package_size-2", units: 3, cost: 30, margin: -4 }
  ].freeze

  QUARTERS = { "Quarter 2 2026" => "11", "Quarter 3 2026" => "12" }.freeze
  FILTERS = {
    "filtered_sites[]" => [ :hospital, "hospital", "select_all_hospitals" ],
    "administration_departments[]" => [ :department, "department", "select_all_administration_departments" ],
    "payor_name[]" => [ :payor, "payor", "select_all_payors" ],
    "extracted_brand_name[]" => [ :product, "brand", "select_all_products" ]
  }.freeze

  attr_reader :versions
  attr_accessor :saved_units_offset

  def initialize
    @versions = []
    @flash = nil
    @saved_units_offset = 0
  end

  def call(env)
    request = Rack::Request.new(env)
    case [ request.request_method, request.path ]
    when [ "GET", "/utilization_reports" ] then page(request)
    when [ "POST", "/update_utilization_versions" ] then save(request)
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
    rows = matching_rows(params)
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
        <p class="cost-dose-total">$<%= rows.sum { |r| r[:cost] } %></p>
        <p class="margin-dose-total">$<%= rows.sum { |r| r[:margin] } %></p>
        <div class="uc-conversion-table-wrap"><table><tbody>
          <% rows.each do |row| %><tr><td><%= h(row[:payor]) %></td><td><%= h(row[:product]) %></td></tr><% end %>
        </tbody></table></div>
        <div class="uc-totals-float-anchor"><table class="uc-totals-float-table"><tfoot><tr>
          <th class="table-cell total_units"><div class="bold-black"><%= rows.sum { |r| r[:units] } + (rows.empty? ? 0 : offset) %></div></th>
          <th><div class="blended_conversion_cost_diff bold-black"><%= rows.empty? ? '' : "$#{rows.sum { |r| r[:cost] } / 10}" %></div></th>
          <th><div class="conversion_blended_margin_diff bold-black"><%= rows.empty? ? '' : "-$#{rows.sum { |r| r[:margin].abs }}" %></div></th>
        </tr></tfoot></table></div>
        <p class="uc-pagination-summary">Showing <%= rows.empty? ? 0 : 1 %>-<%= rows.size %> of <%= rows.size %> records</p>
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
