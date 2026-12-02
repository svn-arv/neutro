module Actions
  # Loads the evaluation corpus reproducibly. Separate from db/seeds.rb: the playground churns,
  # this corpus stays. UploadDocument is idempotent on checksum.
  class SeedGoldenCorpus
    DIRECTORY = Rails.root.join("db/golden_corpus")

    def self.call(subdomain: "golden")
      account = Account.find_or_create_by!(subdomain: subdomain) { |a| a.name = subdomain.titleize }
      uploader = owner_for(account)

      files.map do |path|
        filename = path.basename.to_s
        content = path.open("rb") { |io| DocumentText.call(filename: filename, io: io) }
        UploadDocument.call(account: account, uploaded_by: uploader, filename: filename, content: content)
      end
    end

    def self.files
      DIRECTORY.children.select { |path| DocumentText.supported?(path.to_s) }.sort
    end

    # No one signs in as this user; it exists because a document needs an
    # uploader. Add your own membership if you want to browse the corpus.
    def self.owner_for(account)
      user = User.find_or_create_by!(email: "golden@neutro.test") do |u|
        u.password = SecureRandom.hex(24)
      end
      Membership.find_or_create_by!(user: user, account: account) { |m| m.role = :owner }
      user
    end
    private_class_method :owner_for
  end
end
