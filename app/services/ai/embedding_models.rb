module AI
  # Cannot be plucked from the catalogue; all entries were probed. Each must match EMBEDDING_DIMENSIONS, be symmetric, and score well on the golden corpus.
  class EmbeddingModels
    NotOffered = Class.new(StandardError)

    Model = Data.define(:id, :label, :dimensions, :normalized, :ranked_first, :questions, :mrr, :measured_on)

    ALL = [
      Model.new(id: "google/gemini-embedding-2", label: "Gemini Embedding 2",
                dimensions: Provider::EMBEDDING_DIMENSIONS, normalized: true,
                ranked_first: 19, questions: 19, mrr: 1.0,
                measured_on: "2026-08-11")
    ].freeze

    class << self
      def all = ALL

      def ids = ALL.map(&:id)

      def find(id) = ALL.find { |model| model.id == id }

      def listed?(id) = ids.include?(id)

      # What an account embeds with before anyone picks, and what the picker shows
      # as chosen for that account.
      def default = find(OpenRouterProvider::EMBED_MODEL)
    end
  end
end
