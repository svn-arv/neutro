class Conversation < ApplicationRecord
  belongs_to :account
  belongs_to :user

  has_many :chat_messages, dependent: :destroy

  # Sidebar-readable length; title is the opening question, not a summary (no vendor call).
  TITLE_LENGTH = 60

  # No first question describes a merged blob spanning all topics.
  UNTITLED = "Earlier questions".freeze

  validates :last_message_at, presence: true

  # Only when it changes. Validating on every save breaks threads over once-valid choices.
  validates :generation_model,
            inclusion: { in: ->(conversation) { conversation.account&.available_generation_models&.map(&:id) || AI::GenerationModels.ids },
                         message: "is not a model this app offers" },
            allow_nil: true, if: :generation_model_changed?

  # Scoped to (account, user); ordered by last use so returning brings them to top.
  scope :owned_by, ->(account:, user:) {
    where(account: account, user: user).order(last_message_at: :desc, id: :desc)
  }

  # Not persisted until first message saves via belongs_to autosave (retry-safe).
  def self.draft(account:, user:, question:)
    new(account: account, user: user, last_message_at: Time.current,
        title: question.to_s.truncate(TITLE_LENGTH, separator: " ", omission: "…"))
  end

  def self.open(account:, user:, question:)
    draft(account: account, user: user, question: question).tap(&:save!)
  end

  def display_title
    title.presence || UNTITLED
  end

  # Composer's whole state: answered one at a time, enforced by partial unique index.
  def answering?
    chat_messages.exists?(role: :answer, status: :pending)
  end

  # Latest answered sources only; failed/capped bubbles keep their own evidence.
  def latest_sources
    chat_messages.where(role: :answer, status: :answered).order(:created_at, :id).last&.sources || []
  end
end
