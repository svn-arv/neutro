module Actions
  # Redeems invitation if email matches. Forwarded links cannot admit strangers.
  # Idempotent for existing members.
  class AcceptInvitation
    def self.call(invitation:, user:)
      unless invitation.email == user.email
        invitation.errors.add(:base, "This invitation was issued to a different email address.")
        return invitation
      end

      ActiveRecord::Base.transaction do
        user.memberships.find_or_create_by!(account: invitation.account) do |membership|
          membership.role = invitation.role
        end
        invitation.update!(accepted_at: Time.current) if invitation.accepted_at.nil?
      end
      invitation
    end
  end
end
