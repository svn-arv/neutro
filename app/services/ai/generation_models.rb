module AI
  # Hand-kept models scored against the golden set via bin/rails "neutro:eval[golden,<id>]".
  # covered/declined both matter: a model refusing answerable questions fails the gate.
  class GenerationModels
    # free: costs nothing upstream. Metering counts every answer alike, so this is
    # for the composer and for picking a pin, not for accounting.
    Model = Data.define(:id, :label, :covered, :answerable, :declined, :unanswerable, :measured_on, :free) do
      def initialize(free: false, covered: nil, answerable: nil, declined: nil, unanswerable: nil,
                     measured_on: nil, **) = super

      # Custom models have no score; composer must label them as unmeasured to
      # distinguish from scored options.
      def measured? = measured_on.present?
    end

    ALL = [
      Model.new(id: "google/gemini-3.6-flash", label: "Gemini 3.6 Flash",
                covered: 19, answerable: 19, declined: 7, unanswerable: 7,
                measured_on: "2026-08-12"),
      # Suffixed id was scored; the unpaid version is a separate entry.
      Model.new(id: "nvidia/nemotron-3-super-120b-a12b:free", label: "Nemotron 3 Super 120B (free)",
                covered: 19, answerable: 19, declined: 7, unanswerable: 7,
                measured_on: "2026-08-13", free: true)
    ].freeze

    class << self
      def all = ALL

      def ids = ALL.map(&:id)

      def find(id) = ALL.find { |model| model.id == id }

      def listed?(id) = ids.include?(id)

      # Uses id as label so the actual model asked remains visible.
      def custom(id) = Model.new(id: id, label: id)
    end
  end
end
