module Actions
  # Invites an email into the organization. The membership itself is created
  # later, when the invitee accepts.
  class InviteMember
    def self.call(account:, invited_by:, email:, role:)
      account.invitations.create(invited_by: invited_by, email: email, role: role)
    end
  end
end
