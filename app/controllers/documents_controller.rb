class DocumentsController < ApplicationController
  include TenantScoped

  helper_method :deletable?

  def index
    @documents = current_account.documents.order(updated_at: :desc)
  end

  def show
    @document = current_account.documents.find(params[:id])
  end

  def new
  end

  def create
    file = params.dig(:document, :file)
    return redirect_to new_document_path, alert: "Pick a .md or .pdf file, or a .zip archive." if file.blank?

    if file.original_filename.downcase.end_with?(".zip")
      Actions::ImportArchive.call(account: current_account, uploaded_by: current_user, io: file.tempfile)
      redirect_to documents_path, notice: "Archive imported."
    else
      document = Actions::UploadDocument.call(
        account: current_account, uploaded_by: current_user, filename: file.original_filename,
        content: DocumentText.call(filename: file.original_filename, io: file)
      )
      if document.persisted?
        redirect_to document_path(document), notice: "Document uploaded."
      else
        redirect_to new_document_path, alert: document.errors.full_messages.to_sentence
      end
    end
  rescue DocumentText::Unsupported, PdfExtractor::Unreadable => e
    redirect_to new_document_path, alert: e.message
  end

  def edit
    @document = current_account.documents.find(params[:id])
  end

  # Editing re-uploads the same filename, inheriting no-op and re-embed logic.
  def update
    document = current_account.documents.find(params[:id])
    # Textareas post CRLF. Normalize to LF so untouched edits don't trigger re-embed.
    body = params.dig(:document, :body).to_s.gsub("\r\n", "\n")
    @document = Actions::UploadDocument.call(
      account: current_account, uploaded_by: current_user,
      filename: document.source_filename, content: body
    )
    if @document.errors.empty?
      redirect_to document_path(@document), notice: "Document updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    document = current_account.documents.find(params[:id])
    unless deletable?(document)
      return redirect_to documents_path, alert: "Only whoever uploaded that document, or an admin, can delete it."
    end

    document.destroy
    redirect_to documents_path, notice: "Document deleted."
  end

  private

  # Uploader or admin. Also a helper so the delete button is only shown to those allowed through.
  def deletable?(document)
    admin? || document.uploaded_by_id == current_user.id
  end
end
