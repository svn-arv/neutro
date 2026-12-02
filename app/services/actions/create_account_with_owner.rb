module Actions
  # Creates an organization and binds its founding user as owner in one
  # transaction, so an account can never exist without an owner.
  class CreateAccountWithOwner
    def self.call(owner:, name:, subdomain:)
      account = Account.new(name: name, subdomain: subdomain)
      ActiveRecord::Base.transaction do
        account.memberships.create!(user: owner, role: :owner) if account.save
      end
      account
    end
  end
end
