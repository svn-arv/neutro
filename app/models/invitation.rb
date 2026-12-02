class Invitation < ApplicationRecord
  belongs_to :account
  belongs_to :invited_by, class_name: "User"

  has_secure_token

  # Owners are created with their account, never by invite.
  enum :role, { admin: "admin", member: "member" }, validate: true

  normalizes :email, with: ->(value) { value.strip.downcase }

  validates :email, presence: true,
                    format: { with: URI::MailTo::EMAIL_REGEXP },
                    uniqueness: { scope: :account_id,
                                  conditions: -> { where(accepted_at: nil) },
                                  message: "already has a pending invitation" }

  scope :pending, -> { where(accepted_at: nil) }
end
