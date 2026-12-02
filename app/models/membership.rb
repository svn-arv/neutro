class Membership < ApplicationRecord
  belongs_to :user
  belongs_to :account

  enum :role, { owner: "owner", admin: "admin", member: "member" }, validate: true

  validates :user_id, uniqueness: { scope: :account_id }
end
