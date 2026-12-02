require "net/http"

module AI
  # Single-vendor cloud provider: Gemini embeds and generates, so an
  # account needs one key. Probed live against the API on 2026-08-04.
  class GeminiProvider < Provider
    HOST = "generativelanguage.googleapis.com".freeze
    API_KEY_ENV = "GEMINI_API_KEY".freeze
    # Pinned, not env-tunable: the golden set only compares across runs if the
    # model cannot change underneath it. A new vendor brings its own pins.
    EMBED_MODEL = "gemini-embedding-2".freeze
    GENERATION_MODEL = "gemini-3.6-flash".freeze
    TASK_TYPES = { "document" => "RETRIEVAL_DOCUMENT", "query" => "RETRIEVAL_QUERY" }.freeze
    MAX_OUTPUT_TOKENS = 1024
    # Grounded answers over retrieved chunks need little deliberation, and thinking
    # is billed: the same question cost 188 total tokens at "low" against 254 at "high".
    THINKING_LEVEL = "low".freeze

    def self.default_api_key
      ENV[API_KEY_ENV]
    end

    # Transient failures (429, 5xx) succeed on retry; others are verdict on the request.
    def self.failure_for(code)
      code = code.to_i
      code == 429 || code >= 500 ? Provider::TransientFailure : Provider::RequestFailed
    end

    # Fails here rather than as an opaque HTTP 400 from an embed job later, which
    # is the whole difference between a swap that is easy and one that is not.
    def initialize(api_key: self.class.default_api_key)
      raise MissingApiKey, "set #{API_KEY_ENV} (or the account's own ai_api_key) to use the gemini provider" if api_key.blank?
      super
    end

    # One call per text: the API offers no synchronous batch endpoint, only
    # asyncBatchEmbedContent, which is a job to poll rather than a request.
    def embed(texts, input_type: "document", model: nil)
      served = embed_model_for(model)
      parse_embeddings(texts.map { |text| post(served, "embedContent", embed_request_body(text, input_type: input_type)) },
                       model: served)
    end

    # Embedding on the pin stamps chunks with a model that never built them,
    # making false rebuilds look finished.
    def embed_model_for(requested)
      return EMBED_MODEL if requested.blank? || requested == EMBED_MODEL

      raise UnknownModel, "#{self.class.name} cannot serve #{requested.inspect}; it serves #{EMBED_MODEL.inspect}"
    end

    def embed_request_body(text, input_type:)
      task_type = TASK_TYPES.fetch(input_type) { raise ArgumentError, "unknown input type #{input_type.inspect}" }
      { content: { parts: [ { text: text } ] }, taskType: task_type, outputDimensionality: embedding_dimensions }
    end

    def parse_embeddings(payloads, model: EMBED_MODEL)
      Embedding.new(
        vectors: payloads.map { |payload| payload.dig("embedding", "values") },
        total_tokens: payloads.sum { |payload| payload.dig("usageMetadata", "promptTokenCount").to_i },
        model: model
      )
    end

    def generate(question, chunks, history: [], model: nil)
      parse_generation(post(generation_model_for(model), "generateContent",
                            generation_request_body(question, chunks, history: history)),
                       model: generation_model_for(model))
    end

    # This vendor's models lack prefix; answering on the pin would mislabel the answer.
    def generation_model_for(requested)
      return GENERATION_MODEL if requested.blank? || requested == GENERATION_MODEL

      raise UnknownModel, "#{self.class.name} cannot serve #{requested.inspect}; it serves #{GENERATION_MODEL.inspect}"
    end

    # generateContent is stateless, so every turn is resent. Holding the transcript
    # here rather than at the vendor is what lets the vendor be swapped.
    ROLES = { user: "user", assistant: "model" }.freeze

    def generation_request_body(question, chunks, history: [])
      turns = history.map { |turn| { role: ROLES.fetch(turn[:role]), parts: [ { text: turn[:content] } ] } }

      {
        systemInstruction: { parts: [ { text: generation_system_prompt } ] },
        contents: turns + [ { role: ROLES.fetch(:user), parts: [ { text: generation_prompt(question, chunks) } ] } ],
        generationConfig: {
          maxOutputTokens: MAX_OUTPUT_TOKENS,
          thinkingConfig: { thinkingLevel: THINKING_LEVEL }
        }
      }
    end

    # Safety-filtered and truncated responses must raise, not return plausible partial answers.
    def parse_generation(payload, model: GENERATION_MODEL)
      candidate = payload.dig("candidates", 0)
      parts = candidate&.dig("content", "parts")
      raise RequestFailed, "Gemini returned no answer: #{payload.except('usageMetadata').to_json[0, 200]}" if parts.blank?

      finish = candidate["finishReason"]
      raise RequestFailed, "Gemini stopped early (#{finish})" unless finish.nil? || finish == "STOP"

      generation_for(
        text: parts.filter_map { |part| part["text"] }.join,
        total_tokens: payload.dig("usageMetadata", "totalTokenCount").to_i,
        model: model
      )
    end

    private

    def post(model, method, body)
      uri = URI("https://#{HOST}/v1beta/models/#{model}:#{method}")
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      request = Net::HTTP::Post.new(uri, "Content-Type" => "application/json", "x-goog-api-key" => @api_key.to_s)
      request.body = body.to_json
      response = http.request(request)
      unless response.is_a?(Net::HTTPSuccess)
        raise self.class.failure_for(response.code), "Gemini #{response.code}: #{response.body.to_s[0, 200]}"
      end
      JSON.parse(response.body)
    end
  end
end
