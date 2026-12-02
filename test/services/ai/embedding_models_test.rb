require "test_helper"

module AI
  class EmbeddingModelsTest < ActiveSupport::TestCase
    # Picking one rebuilds the entire account. A worse entry costs a full rebuild to undo.
    # The gates below prevent that.
    test "every listed model carries the score that qualified it" do
      AI::EmbeddingModels.all.each do |model|
        assert model.id.present?, "a model needs the id the upstream serves it by"
        assert model.label.present?, "#{model.id} needs a name a reader recognises"
        assert model.measured_on.present?, "#{model.id} has no measurement date"
        assert_operator model.ranked_first, :<=, model.questions, "#{model.id} ranked first more often than it was asked"
        assert_operator model.mrr, :<=, 1.0
      end
    end

    # Column is t.vector limit: 1024 with an HNSW index. A model emitting 768 or 1536
    # does not fit; this is not a quality bar but whether the rebuild can finish.
    test "every listed model emits the width the chunks column was built for" do
      AI::EmbeddingModels.all.each do |model|
        assert_equal AI::Provider::EMBEDDING_DIMENSIONS, model.dimensions,
                     "#{model.id} cannot be stored in the embedding column"
      end
    end

    # Task-type fields don't survive the trip through OpenRouter, so asymmetric models
    # would embed all documents with their query-side vector.
    test "an asymmetric model is not listed, because the task type never reaches it" do
      assert_not_includes AI::EmbeddingModels.ids, "google/gemini-embedding-001"
    end

    # Unset accounts embed with the adapter's pin. A missing pin would show an empty
    # picker while documents were built by something.
    test "the adapter's pin is on the list, so an unset account shows what built it" do
      assert_includes AI::EmbeddingModels.ids, AI::OpenRouterProvider::EMBED_MODEL
      assert_equal AI::OpenRouterProvider::EMBED_MODEL, AI::EmbeddingModels.default.id
    end

    test "a model is found by the id an account stores" do
      assert_equal AI::OpenRouterProvider::EMBED_MODEL,
                   AI::EmbeddingModels.find(AI::OpenRouterProvider::EMBED_MODEL).id
      assert_nil AI::EmbeddingModels.find("nobody/nothing")
    end

    # Scale-invariant cosine is what search_knowledge.rb uses. Recording normalized
    # status per model makes metric changes a check rather than a surprise.
    test "each model records whether it comes back unit length" do
      AI::EmbeddingModels.all.each do |model|
        assert_includes [ true, false ], model.normalized, "#{model.id} has no measured norm"
      end
    end
  end
end
