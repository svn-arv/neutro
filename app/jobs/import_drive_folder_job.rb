class ImportDriveFolderJob < ApplicationJob
  queue_as :default

  def perform(connection)
    Actions::ImportDriveFolder.call(connection: connection)
  end
end
