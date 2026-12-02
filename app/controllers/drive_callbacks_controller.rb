# Google matches redirect_uri exactly, so every org's consent comes back here on the
# apex host and is sent on to the org named in the session.
class DriveCallbacksController < ApplicationController
  before_action :authenticate_user!

  RESTART = "Connecting Drive did not finish. Start again from your organization's Drive page.".freeze

  def show
    pending = session.delete(:drive)
    return redirect_to root_path, alert: "Drive was not connected." if params[:error].present?
    return redirect_to root_path, alert: RESTART if pending.blank? || pending["state"] != params[:state]

    account = current_user.accounts.find_by(subdomain: pending["subdomain"])
    return redirect_to root_path, alert: RESTART if account.nil?

    connect(account, pending["folder_id"])
  end

  private

  # No pasted folder means the grant starts at the connector's Drive root, which is
  # where browsing begins.
  def connect(account, folder_id)
    refresh_token = Drive::Client.exchange_code(code: params[:code], redirect_uri: drive_callback_url(subdomain: false))
    folder = Drive::Client.new(refresh_token: refresh_token).folder(folder_id || Drive::Client::ROOT)
    connection = account.drive_connection || account.build_drive_connection
    connection.update!(connected_by: current_user, refresh_token: refresh_token,
                       folder_id: folder["id"], folder_name: folder["name"])
    redirect_to drive_url(subdomain: account.subdomain), allow_other_host: true
  rescue Drive::Client::Failure => e
    redirect_to root_path, alert: "We could not read that folder. #{e.message}"
  end
end
