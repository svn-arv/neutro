module Actions
  # Counts what an account consumed, for the usage page and the upgrade wall.
  # Nothing enforces a ceiling: the account's own upstream key does that.
  class RecordUsage
    def self.call(account:, embedding_tokens: 0, generation_tokens: 0, questions: 0)
      { "embedding_tokens" => embedding_tokens, "generation_tokens" => generation_tokens,
        "questions" => questions }
        .select { |_metric, by| by.positive? }
        .each { |metric, by| AccountMeter.record(account: account, metric: metric, by: by) }
    end
  end
end
