class DriveConnectionsController < ApplicationController
  include TenantScoped
  before_action :require_admin!, only: %i[create import destroy]

  CONSENT_URL = "https://accounts.google.com/o/oauth2/v2/auth".freeze
  SCOPE = "https://www.googleapis.com/auth/drive.readonly".freeze

  # Listed live rather than from a saved manifest: the point of the list is what the
  # folder holds now, and the import reads it again anyway.
  def show
    @connection = current_account.drive_connection
    return if @connection.nil?

    @folder = client.folder(browsing_id)
    @folders, @files = client.list(browsing_id).partition(&:folder?)
  rescue Drive::Client::SignInFailure => e
    @expired = e.message
  rescue Drive::Client::Failure => e
    @error = e.message
  end

  # A pasted link is optional. Without one the grant lands on the connector's Drive
  # root and the folder is chosen by browsing instead.
  def create
    folder_id = Drive::Client.folder_id_from(params[:folder])
    return redirect_to drive_path, alert: "That is not a Drive folder link." if params[:folder].present? && folder_id.nil?

    # Google matches redirect_uri exactly, so consent returns to the apex host and
    # the session carries the org it belongs to.
    session[:drive] = { "folder_id" => folder_id, "subdomain" => current_account.subdomain,
                        "state" => SecureRandom.urlsafe_base64(24) }
    redirect_to consent_url(session[:drive]["state"]), allow_other_host: true
  end

  # The folder on screen is the one that gets imported, so browsing and choosing are
  # the same act rather than a step you can forget.
  def import
    @connection = current_account.drive_connection
    chosen = client.folder(chosen_id)
    @connection.update!(folder_id: chosen["id"], folder_name: chosen["name"])
    ImportDriveFolderJob.perform_later(@connection)
    redirect_to documents_path, notice: "Importing #{chosen['name']}. Documents appear as they finish."
  rescue Drive::Client::Failure => e
    redirect_to drive_path, alert: e.message
  end

  def destroy
    current_account.drive_connection&.destroy
    redirect_to drive_path, notice: "Drive disconnected. Documents already imported stay."
  end

  private

  def client = @client ||= Drive::Client.new(refresh_token: @connection.refresh_token)

  # Browsing spends the connector's grant, so only an admin steers it. A member
  # following ?in= would otherwise walk out to the connector's whole Drive.
  def browsing_id
    return @connection.folder_id unless admin?

    Drive::Client.folder_id_from(params[:in]) || @connection.folder_id
  end

  def chosen_id = Drive::Client.folder_id_from(params[:folder_id]) || @connection.folder_id

  def consent_url(state)
    "#{CONSENT_URL}?#{URI.encode_www_form(
      client_id: ENV['GOOGLE_CLIENT_ID'], redirect_uri: drive_callback_url(subdomain: false),
      response_type: 'code', scope: SCOPE, access_type: 'offline', prompt: 'consent', state: state
    )}"
  end

  def require_admin!
    return if admin?
    redirect_to drive_path, alert: "Only owners and admins can connect a folder for the organization."
  end
end
