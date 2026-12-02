require "net/http"

module Drive
  # Reads one folder with the grant the connector gave. Nothing consults Drive's own
  # sharing: the folder was vouched for when it was connected, as an uploader vouches.
  class Client
    Failure = Class.new(StandardError)
    # Split so that one file Drive will not hand over is skipped, while a grant it
    # has stopped honouring stops the run instead of importing nothing in silence.
    FileFailure = Class.new(Failure)
    SignInFailure = Class.new(Failure)

    API_HOST = "www.googleapis.com".freeze
    ROOT = "root".freeze
    TOKEN_HOST = "oauth2.googleapis.com".freeze
    FOLDER_LINK = %r{\Ahttps://drive\.google\.com/drive/(?:u/\d+/)?folders/([\w-]+)}
    BARE_ID = /\A[\w-]{10,}\z/
    PAGE_SIZE = 1000

    # Nil rather than a guess: a link that is not a folder would otherwise list
    # nothing and read as an empty folder.
    def self.folder_id_from(input)
      value = input.to_s.strip
      link = FOLDER_LINK.match(value)
      return link[1] if link

      value if BARE_ID.match?(value)
    end

    # Ids only ever reach here through folder_id_from, which allows [\w-], so the
    # quotes below cannot be broken out of.
    def self.list_query(folder_id) = "'#{folder_id}' in parents and trashed = false"

    # Without the Shared Drive flags a folder that lives on one lists empty, which
    # reads as an empty folder rather than as the wrong kind of request.
    def self.list_params(folder_id, page_token)
      { q: list_query(folder_id), fields: "nextPageToken,files(id,name,mimeType)", pageSize: PAGE_SIZE,
        supportsAllDrives: true, includeItemsFromAllDrives: true, pageToken: page_token }.compact
    end

    def self.failure_for(code, body)
      return SignInFailure.new("Drive refused the grant (#{code}). Reconnect Drive.") if code == "401"

      FileFailure.new("Drive #{code}: #{body.to_s[0, 200]}")
    end

    def self.parse_files(payload) = by_name(Array(payload["files"]).map { |attributes| File.new(attributes) })

    def self.by_name(files) = files.sort_by { |file| file.name.downcase }

    # Google only returns a refresh token when consent was asked for afresh, which is
    # why the consent link sets prompt=consent.
    def self.exchange_code(code:, redirect_uri:)
      response = Net::HTTP.post_form(URI("https://#{TOKEN_HOST}/token"),
                                     client_id: ENV["GOOGLE_CLIENT_ID"], client_secret: ENV["GOOGLE_CLIENT_SECRET"],
                                     code: code, grant_type: "authorization_code", redirect_uri: redirect_uri)
      raise SignInFailure, "Google refused the connection (#{response.code})" unless response.is_a?(Net::HTTPSuccess)

      JSON.parse(response.body)["refresh_token"] || raise(SignInFailure, "Google returned no refresh token")
    end

    def initialize(refresh_token:)
      @refresh_token = refresh_token
    end

    def list(folder_id)
      files = []
      page_token = nil

      loop do
        payload = get_json("/drive/v3/files", self.class.list_params(folder_id, page_token))
        files.concat(self.class.parse_files(payload))
        page_token = payload["nextPageToken"]
        break if page_token.blank?
      end

      self.class.by_name(files)
    end

    # Doubles as the check that the grant actually reaches the folder. Parents come
    # back so that browsing can offer the folder above without a second call.
    def folder(folder_id)
      get_json("/drive/v3/files/#{folder_id}", fields: "id,name,parents", supportsAllDrives: true)
    end

    # A Doc has to be exported, since Drive holds no file to download for it.
    def content_for(file)
      if file.export_mime_type
        get("/drive/v3/files/#{file.id}/export", mimeType: file.export_mime_type)
      else
        get("/drive/v3/files/#{file.id}", alt: "media")
      end
    end

    private

    def get_json(path, params) = JSON.parse(get(path, **params))

    def get(path, **params)
      uri = URI("https://#{API_HOST}#{path}")
      uri.query = URI.encode_www_form(params)
      request = Net::HTTP::Get.new(uri, "Authorization" => "Bearer #{access_token}")
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, read_timeout: 60) { |http| http.request(request) }
      raise self.class.failure_for(response.code, response.body) unless response.is_a?(Net::HTTPSuccess)

      response.body
    end

    # Same OAuth client as sign-in; only the scope asked for differs.
    def access_token
      @access_token ||= begin
        response = Net::HTTP.post_form(URI("https://#{TOKEN_HOST}/token"),
                                       client_id: ENV["GOOGLE_CLIENT_ID"], client_secret: ENV["GOOGLE_CLIENT_SECRET"],
                                       refresh_token: @refresh_token, grant_type: "refresh_token")
        # Body deliberately left out of the message: it is the one response that
        # could carry credentials into a log.
        raise SignInFailure, "Drive sign-in failed (#{response.code})" unless response.is_a?(Net::HTTPSuccess)

        JSON.parse(response.body).fetch("access_token")
      end
    end
  end
end
