module Actions
  # Separate from chat_messages, which dies with its conversation: the actionable
  # unanswered questions are exactly those whose threads were tidied away.
  class RecordQuery
    def self.call(account:, user:, question:, retrieval_confidence:, answered:)
      Query.create!(account: account, user: user, question: question,
                    retrieval_confidence: retrieval_confidence, answered: answered)
    end
  end
end
