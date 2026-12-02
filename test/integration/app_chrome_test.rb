require "test_helper"

class AppChromeTest < ActionDispatch::IntegrationTest
  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @member = User.create!(email: "member@neutro.test", password: "password123")
    Membership.create!(user: @member, account: @account, role: :member)
    sign_in @member
  end

  test "inside an organization the header names it and links every section" do
    host! "acme.example.com"

    get ask_path

    assert_response :success
    assert_select "header" do
      assert_select "a[href=?]", ask_path
      assert_select "a[href=?]", documents_path
      assert_select "a[href=?]", invitations_path
      assert_select "a[href=?]", usage_path
    end
    assert_match "Acme", @response.body
  end

  # Desktop shell has no tab strip. Mark the current section for orientation.
  test "the nav marks the section you are on" do
    host! "acme.example.com"

    get documents_path

    assert_select "nav a[aria-current='page']", text: "Documents"
    assert_select "nav a[aria-current='page']", count: 1
  end

  # Theme must stamp in <head> before paint or dark-theme viewers flash white on every navigation.
  test "the chosen theme is applied before the page paints" do
    host! "acme.example.com"

    get ask_path

    assert_select "head script", /data-theme/, "nothing stamps the theme ahead of first paint"
  end

  test "the header offers a way to change theme" do
    host! "acme.example.com"

    get ask_path

    assert_select "header [data-controller~=theme] button[data-action~=?]", "theme#cycle"
  end

  test "the header switches to another organization you belong to" do
    globex = Account.create!(name: "Globex", subdomain: "globex")
    Membership.create!(user: @member, account: globex, role: :member)
    host! "acme.example.com"

    get ask_path

    assert_select "header summary", text: "Acme"
    assert_select "header a[href=?]", tenant_root_url(subdomain: "globex"), text: "Globex"
  end

  # The switcher reads from the signed-in user's memberships, so an organization they
  # were never invited to must not be named, let alone linked.
  test "the switcher does not name an organization you are not in" do
    Account.create!(name: "Initech", subdomain: "initech")
    host! "acme.example.com"

    get ask_path

    assert_select "header a[href=?]", tenant_root_url(subdomain: "initech"), count: 0
    assert_select "header summary", text: "Acme", count: 0
    assert_match "Acme", @response.body
  end

  test "the apex page carries no organization nav" do
    host! "example.com"

    get root_path

    assert_response :success
    assert_select "nav a[href=?]", ask_path, count: 0
  end
end
