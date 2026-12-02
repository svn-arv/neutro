class Account < ApplicationRecord
  # Reserved to avoid collision with app infrastructure.
  RESERVED_SUBDOMAINS = %w[www app admin api login mail staging assets cdn status help].freeze
  SUBDOMAIN_FORMAT = /\A[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\z/

  has_many :memberships, dependent: :destroy
  has_many :teams, dependent: :destroy
  has_many :users, through: :memberships
  has_many :invitations, dependent: :destroy
  has_many :documents, dependent: :destroy
  has_many :document_chunks, dependent: :destroy
  has_many :conversations, dependent: :destroy
  has_many :chat_messages, dependent: :destroy
  has_many :meters, class_name: "AccountMeter", dependent: :destroy
  has_many :queries, dependent: :destroy
  has_one :drive_connection, dependent: :destroy

  # Encrypted at rest, non-deterministic so we don't leak key sharing across
  # accounts.
  encrypts :ai_api_key

  # Restricted blocks asking only; read/search stay open. Console-only until an
  # operator role exists.
  enum :status, { active: "active", restricted: "restricted" },
       validate: { message: "is not a status this app has" }

  normalizes :subdomain, with: ->(value) { value.strip.downcase }

  # Accounts with no embedding_model choice report nothing (comparing to no choice
  # would flag every account as pending).
  def documents_awaiting_rebuild
    return 0 if embedding_model.nil?

    # IS DISTINCT FROM (not !=) because chunks with NULL embedding_model need
    # rebuilding.
    stale = document_chunks.where("embedding_model IS DISTINCT FROM ?", embedding_model).select(:document_id)
    documents.where(id: stale).or(documents.where(status: :pending)).count
  end

  def metered(metric)
    meters.find_by(metric: metric, period_start: AccountMeter.period_start_for(metric))&.value || 0
  end

  # The adapter passes any id straight upstream, so without the account's own key a
  # named model would spend the deployment's credit uncounted.
  def custom_generation_model_ids
    return [] if ai_api_key.blank?

    # Exclude app-offered models to avoid duplicate options in the composer.
    Array(ai_config["generation_models"]).uniq - AI::GenerationModels.ids
  end

  # Unlike embedding_model (which rebuilds everything), generation fails only the
  # current question.
  def available_generation_models
    AI::GenerationModels.all + custom_generation_model_ids.map { |id| AI::GenerationModels.custom(id) }
  end

  def may_use_generation_model?(id) = available_generation_models.any? { |model| model.id == id }

  validates :name, presence: true
  # Only on change, so dropping a model doesn't lock out editing. The row records
  # what model actually built the chunks.
  validates :embedding_model, inclusion: { in: ->(_) { AI::EmbeddingModels.ids },
                                           message: "is not a model this app offers" },
                              allow_nil: true, if: :embedding_model_changed?
  validates :subdomain, presence: true,
                        uniqueness: true,
                        length: { in: 2..63 },
                        format: { with: SUBDOMAIN_FORMAT, message: "only allows lowercase letters, digits, and inner hyphens" },
                        exclusion: { in: RESERVED_SUBDOMAINS, message: "is reserved" }
end
