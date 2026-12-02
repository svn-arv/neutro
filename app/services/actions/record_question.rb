module Actions
  # Creates question and pending answer together, then queues generation. Both rows
  # exist immediately, so the page shows the question before retrieval/generation.
  class RecordQuestion
    def self.call(conversation:, question:)
      answer = nil

      # Together or not at all. A question with no answer row beneath it would
      # render as an exchange that never finishes and never fails.
      ChatMessage.transaction do
        owner = { conversation: conversation, account: conversation.account, user: conversation.user }
        ChatMessage.create!(**owner, role: :question, content: question)
        answer = ChatMessage.create!(**owner, role: :answer, status: :pending)
      end

      # After the commit, or the job can start on a row its own transaction
      # cannot see yet.
      AnswerQuestionJob.perform_later(answer)
      answer
    end
  end
end
