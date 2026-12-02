class Document < ApplicationRecord
  belongs_to :account
  belongs_to :uploaded_by, class_name: "User"
  belongs_to :team, optional: true
  has_many :chunks, class_name: "DocumentChunk", dependent: :destroy

  enum :status, { pending: "pending", processed: "processed", failed: "failed" }, validate: true

  validates :title, :body, :checksum, presence: true
  validates :source_filename, presence: true, uniqueness: { scope: :account_id }

  # Broadcast status changes on signed streams scoped to the account.
  after_update_commit :broadcast_status_change, if: :saved_change_to_status?
  # Remove deleted document from open indexes or teammates see 404 on click.
  after_destroy_commit :broadcast_removal

  private

  def broadcast_removal
    broadcast_remove_to(account, :documents, target: ActionView::RecordIdentifier.dom_id(self))
  end

  def broadcast_status_change
    broadcast_replace_later_to(account, :documents, target: ActionView::RecordIdentifier.dom_id(self),
                               partial: "documents/document", locals: { document: self })
    broadcast_replace_later_to(account, :documents, target: ActionView::RecordIdentifier.dom_id(self, :status),
                               partial: "documents/status", locals: { document: self })
  end
end
