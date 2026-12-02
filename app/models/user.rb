class User < ApplicationRecord
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable,
         :omniauthable, omniauth_providers: [ :google_oauth2 ]

  GOOGLE = "google_oauth2".freeze

  # Never link Google to an existing email: the real owner would get an account with a password they don't know.
  def self.from_google(auth)
    return nil unless auth.info.email_verified

    linked = find_by(provider: GOOGLE, uid: auth.uid)
    return linked if linked
    return nil if exists?(email: auth.info.email)

    create!(email: auth.info.email, password: Devise.friendly_token(32),
            provider: GOOGLE, uid: auth.uid)
  end

  has_many :memberships, dependent: :destroy
  has_many :team_memberships, dependent: :destroy
  has_many :teams, through: :team_memberships
  has_many :accounts, through: :memberships
  has_many :conversations, dependent: :destroy
  has_many :chat_messages, dependent: :destroy

  # Nullified, not destroyed: the transcript leaves with the person, the record that
  # a question went unanswered belongs to the organization.
  has_many :queries, dependent: :nullify
end
