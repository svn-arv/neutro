class ChatMessage < ApplicationRecord
  # Touching keeps last_message_at current so the sidebar orders by recency.
  belongs_to :conversation, touch: :last_message_at
  belongs_to :account
  belongs_to :user
  # Query survives the conversation and author; persists in the gap log for ratings.
  belongs_to :query, optional: true

  enum :role, { question: "question", answer: "answer" }, validate: true

  # capped and restricted distinct from declined/failed: allowance is a separate
  # wall from the corpus, and has separate recovery mechanics.
  enum :status, { pending: "pending", answered: "answered", declined: "declined",
                  stopped: "stopped", failed: "failed", capped: "capped",
                  restricted: "restricted" },
       validate: { allow_nil: true }

  validates :status, presence: true, if: :answer?
  validates :status, absence: true, if: :question?
  # Pending, stopped, failed, declined (if gate-declined), or capped answers may
  # have no content yet or never.
  validates :content, presence: true, unless: :awaiting_content?

  # Broadcast to conversation, not account, so teammates see their own answers only.
  # Immediate render sidesteps queueing behind another job.
  after_update_commit :broadcast_answer, if: :saved_change_to_status?

  # Transcript stored here and resent per question, so limit bounds both cost and
  # relevance (conversation bounds scope).
  HISTORY_LIMIT = 8

  ROLES_AS_TURNS = { "question" => :user, "answer" => :assistant }.freeze

  # Drops citations with leading space; markdown and code blocks untouched.
  CITATION_WITH_LEADING_SPACE = /[ \t]*#{AnswerHtml::CITATION}/

  # Ordered by creation to read as conversation, not feed. Visibility gated by
  # Conversation.owned_by.
  def self.thread_for(conversation:)
    where(conversation: conversation).order(:created_at, :id)
  end

  # Vendor-neutral turns with roles :user and :assistant. Bounded by conversation
  # and limit so unrelated past questions don't re-enter scope.
  def self.history_for(conversation:, limit: HISTORY_LIMIT)
    answered_turns(thread_for(conversation: conversation).to_a)
      .last(limit)
      .map { |message| { role: ROLES_AS_TURNS.fetch(message.role), content: message.as_context } }
  end

  # Drops unanswered exchanges: pending answers have no output, and replaying
  # declined/stopped/failed answers or the current question feeds the model only noise.
  def self.answered_turns(messages)
    messages.reject.with_index { |message, i| unanswered?(message) || unanswered?(messages[i + 1]) }
  end
  private_class_method :answered_turns

  def self.unanswered?(message)
    message&.answer? && !message.answered?
  end
  private_class_method :unanswered?

  # Drops citation markers from answers (different question's [2] is a different
  # chunk). Questions keep their brackets.
  def as_context
    return content unless answer?

    content.gsub(CITATION_WITH_LEADING_SPACE, "").strip
  end

  # Streams partial text while writing (status unchanged, unlike broadcast_answer).
  # Evidence and composer stay stale until the answer settles.
  def broadcast_progress
    broadcast_replace_to conversation, :thread, partial: "asks/message",
                         target: ActionView::RecordIdentifier.dom_id(self), locals: { message: self }
  end

  def awaiting_content?
    answer? && (pending? || declined? || stopped? || failed? || capped? || restricted?)
  end

  private

  def broadcast_answer
    return unless answer?

    broadcast_replace_to conversation, :thread, partial: "asks/message",
                         target: ActionView::RecordIdentifier.dom_id(self), locals: { message: self }
    # Evidence and composer read from conversation (latest state), not this row.
    broadcast_replace_to conversation, :thread, partial: "asks/evidence",
                         target: "ask-evidence", locals: { sources: conversation.latest_sources }
    broadcast_replace_to conversation, :thread, partial: "asks/composer",
                         target: "ask-composer",
                         locals: { conversation: conversation, pending: conversation.answering?,
                                   account: conversation.account }
  end
end
