require "test_helper"

module AI
  class OpenRouterProviderTest < ActiveSupport::TestCase
    setup { @provider = AI::OpenRouterProvider.new(api_key: "k") }

    def sse(frame) = "data: #{frame.to_json}\n\n"
    def delta(text) = sse({ choices: [ { delta: { content: text } } ] })

    test "a streamed answer arrives as cumulative text and settles as a Generation" do
      seen = []
      parts = [ delta("Vouchers "), delta("expire in 30 days [1]."),
                sse({ usage: { total_tokens: 142 } }), "data: [DONE]\n\n" ]

      generation = @provider.consume_stream(parts, model: "m") { |text| seen << text }

      assert_equal [ "Vouchers ", "Vouchers expire in 30 days [1]." ], seen
      assert_equal "Vouchers expire in 30 days [1].", generation.text
      assert_equal 142, generation.total_tokens
      assert generation.covered
    end

    test "a refusal yields nothing until its marker is stripped" do
      seen = []
      parts = "NOT_COVERED The sources do not say.".chars.map { |char| delta(char) }

      generation = @provider.consume_stream(parts, model: "m") { |text| seen << text }

      assert_not generation.covered
      assert_equal "The sources do not say.", generation.text
      assert_equal "T", seen.first
      assert(seen.none? { |text| text.include?("NOT_COVERED") })
    end

    # A frame split across chunk boundaries is a normal case, not a malformed frame.
    test "a frame split across chunk boundaries is not lost" do
      whole = delta("Vouchers expire.")
      seen = []

      @provider.consume_stream([ whole[0, 14], whole[14..] ], model: "m") { |text| seen << text }

      assert_equal [ "Vouchers expire." ], seen
    end

    test "a stream that carried no answer fails rather than settling empty" do
      assert_raises(AI::Provider::RequestFailed) do
        @provider.consume_stream([ "data: [DONE]\n\n" ], model: "m") { |_| }
      end
    end

    test "models are pinned to a version, never to a moving alias" do
      assert_equal "google/gemini-embedding-2", AI::OpenRouterProvider::EMBED_MODEL
      assert_equal "nvidia/nemotron-3-super-120b-a12b:free", AI::OpenRouterProvider::GENERATION_MODEL
    end

    # No balance exists, so a paid pin breaks every account's answers.
    test "the pin is a model this deployment can actually pay for" do
      pin = AI::GenerationModels.find(AI::OpenRouterProvider::GENERATION_MODEL)

      assert pin, "the pin has to be a model the picker lists and a score qualified"
      assert pin.free, "a paid pin spends a balance, and there is none"
    end

    # Measured identical to the direct Gemini adapter so both can serve the same corpus.
    test "the embedding model matches the one the direct adapter uses" do
      assert_equal AI::GeminiProvider::EMBED_MODEL, AI::OpenRouterProvider::EMBED_MODEL.sub("google/", "")
    end

    test "a missing key fails at construction, naming the variable to set" do
      with_env("OPENROUTER_API_KEY" => nil) do
        error = assert_raises(AI::Provider::MissingApiKey) { AI::OpenRouterProvider.new }
        assert_match "OPENROUTER_API_KEY", error.message
      end
    end

    test "the key comes from the adapter's own variable, so vendors' keys coexist" do
      with_env("OPENROUTER_API_KEY" => "k") do
        assert_equal "k", AI::OpenRouterProvider.default_api_key
      end
    end

    # Batch vectors measured identical to per-text calls, so one request is safe.
    test "every text in a batch goes in one request" do
      body = @provider.embed_request_body([ "one", "two", "three" ])

      assert_equal [ "one", "two", "three" ], body[:input]
      assert_equal 1024, body[:dimensions]
      assert_equal AI::OpenRouterProvider::EMBED_MODEL, body[:model]
    end

    # Measured 2026-08-11: OpenRouter forwards no task-type field under any
    # spelling, so sending one would read as a distinction that is not being made.
    test "no task type is sent, because it does not survive the trip" do
      document = @provider.embed_request_body([ "c" ], input_type: "document")
      query = @provider.embed_request_body([ "c" ], input_type: "query")

      assert_equal document, query
      assert_not document.key?(:task_type)
      assert_not document.key?(:taskType)
    end

    # Response index decides order; mislabeling any citation breaks citations forever.
    test "the account's own model is what the batch is embedded with" do
      body = @provider.embed_request_body([ source_chunk("c") ], model: "baai/bge-m3")

      assert_equal "baai/bge-m3", body[:model]
    end

    test "no choice means the pinned model, not a blank one" do
      assert_equal AI::OpenRouterProvider::EMBED_MODEL, @provider.embed_request_body([ source_chunk("c") ], model: nil)[:model]
      assert_equal AI::OpenRouterProvider::EMBED_MODEL, @provider.embed_request_body([ source_chunk("c") ], model: "")[:model]
    end

    # Stamped model tells a partial rebuild from a finished one; inferred would be wrong.
    test "the result names the model that produced it" do
      payload = { "data" => [ { "index" => 0, "embedding" => [ 1.0, 0.0 ] } ], "usage" => {} }

      assert_equal "baai/bge-m3", @provider.parse_embeddings(payload, model: "baai/bge-m3").model
    end

    test "parsed vectors follow the response index, not arrival order" do
      payload = {
        "data" => [
          { "index" => 1, "embedding" => [ 0.0, 1.0 ] },
          { "index" => 0, "embedding" => [ 1.0, 0.0 ] }
        ],
        "usage" => { "prompt_tokens" => 7 }
      }

      embedding = @provider.parse_embeddings(payload)

      assert_equal [ [ 1.0, 0.0 ], [ 0.0, 1.0 ] ], embedding.vectors
      assert_equal 7, embedding.total_tokens
    end

    test "the generation request carries the grounding rules and the thread" do
      history = [ { role: :user, content: "what expires?" }, { role: :assistant, content: "Vouchers do." } ]

      body = @provider.generation_request_body("and codes?", [ source_chunk("Codes are single-use.") ], history: history)

      assert_equal AI::OpenRouterProvider::GENERATION_MODEL, body[:model]
      assert_equal %w[system user assistant user], body[:messages].map { |m| m[:role] }
      assert_match "Cite every claim", body[:messages].first[:content]
      assert_match "and codes?", body[:messages].last[:content]
    end

    test "the conversation's own model is what gets asked for" do
      body = @provider.generation_request_body("q", [ source_chunk("c") ], model: "anthropic/claude-sonnet-5")

      assert_equal "anthropic/claude-sonnet-5", body[:model]
    end

    # Nil or blank model still needs a default, not empty.
    test "no request means the pinned model, not a blank one" do
      assert_equal AI::OpenRouterProvider::GENERATION_MODEL,
                   @provider.generation_request_body("q", [ source_chunk("c") ], model: nil)[:model]
      assert_equal AI::OpenRouterProvider::GENERATION_MODEL,
                   @provider.generation_request_body("q", [ source_chunk("c") ], model: "")[:model]
    end

    # OpenRouter is the authority; forwarding unknown models beats validating a stale list.
    test "an unlisted model is forwarded rather than refused here" do
      assert_equal "someone/未来-model", @provider.generation_request_body("q", [ source_chunk("c") ], model: "someone/未来-model")[:model]
    end

    # Reasoning is billed but unused; low+exclude saves ~84 tokens per question.
    test "reasoning is kept low and excluded from the response" do
      body = @provider.generation_request_body("q", [ source_chunk("c") ])

      assert_equal 2048, body[:max_tokens]
      assert_equal({ effort: "low", exclude: true }, body[:reasoning])
    end

    test "parsed generation returns the text and what it cost" do
      payload = { "choices" => [ { "finish_reason" => "stop", "message" => { "content" => "Vouchers expire [1]." } } ],
                  "usage" => { "total_tokens" => 42 } }

      generation = @provider.parse_generation(payload)

      assert_equal "Vouchers expire [1].", generation.text
      assert_equal 42, generation.total_tokens
    end

    # Caller needs to know what nil resolved to, for quota counting and reporting.
    test "the result names the model that answered, not the one that was asked for" do
      payload = { "choices" => [ { "finish_reason" => "stop", "message" => { "content" => "a [1]." } } ],
                  "usage" => { "total_tokens" => 4 } }

      assert_equal AI::OpenRouterProvider::GENERATION_MODEL, @provider.parse_generation(payload).model
      assert_equal "x/y", @provider.parse_generation(payload, model: "x/y").model
    end

    # Truncation and filtering both read as complete downstream; only AskKnowledge can refuse.
    test "an answer cut short raises rather than passing as complete" do
      payload = { "choices" => [ { "finish_reason" => "length", "message" => { "content" => "Vouchers exp" } } ] }

      assert_raises(AI::Provider::RequestFailed) { @provider.parse_generation(payload) }
    end

    # Empty string on low budget still succeeds upstream; must raise to avoid silent failure.
    test "an empty answer raises rather than reaching the reader as silence" do
      payload = { "choices" => [ { "finish_reason" => "stop", "message" => { "content" => "" } } ] }

      assert_raises(AI::Provider::RequestFailed) { @provider.parse_generation(payload) }
    end

    # Marker check must come after empty check; marker-first would misread bare refusal.
    test "a bare refusal is a refusal, not an empty answer" do
      payload = { "choices" => [ { "finish_reason" => "stop",
                                   "message" => { "content" => AI::Provider::COVERAGE_MARKER } } ],
                  "usage" => { "total_tokens" => 7 } }

      generation = @provider.parse_generation(payload)

      assert_not generation.covered
      assert_empty generation.text
      assert_equal 7, generation.total_tokens, "the refusal was generated and billed like any other answer"
    end

    # Daily cap does not clear until tomorrow; retrying spends all attempts meaninglessly.
    test "a daily free-tier cap is an allowance, not something to retry" do
      body = %({"error":{"message":"Rate limit exceeded: free-models-per-day. Add 10 credits to unlock 1000 free model requests per day","code":429}})

      assert_equal AI::Provider::AllowanceExceeded, AI::OpenRouterProvider.failure_for(429, body)
    end

    test "an upstream pacing us is still worth another attempt" do
      body = %({"error":{"message":"google/gemma-4-31b-it:free is temporarily rate-limited upstream. Please retry shortly."}})

      assert_equal AI::Provider::TransientFailure, AI::OpenRouterProvider.failure_for(429, body)
    end

    # 402 is why chat_messages has a capped status; must not retry an exhausted allowance.
    test "an exhausted allowance is told apart from a fault and from a rate limit" do
      assert_equal AI::Provider::AllowanceExceeded, AI::OpenRouterProvider.failure_for(402)

      [ 429, 500, 502, 503 ].each do |code|
        assert_equal AI::Provider::TransientFailure, AI::OpenRouterProvider.failure_for(code), "#{code} should retry"
      end

      [ 400, 401, 403, 404 ].each do |code|
        assert_equal AI::Provider::RequestFailed, AI::OpenRouterProvider.failure_for(code), "#{code} should not retry"
      end
    end

    # Size limit errors should not record as capped; tomorrow still won't help.
    test "a prompt too large for the key is a fault, not an exhausted allowance" do
      body = %({"error":{"message":"Prompt tokens limit exceeded: 20000 > 5939. To increase, visit https://openrouter.ai/settings/keys","code":402}})

      assert_equal AI::Provider::RequestFailed, AI::OpenRouterProvider.failure_for(402, body)
    end

    test "the adapter is selectable by name like every other" do
      assert_equal AI::OpenRouterProvider, AI::Provider.providers.fetch("openrouter")
    end

    test "it embeds at the width the chunks column was built for" do
      assert_equal AI::Provider::EMBEDDING_DIMENSIONS, @provider.embedding_dimensions
    end
  end
end
