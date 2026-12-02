require "test_helper"

module AI
  class GeminiProviderTest < ActiveSupport::TestCase
    setup { @provider = AI::GeminiProvider.new(api_key: "k") }

    test "models are pinned to a version, never to a moving alias" do
      assert_equal "gemini-embedding-2", AI::GeminiProvider::EMBED_MODEL
      assert_equal "gemini-3.6-flash", AI::GeminiProvider::GENERATION_MODEL
    end

    test "a missing key fails at construction, naming the variable to set" do
      # Otherwise the mistake surfaces as an opaque HTTP 400 from a later job.
      with_env("GEMINI_API_KEY" => nil) do
        error = assert_raises(AI::Provider::MissingApiKey) { AI::GeminiProvider.new }
        assert_match "GEMINI_API_KEY", error.message
      end
    end

    test "the key comes from the adapter's own variable, so vendors' keys coexist" do
      with_env("GEMINI_API_KEY" => "k") do
        assert_equal "k", AI::GeminiProvider.default_api_key
      end
    end

    test "the embed request pins the dimension the chunks column was built for" do
      body = @provider.embed_request_body("chunk text", input_type: "document")

      assert_equal 1024, body[:outputDimensionality]
      assert_equal "chunk text", body.dig(:content, :parts, 0, :text)
    end

    test "documents and queries embed under their own task types" do
      # Currently ignored by gemini-embedding-2, but kept for the next model that honors it.
      assert_equal "RETRIEVAL_DOCUMENT", @provider.embed_request_body("c", input_type: "document")[:taskType]
      assert_equal "RETRIEVAL_QUERY", @provider.embed_request_body("q", input_type: "query")[:taskType]
    end

    # Refusing prevents mis-stamping chunks with a model name that didn't build them.
    test "an embedding model from another namespace is refused, not quietly swapped" do
      error = assert_raises(AI::Provider::UnknownModel) do
        @provider.embed([ source_chunk("c") ], model: "google/gemini-embedding-2")
      end

      assert_match "google/gemini-embedding-2", error.message
    end

    test "its own model, or none at all, is what this adapter embeds with" do
      assert_equal AI::GeminiProvider::EMBED_MODEL, @provider.embed_model_for(AI::GeminiProvider::EMBED_MODEL)
      assert_equal AI::GeminiProvider::EMBED_MODEL, @provider.embed_model_for(nil)
    end

    test "an unknown input type raises instead of silently embedding as a document" do
      assert_raises(ArgumentError) { @provider.embed_request_body("q", input_type: "wat") }
    end

    # Status determines retry eligibility: 429 warrants retry, 400 doesn't.
    test "a rate limit and a server fault earn another attempt" do
      [ 429, 500, 502, 503, 504 ].each do |code|
        assert_equal AI::Provider::TransientFailure, AI::GeminiProvider.failure_for(code),
                     "#{code} should be retried"
      end
    end

    test "a request the upstream refused on its merits is not retried" do
      [ 400, 401, 403, 404, 422 ].each do |code|
        assert_equal AI::Provider::RequestFailed, AI::GeminiProvider.failure_for(code),
                     "#{code} should not be retried"
      end
    end

    test "parsed vectors keep request order and sum their metered tokens" do
      # One call per text. Reordering would mislabel chunks mapped by array position.
      payloads = [
        { "embedding" => { "values" => [ 1.0, 0.0 ] }, "usageMetadata" => { "promptTokenCount" => 3 } },
        { "embedding" => { "values" => [ 0.0, 1.0 ] }, "usageMetadata" => { "promptTokenCount" => 4 } }
      ]

      result = @provider.parse_embeddings(payloads)

      assert_equal [ [ 1.0, 0.0 ], [ 0.0, 1.0 ] ], result.vectors
      assert_equal 7, result.total_tokens
    end

    test "the generation request carries the grounding prompt and keeps thinking cheap" do
      body = @provider.generation_request_body("what expires?", [ source_chunk("Vouchers expire.") ])

      assert_equal "low", body.dig(:generationConfig, :thinkingConfig, :thinkingLevel)
      assert_match "Cite every claim", body.dig(:systemInstruction, :parts, 0, :text)
      assert_match %(<source id="1"), body.dig(:contents, 0, :parts, 0, :text)
      assert_match "Question: what expires?", body.dig(:contents, 0, :parts, 0, :text)
    end

    test "history becomes earlier turns, with the grounded question last" do
      # Gemini calls the assistant side "model". Translation stays here to keep app vendor-neutral.
      history = [ { role: :user, content: "what expires?" }, { role: :assistant, content: "Vouchers do." } ]

      contents = @provider.generation_request_body("how long?", [ source_chunk("30 days.") ], history: history)[:contents]

      assert_equal %w[user model user], contents.map { |turn| turn[:role] }
      assert_equal "what expires?", contents[0].dig(:parts, 0, :text)
      assert_equal "Vouchers do.", contents[1].dig(:parts, 0, :text)
      assert_match "Question: how long?", contents[2].dig(:parts, 0, :text)
    end

    test "sources ride only on the current turn, never on an earlier one" do
      # Earlier turns are conversation, not evidence. Sourcing them lets a follow-up cite outdated text.
      history = [ { role: :user, content: "what expires?" }, { role: :assistant, content: "Vouchers do." } ]

      contents = @provider.generation_request_body("how long?", [ source_chunk("30 days.") ], history: history)[:contents]

      assert_no_match %r{<source}, contents[0].dig(:parts, 0, :text)
      assert_no_match %r{<source}, contents[1].dig(:parts, 0, :text)
      assert_match %(<source id="1"), contents[2].dig(:parts, 0, :text)
    end

    test "a first question sends one turn and no history scaffolding" do
      contents = @provider.generation_request_body("what expires?", [ source_chunk("Vouchers expire.") ])[:contents]

      assert_equal 1, contents.length
      assert_equal "user", contents[0][:role]
    end

    # Refusing prevents showing readers a model name with no link to the actual generation.
    test "a model from another namespace is refused, not quietly swapped" do
      error = assert_raises(AI::Provider::UnknownModel) do
        @provider.generate("q", [ source_chunk("c") ], model: "google/gemini-3.6-flash")
      end

      assert_match "google/gemini-3.6-flash", error.message
    end

    test "its own model, or none at all, is what this adapter serves" do
      assert_equal AI::GeminiProvider::GENERATION_MODEL,
                   @provider.generation_model_for(AI::GeminiProvider::GENERATION_MODEL)
      assert_equal AI::GeminiProvider::GENERATION_MODEL, @provider.generation_model_for(nil)
    end

    test "a parsed generation joins text parts and meters thinking tokens" do
      # thoughtsTokenCount is billed but hidden; totalTokenCount alone matches the invoice.
      payload = {
        "candidates" => [ { "content" => { "parts" => [ { "text" => "A" }, { "text" => "B" } ] } } ],
        "usageMetadata" => {
          "promptTokenCount" => 44, "candidatesTokenCount" => 14,
          "thoughtsTokenCount" => 173, "totalTokenCount" => 231
        }
      }

      result = @provider.parse_generation(payload)

      assert_equal "AB", result.text
      assert_equal 231, result.total_tokens
    end

    test "a truncated answer fails loudly rather than shipping a cut-off citation" do
      payload = {
        "candidates" => [ { "finishReason" => "MAX_TOKENS", "content" => { "parts" => [ { "text" => "Vouchers exp" } ] } } ],
        "usageMetadata" => { "totalTokenCount" => 9 }
      }

      assert_raises(AI::Provider::RequestFailed) { @provider.parse_generation(payload) }
    end

    # Marker is read after checks so a bare refusal isn't left empty for validation errors.
    test "a bare refusal is a refusal, not an empty answer" do
      payload = {
        "candidates" => [ { "finishReason" => "STOP",
                            "content" => { "parts" => [ { "text" => AI::Provider::COVERAGE_MARKER } ] } } ],
        "usageMetadata" => { "totalTokenCount" => 7 }
      }

      generation = @provider.parse_generation(payload)

      assert_not generation.covered
      assert_empty generation.text
    end

    test "an empty candidate list fails loudly instead of faking an honest no-answer" do
      # Safety-filtered responses have no candidates. Returning "" would hide the failure from AskKnowledge.
      assert_raises(AI::Provider::RequestFailed) { @provider.parse_generation({ "candidates" => [] }) }
    end
  end
end
