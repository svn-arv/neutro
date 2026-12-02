# One Drive folder an account has chosen to import from. Whoever connects vouches
# for the folder, so nothing here inherits Drive's own permissions.
class DriveConnection < ApplicationRecord
  belongs_to :account
  belongs_to :connected_by, class_name: "User"

  encrypts :refresh_token

  validates :folder_id, :folder_name, presence: true
  # The chosen folder is the entire scope; a second connection would widen it
  # without anyone deciding to.
  validates :account_id, uniqueness: true
end
