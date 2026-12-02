require "zlib"

module AI
  # Deterministic stand-in using seeded pseudo-random vectors. The golden-set
  # harness requires a real embedding provider.
  class FakeProvider < Provider
    # Concrete name so fake-embedded chunks can never be mistaken for real
    # embeddings.
    EMBED_MODEL = "fake/deterministic-1024".freeze

    def embed(texts, input_type: "document", model: nil)
      @requested_embedding_model = model
      Embedding.new(
        vectors: texts.map { |text| unit_vector(text) },
        total_tokens: texts.sum { |text| (text.length / 4.0).ceil },
        model: model.presence || EMBED_MODEL
      )
    end

    # Kept for test assertions; not sent to any vendor.
    attr_reader :requested_model, :requested_embedding_model

    def generate(question, chunks, history: [], model: nil)
      @requested_model = model
      citations = Array.new(chunks.size) { |i| "[#{i + 1}]" }.join(" ")
      text = "Fake grounded answer to #{question.truncate(60).inspect} from #{chunks.size} source(s) #{citations}."
      # Yield halves, not tokens: exercises throttles and is deterministic for
      # assertions.
      [ text[0, text.length / 2], text ].each { |so_far| yield so_far } if block_given?
      Generation.new(
        text: text,
        total_tokens: (question.length / 4.0).ceil + chunks.sum { |chunk| (chunk.content.length / 4.0).ceil } +
                      history.sum { |turn| (turn[:content].length / 4.0).ceil },
        # Don't report a fallback model (unlike embed): nothing reached upstream, so
        # counting it would mischarge the allowance.
        model: model.presence
      )
    end

    private

    def unit_vector(text)
      rng = Random.new(Zlib.crc32(text))
      raw = Array.new(embedding_dimensions) { rng.rand * 2 - 1 }
      norm = Math.sqrt(raw.sum { |x| x * x })
      raw.map { |x| x / norm }
    end
  end
end
