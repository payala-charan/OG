# frozen_string_literal: true

require "httparty"

module FiqAutomation
  # Asks an OpenAI model to review a scenario run's failures: one review per
  # finding (failed scenarios grouped by the same differences) with a plain
  # summary, the likely cause, what to check and the steps to reproduce.
  #
  # Hospital, department, payer/plan and product names never leave this
  # computer: they are replaced by tokens (HOSPITAL_1, PAYER_2, PRODUCT_3 ...)
  # before sending and put back in the answer for the dashboard. Numbers, row
  # ids, drug group, quarter and the steps are sent. What was sent is stored
  # with the review, so a person can check it.
  #
  # The key is read from OPENAI_API_KEY in OG's environment and never stored.
  class AiReview
    ENDPOINT = "https://api.openai.com/v1/chat/completions"
    DEFAULT_MODEL = "gpt-4o-mini"
    MAX_FINDINGS = 12
    MAX_DIFFS_PER_FINDING = 8

    SYSTEM_PROMPT = <<~PROMPT
      You review automated QA results for FIQ, a web app that shows hospitals which biosimilar
      or lower-cost product to convert each drug line to. Its Utilization Reports screen has a
      live screen and saved versions. Features: conversion criterion (Highest margin $, Highest
      % margin, Lowest cost), filters (hospital, product, payer, administration department),
      bulk conversion % (global or on filtered rows), inline row edits (Conv. % or preferred
      product), Reset row edits, Save Version / Resave, and Export (Roll up = what the screen
      shows, Each line = one row per line). Rows may be roll-ups of several lines.

      An automated run applied scenarios and compared: the live screen with its export; the rows
      with the bulk % and edits applied; a saved version with its export; and a saved version
      with the live screen it was saved from (same filters and criterion). Row money values
      may differ by $0.02 and totals by $1 before a difference is reported.

      You get findings: groups of failed scenarios with the same differences. For each finding
      write, in plain English for a QA analyst:
      - summary: 2-3 sentences: what is wrong, on which screen, for which row(s) and values.
      - impact: does money shown to the hospital differ, or only a displayed value? Say which.
      - likely_cause: one or two hypotheses, clearly marked as hypotheses, from the evidence only.
      - what_to_check: 1-3 concrete things to look at in the app or data.
      - reproduce_steps: the given steps, shortened if possible, keeping every exact value.
      - severity: high (money differs), medium (a shown value differs), low (cosmetic).
      - confidence: high, medium or low.
      Also write an overview of 2-4 sentences for the whole run.

      Names of hospitals, departments, payers and products are tokens such as PAYER_1 or
      PRODUCT_2. Keep every token exactly as written. Never invent values that are not given.
      Answer with JSON only:
      {"overview": "...", "findings": [{"key": "...", "summary": "...", "impact": "...",
       "likely_cause": "...", "what_to_check": ["..."], "reproduce_steps": ["..."],
       "severity": "high|medium|low", "confidence": "high|medium|low"}]}
    PROMPT

    # Replaces names with tokens, and back.
    class Masker
      KINDS = { "hospitals" => "HOSPITAL", "departments" => "DEPARTMENT", "payors" => "PAYER", "products" => "PRODUCT" }.freeze

      def initialize
        @tokens = {}
        @counts = Hash.new(0)
      end

      def add(kind, name)
        name = name.to_s.strip
        return if name.length < 2 || @tokens.key?(name)

        prefix = KINDS.fetch(kind)
        @counts[prefix] += 1
        @tokens[name] = "#{prefix}_#{@counts[prefix]}"
      end

      def size = @tokens.size

      def mask(value)
        case value
        when String then mask_string(value)
        when Array then value.map { |item| mask(item) }
        when Hash then value.transform_values { |item| mask(item) }
        else value
        end
      end

      def unmask(value)
        case value
        when String then reverse.reduce(value) { |text, (token, name)| text.gsub(/\b#{Regexp.escape(token)}\b/, name) }
        when Array then value.map { |item| unmask(item) }
        when Hash then value.transform_values { |item| unmask(item) }
        else value
        end
      end

      private

      # Longest names first, so "MEDICARE PART A AND B" is masked before "MEDICARE".
      def mask_string(text)
        @tokens.keys.sort_by { |name| -name.length }.reduce(text) do |result, name|
          result.gsub(/(?<![[:alnum:]])#{Regexp.escape(name)}(?![[:alnum:]])/i, @tokens[name])
        end
      end

      def reverse
        @tokens.invert.sort_by { |token, _name| -token.length }
      end
    end

    def initialize(run, client: nil, api_key: ENV["OPENAI_API_KEY"], model: ENV["FIQ_REVIEW_MODEL"].presence || ENV["OPENAI_MODEL"].presence || DEFAULT_MODEL)
      @run = run
      @client = client || method(:post_to_openai)
      @api_key = api_key
      @model = model
      @explainer = ScenarioExplainer.new(run)
    end

    def call
      findings = @explainer.findings.first(MAX_FINDINGS)
      if findings.empty?
        return store("status" => "done", "overview" => "Every scenario passed, so there is nothing to review.", "findings" => [])
      end
      if @api_key.blank?
        return store("status" => "unavailable", "error" => "Set OPENAI_API_KEY in OG's environment (and restart OG and Sidekiq) to use the AI review.")
      end

      masker = build_masker(findings)
      payload = masker.mask(request_payload(findings))
      store("status" => "running", "model" => @model, "started_at" => Time.current.iso8601)
      answer = parse(@client.call(messages(payload)))
      reviews = Array(answer["findings"]).index_by { |review| review["key"].to_s }

      store(
        "status" => "done",
        "model" => @model,
        "generated_at" => Time.current.iso8601,
        "overview" => masker.unmask(answer["overview"].to_s),
        "findings" => findings.filter_map do |finding|
          review = reviews[finding.key]
          next unless review

          masker.unmask(review.slice("summary", "impact", "likely_cause", "what_to_check", "reproduce_steps", "severity", "confidence"))
                .merge("key" => finding.key)
        end,
        "masked_names" => masker.size,
        "sent" => payload
      )
    rescue StandardError => e
      store("status" => "failed", "model" => @model, "error" => "#{e.class.name.demodulize}: #{e.message.to_s.gsub(@api_key.to_s, '[filtered]').truncate(300)}")
    end

    private

    def store(review)
      @run.update_columns(ai_review: review, updated_at: Time.current)
      review
    end

    def build_masker(findings)
      masker = Masker.new
      @run.tier_counts.to_h.each_value do |info|
        (info["anchor"] || {}).each { |key, value| add_name(masker, key, value) }
      end
      findings.flat_map(&:combinations).each do |combination|
        FiqAutomation::FILTER_KEYS.each { |key| combination.filter_values(key).each { |value| add_name(masker, key, value) } }
        Array((combination.checks || {})["edited_rows"]).each { |edit| add_label(masker, edit["label"]) }
        Array(combination.diffs).each do |diff|
          add_label(masker, diff["label"])
          next unless %w[payer brand product].include?(diff["field"])

          kind = diff["field"] == "payer" ? "payors" : "products"
          [ diff["expected"], diff["actual"] ].each { |text| add_name(masker, kind, ScenarioExplainer.clean_value(text)) }
        end
      end
      masker
    end

    # Product filter values are "brand;generic;package_size-N".
    def add_name(masker, key, value)
      if key == "products"
        value.to_s.split(";").first(2).each { |part| masker.add("products", part) }
        masker.add("products", value)
      else
        masker.add(key, value)
      end
    end

    # "PAYER · BRAND → PRODUCT"
    def add_label(masker, label)
      return if label.blank?

      head, product = label.split(" → ", 2)
      payer, brand = head.to_s.split(" · ", 2)
      masker.add("payors", payer)
      masker.add("products", brand)
      masker.add("products", product)
    end

    def request_payload(findings)
      {
        "drug_group" => Array(@run.groups).join(", "),
        "quarter" => @run.quarter,
        "tolerances" => { "row" => @run.row_tolerance.to_s("F"), "total" => @run.total_tolerance.to_s("F") },
        "scenarios_run" => @explainer.combinations.size,
        "scenarios_passed" => @explainer.combinations.count { |combination| combination.status == "passed" },
        "findings" => findings.map do |finding|
          example = finding.example
          {
            "key" => finding.key,
            "title" => finding.title,
            "severity_by_rule" => finding.severity,
            "failed_scenarios" => finding.combinations.map do |combination|
              { "seq" => combination.seq, "criterion" => combination.strategy, "description" => @explainer.description(combination),
                "filters" => @explainer.filters_text(combination), "failed_checks" => combination.failed_checks.map { |name| ScenarioExplainer.check_label(name) } }
            end,
            "differences" => finding.differences.first(MAX_DIFFS_PER_FINDING).map do |diff|
              { "check" => ScenarioExplainer.check_label(diff["check"]), "row" => diff["label"] || diff["row"], "row_id" => diff["id"] || diff["row"],
                "field" => ScenarioExplainer.field_label(diff["field"]), "expected" => diff["expected"], "actual" => diff["actual"] }
            end,
            "error" => example.status == "error" ? example.error_message : nil,
            "reproduce_steps_of_first_scenario" => @explainer.steps(example)
          }.compact
        end
      }
    end

    def messages(payload)
      [
        { "role" => "system", "content" => SYSTEM_PROMPT },
        { "role" => "user", "content" => JSON.generate(payload) }
      ]
    end

    def parse(content)
      JSON.parse(content.to_s.strip.sub(/\A```(?:json)?/, "").sub(/```\z/, ""))
    rescue JSON::ParserError
      raise Error, "The model did not answer with JSON."
    end

    def post_to_openai(messages)
      response = HTTParty.post(
        ENDPOINT,
        headers: { "Authorization" => "Bearer #{@api_key}", "Content-Type" => "application/json" },
        body: JSON.generate(model: @model, messages: messages, temperature: 0.2, response_format: { type: "json_object" }),
        timeout: 120
      )
      unless response.code.to_i == 200
        message = response.parsed_response.is_a?(Hash) ? response.parsed_response.dig("error", "message") : response.body.to_s
        raise Error, "OpenAI answered #{response.code}: #{message.to_s.truncate(200)}"
      end

      response.parsed_response.dig("choices", 0, "message", "content")
    end
  end
end
