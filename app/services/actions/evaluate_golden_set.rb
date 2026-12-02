module Actions
  # Retrieval-quality harness tuned against hit rate and rank, not vibes.
  # Runs the whole AskKnowledge path so coverage reads the model's refusal verdict.
  class EvaluateGoldenSet
    # covered and declined exclude capped questions so an unmeasured run doesn't score perfect.
    Report = Data.define(:total, :hits, :hit_rate, :top_hits, :mrr, :misses,
                         :negatives, :covered, :declined, :false_answers, :false_gaps,
                         :verified, :wrong_answers, :capped, :nearest_negative,
                         :farthest_positive)

    # Free models rate-limit routinely. The harness paces itself with retry logic here.
    TRANSIENT_ATTEMPTS = 4
    TRANSIENT_PAUSE = 5

    def self.call(account:, entries:, limit: 8, provider: nil, model: nil, pause: TRANSIENT_PAUSE)
      scored = entries.map do |entry|
        [ entry, ask(account: account, question: entry["question"],
                     limit: limit, provider: provider, model: model, pause: pause) ]
      end
      answerable, unanswerable = scored.partition { |entry, _| entry["answerable"] != false }

      ranks = answerable.map { |entry, result| rank_of(entry, result) }
      hits = ranks.compact.size

      Report.new(
        total: answerable.size,
        hits: hits,
        hit_rate: answerable.empty? ? 0.0 : hits.fdiv(answerable.size),
        top_hits: ranks.count { |rank| rank == 1 },
        mrr: answerable.empty? ? 0.0 : ranks.sum { |rank| rank ? 1.fdiv(rank) : 0.0 }.fdiv(answerable.size),
        misses: answerable.zip(ranks).filter_map { |(entry, _), rank| entry unless rank },
        negatives: unanswerable.size,
        covered: answerable.count { |_, result| verdict(result) },
        declined: unanswerable.count { |_, result| verdict(result) == false },
        false_answers: unanswerable.filter_map { |entry, result|
          entry.merge("distance" => distance_of(result)) if verdict(result)
        },
        false_gaps: answerable.filter_map { |entry, result| entry if verdict(result) == false },
        verified: answerable.count { |entry, result| missing_facts(entry, result)&.empty? },
        wrong_answers: answerable.filter_map { |entry, result|
          missing = missing_facts(entry, result)
          entry.merge("missing" => missing, "answer" => result.answer) if missing.present?
        },
        capped: scored.count { |_, result| result.capped },
        nearest_negative: distances(unanswerable).min,
        farthest_positive: distances(answerable).max
      )
    end

    # Exponential backoff: fixed pause spends every attempt in the same rate-limit window.
    def self.ask(account:, question:, limit:, provider:, model:, pause:)
      attempt = 0
      begin
        AskKnowledge.call(account: account, question: question, limit: limit,
                          provider: provider, model: model)
      rescue AI::Provider::TransientFailure
        attempt += 1
        raise if attempt >= TRANSIENT_ATTEMPTS

        sleep(pause * attempt)
        retry
      end
    end
    private_class_method :ask

    # nil for capped (unscored). Distinct from false (model refused) to avoid crediting skipped questions.
    def self.verdict(result)
      result.capped ? nil : result.answered
    end
    private_class_method :verdict

    # nil for capped/declined questions (no text to check). Case and dashes normalized to match documents.
    def self.missing_facts(entry, result)
      facts = entry["answer_contains"]
      return nil if facts.blank? || result.answer.blank?

      answer = normalized(result.answer)
      facts.reject { |fact| answer.include?(normalized(fact)) }
    end
    private_class_method :missing_facts

    # Normalize all dash variants to ASCII hyphen so typography differences don't fail matching.
    DASHES = /[\u2010-\u2015\u2212]/

    def self.normalized(text) = text.downcase.gsub(DASHES, "-").squish
    private_class_method :normalized

    def self.rank_of(entry, result)
      result.chunks.index { |chunk| entry["expected"].include?(chunk.document.source_filename) }&.succ
    end
    private_class_method :rank_of

    def self.distance_of(result)
      result.nearest_distance
    end
    private_class_method :distance_of

    def self.distances(scored)
      scored.filter_map { |_, result| distance_of(result) }
    end
    private_class_method :distances
  end
end
