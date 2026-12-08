# frozen_string_literal: true

module CostAnalyticsDetail
  # Billing units per package for a purchase NDC.
  #
  # The biosimilar sheet is not limited to the quarter being validated. Team
  # 198 prices for the MVASI example live on a later accounting period than
  # the Q2 utilization rows. Lookup order is ndc_code, then
  # alternate_ndc_code, then other_ndc_codes. Two different package sizes for
  # the same code are an error.
  class PackageSizes
    def initialize(rows)
      @by_ndc = Hash.new { |hash, key| hash[key] = [] }
      @by_alternate = Hash.new { |hash, key| hash[key] = [] }
      @by_other = Hash.new { |hash, key| hash[key] = [] }
      Array(rows).each do |ndc, alternate, other, package_size|
        index(@by_ndc, ndc, package_size)
        index(@by_alternate, alternate, package_size)
        list_codes(other).each { |code| index(@by_other, code, package_size) }
      end
    end

    # Returns an Integer, :missing, or :multiple.
    def size_for(ndc)
      [ @by_ndc, @by_alternate, @by_other ].each do |index|
        found = hit(index, ndc)
        next if found.nil? || found == :blank

        return found
      end
      :missing
    end

    private

    def index(map, raw, package_size)
      list_codes(raw).each do |code|
        variants(code).each { |key| map[key] << package_size }
      end
    end

    def hit(map, ndc)
      keys = variants(digits(ndc))
      return nil if keys.empty?

      values = keys.flat_map { |key| map[key] }
      return nil if values.empty?

      present = values.compact.uniq
      return :blank if present.empty?
      return :multiple if present.size > 1

      present.first
    end

    def list_codes(raw)
      text = raw.to_s
      return [] if text.strip.empty?

      pieces = text.include?(",") ? text.split(",") : [ text ]
      pieces.filter_map do |piece|
        code = piece.gsub(/\D/, "")
        code if code.length >= 8
      end
    end

    def digits(raw)
      raw.to_s.gsub(/\D/, "")
    end

    def variants(code)
      return [] if code.blank?

      padded = code.length < 11 ? code.rjust(11, "0") : code
      [ code, padded ].uniq
    end
  end
end
