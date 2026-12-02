require "net/http"

module AI
  # One billing relationship per vendor with model named per request,
  # so a fallback is a config change, not a class swap.
  class OpenRouterProvider < Provider
    HOST = "openrouter.ai".freeze
    API_KEY_ENV = "OPENROUTER_API_KEY".freeze
    # Pinned to corpus embedding and measured identical to google.generativeai,
    # so both vendors serve one corpus without re-embed.
    EMBED_MODEL = "google/gemini-embedding-2".freeze
    # Free model for default conversations; a paid pin would 402 every account
    # since this deployment has no balance. Defaults draw on the shared 50-a-day pool.
    GENERATION_MODEL = "nvidia/nemotron-3-super-120b-a12b:free".freeze
    # Reasoning takes most of the budget even when excluded from response.
    # At 1024 the answer's margin flips; at 2048 it settles.
    MAX_OUTPUT_TOKENS = 2048
    # Reasoning is billed whether or not it comes back, and none of it is used
    # here: 204 completion tokens this way against 288 with it left alone.
    REASONING = { effort: "low", exclude: true }.freeze

    ROLES = { user: "user", assistant: "assistant" }.freeze

    def self.default_api_key
      ENV[API_KEY_ENV]
    end

    # Free tier 429 answers "daily quota" (404 means balance). Status codes collide
    # with transient upstream issues, so the body distinguishes them.
    DAILY_CAP_MESSAGE = /free-models-per-day/i

    # 402 can mean balance (settles tomorrow) or prompt ceiling (settles on shrink).
    # This message means the latter, not a balance.
    PROMPT_LIMIT_MESSAGE = /prompt tokens limit exceeded/i

    # Distinguish which 402 or 429 this is: permanent (RequestFailed) or will
    # retry (TransientFailure). Daily quota and prompt ceiling need different answers.
    def self.failure_for(code, body = nil)
      code = code.to_i
      return Provider::RequestFailed if code == 402 && body.to_s.match?(PROMPT_LIMIT_MESSAGE)
      return Provider::AllowanceExceeded if code == 402
      return Provider::AllowanceExceeded if code == 429 && body.to_s.match?(DAILY_CAP_MESSAGE)

      code == 429 || code >= 500 ? Provider::TransientFailure : Provider::RequestFailed
    end

    def initialize(api_key: self.class.default_api_key)
      raise MissingApiKey, "set #{API_KEY_ENV} (or the account's own ai_api_key) to use the openrouter provider" if api_key.blank?
      super
    end

    # One request for the whole batch, unlike the direct adapter: Gemini offers no
    # synchronous batch endpoint and this endpoint takes an array.
    def embed(texts, input_type: "document", model: nil)
      parse_embeddings(post("embeddings", embed_request_body(Array(texts), input_type: input_type, model: model)),
                       model: embed_model_for(model))
    end

    # input_type is accepted but unused; upstream does not distinguish task types.
    def embed_request_body(texts, input_type: "document", model: nil)
      { model: embed_model_for(model), input: texts, dimensions: embedding_dimensions }
    end

    # No validation here; the endpoint knows its catalogue. AI::EmbeddingModels
    # limits what an account may choose, separate concern.
    def embed_model_for(requested)
      requested.presence || EMBED_MODEL
    end

    def parse_embeddings(payload, model: EMBED_MODEL)
      rows = Array(payload["data"]).sort_by { |row| row["index"].to_i }
      Embedding.new(
        vectors: rows.map { |row| row["embedding"] },
        total_tokens: payload.dig("usage", "prompt_tokens").to_i,
        model: model
      )
    end

    # With a block, answer is streamed; reasoning takes ~1.5s upfront, then block
    # sees cumulative clean text. Without block, response is parsed after completion.
    def generate(question, chunks, history: [], model: nil, &progress)
      body = generation_request_body(question, chunks, history: history, model: model)
      model_id = generation_model_for(model)
      return parse_generation(post("chat/completions", body), model: model_id) unless progress

      stream_generation(body, model: model_id, &progress)
    end

    STREAM_DATA_PREFIX = "data: ".freeze
    STREAM_DONE = "[DONE]".freeze

    # Split from HTTP call for testability. Takes raw chunks and yields cumulative
    # cleaned text.
    def consume_stream(parts, model:)
      text = +""
      total_tokens = 0
      pending = +""

      parts.each do |part|
        pending << part
        # A chunk boundary can fall inside a frame, so the tail waits for its
        # newline rather than being parsed as a malformed one.
        while (newline = pending.index("\n"))
          line = pending.slice!(0..newline)
          total_tokens = consume_stream_line(line, text, total_tokens) { |clean| yield clean }
        end
      end
      total_tokens = consume_stream_line(pending, text, total_tokens) { |clean| yield clean } if pending.present?

      raise RequestFailed, "OpenRouter streamed no answer" if text.blank?

      generation_for(text: text, total_tokens: total_tokens, model: model)
    end

    # Appends this frame's delta to `text` in place and returns the token count,
    # which only the final frame carries.
    def consume_stream_line(line, text, total_tokens)
      frame = stream_frame(line)
      return total_tokens if frame.nil?

      # The last frame carries the usage and no content, so the count is taken
      # before the early return that keeps it from yielding the same text twice.
      total = frame["usage"] ? frame.dig("usage", "total_tokens").to_i : total_tokens
      delta = frame.dig("choices", 0, "delta", "content").to_s
      return total if delta.empty?

      text << delta
      return total if self.class.undecided_coverage_prefix?(text)

      clean = text.sub(LEADING_COVERAGE_MARKER, "")
      yield clean if clean.present?
      total
    end

    def stream_frame(line)
      return nil unless line.start_with?(STREAM_DATA_PREFIX)

      payload = line.delete_prefix(STREAM_DATA_PREFIX).strip
      return nil if payload.empty? || payload == STREAM_DONE

      JSON.parse(payload)
    rescue JSON::ParserError
      nil
    end

    # No list is checked here. OpenRouter serves 402 models and answers 400 for the
    # rest, which is a better authority than a copy of its catalogue kept in the app.
    def generation_model_for(requested)
      requested.presence || GENERATION_MODEL
    end

    # Stateless: full transcript sent every time, so upstream changes mid-conversation
    # without leaving it behind.
    def generation_request_body(question, chunks, history: [], model: nil)
      turns = history.map { |turn| { role: ROLES.fetch(turn[:role]), content: turn[:content] } }

      {
        model: generation_model_for(model),
        messages: [ { role: "system", content: generation_system_prompt } ] + turns +
                  [ { role: "user", content: generation_prompt(question, chunks) } ],
        max_tokens: MAX_OUTPUT_TOKENS,
        reasoning: REASONING
      }
    end

    # Raises on incomplete answer. Empty response with success status means
    # reasoning consumed the token budget.
    def parse_generation(payload, model: GENERATION_MODEL)
      choice = payload.dig("choices", 0)
      text = choice&.dig("message", "content")
      raise RequestFailed, "OpenRouter returned no answer: #{payload.except('usage').to_json[0, 200]}" if text.blank?

      finish = choice["finish_reason"]
      raise RequestFailed, "OpenRouter stopped early (#{finish})" unless finish.nil? || finish == "stop"

      generation_for(text: text, total_tokens: payload.dig("usage", "total_tokens").to_i, model: model)
    end

    private

    def stream_generation(body, model:, &progress)
      uri = URI("https://#{HOST}/api/v1/chat/completions")
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, read_timeout: 120) do |http|
        request = Net::HTTP::Post.new(uri, "Content-Type" => "application/json",
                                           "Accept" => "text/event-stream",
                                           "Authorization" => "Bearer #{@api_key}")
        request.body = body.merge(stream: true, stream_options: { include_usage: true }).to_json

        http.request(request) do |response|
          unless response.is_a?(Net::HTTPSuccess)
            payload = response.read_body
            raise self.class.failure_for(response.code, payload), "OpenRouter #{response.code}: #{payload.to_s[0, 200]}"
          end

          return consume_stream(response.enum_for(:read_body), model: model, &progress)
        end
      end
    end

    def post(path, body)
      uri = URI("https://#{HOST}/api/v1/#{path}")
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      request = Net::HTTP::Post.new(uri, "Content-Type" => "application/json",
                                         "Authorization" => "Bearer #{@api_key}")
      request.body = body.to_json
      response = http.request(request)
      unless response.is_a?(Net::HTTPSuccess)
        raise self.class.failure_for(response.code, response.body), "OpenRouter #{response.code}: #{response.body.to_s[0, 200]}"
      end
      JSON.parse(response.body)
    end
  end
end
