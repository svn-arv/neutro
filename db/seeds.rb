# Idempotent seeds. Load with: bin/rails db:seed

# A ready-to-use development org so you can sign in without registering first.
if Rails.env.development?
  user = User.find_or_initialize_by(email: "test@neutro.test")
  user.password = "password123"
  user.password_confirmation = "password123"
  user.save!

  account = Account.find_or_create_by!(subdomain: "acme") { |a| a.name = "Acme" }
  Membership.find_or_create_by!(user: user, account: account) { |m| m.role = :owner }

  puts "Seeded dev login: #{user.email} / password123 → http://acme.lvh.me:3000"
end
