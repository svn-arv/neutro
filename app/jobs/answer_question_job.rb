class AnswerQuestionJob < ApplicationJob
  queue_as :default

  def perform(answer)
    Actions::AnswerQuestion.call(answer: answer)
  end

  # A pending answer holds the partial unique index and keeps the composer
  # disabled, so giving up quietly would leave the conversation with no way out.
  def upstream_gave_up(error)
    answer = arguments.first
    Rails.logger.error("AnswerQuestionJob gave up on chat_message ##{answer.id}: #{error.class}: #{error.message}")
    answer.update!(status: :failed) if answer.reload.pending?
  end
end
