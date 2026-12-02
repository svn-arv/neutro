module Actions
  # RAG path: retrieve → confidence gate → grounded answer.
  # History lets follow-ups say "how long?"; retrieval stays per-question.
  class AskKnowledge
    # capped and restricted clear differently: cap waits on day/top-up, restriction on person.
    Result = Data.define(:question, :answered, :answer, :chunks, :capped, :restricted) do
      def initialize(restricted: false, **) = super
      def nearest_distance = chunks.filter_map(&:neighbor_distance).min
    end

    # Cosine distance. Tune against the golden set on a real embedding provider.
    CONFIDENCE_DISTANCE_CEILING = 0.6

    # model: passed directly to override conversation's choice. nil means adapter pin.
    def self.call(account:, question:, conversation: nil, limit: 6, provider: nil, model: nil, &progress)
      # Conversation knows its account; retrieval must read it from the same place recording does.
      account = conversation&.account || account

      chunks = SearchKnowledge.call(account: account, query: question, limit: limit)
      nearest = chunks.filter_map(&:neighbor_distance).min
      answered = nearest.present? && nearest <= CONFIDENCE_DISTANCE_CEILING

      # Question is in thread; history_for leaves it out so pending answer marks the exchange as unfinished.
      history = conversation&.persisted? ? ChatMessage.history_for(conversation: conversation) : []

      text = nil
      capped = false
      restricted = account.restricted?
      if answered && !restricted
        begin
          generation = (provider || AI::Provider.for(account))
            .generate(question, chunks, history: history,
                      model: model || chosen_model(account, conversation), &progress)
          # After the call, so a question the upstream refuses is not metered.
          Actions::RecordUsage.call(account: account, generation_tokens: generation.total_tokens, questions: 1)
          text = generation.text
          # Only the answer's content tells whether corpus covered it; ceiling can't distinguish here.
          answered = generation.covered
        rescue AI::Provider::AllowanceExceeded
          # The upstream key ran out. Coverage was settled above and it does not overturn it.
          capped = true
        end
      end

      Result.new(question: question, answered: answered, answer: text, chunks: chunks,
                 capped: capped, restricted: restricted)
    end

    # A key cleared after choice means stale model id would run on deployment's key uncounted.
    # The `model:` argument bypasses this check; golden-set harness scores exactly what it asks for.
    def self.chosen_model(account, conversation)
      chosen = conversation&.generation_model
      chosen if chosen.present? && account.may_use_generation_model?(chosen)
    end
    private_class_method :chosen_model
  end
end
