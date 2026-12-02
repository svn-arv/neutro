require "test_helper"

class HotwireNativeTest < ActionDispatch::IntegrationTest
  # turbo-rails' hotwire_native_app? matches /(Turbo|Hotwire) Native/ in the UA.
  NATIVE_USER_AGENT = "Hotwire Native iOS; Neutro/1.0".freeze

  setup do
    @user = User.create!(email: "native@neutro.test", password: "password123")
  end

  # The native iOS/Android apps fetch this at launch to learn how to present
  # each URL, so it must be valid JSON and reachable without authentication.
  test "path configuration is public JSON with navigation rules" do
    get hotwire_path_configuration_path(format: :json)

    assert_response :success
    assert_equal "application/json", @response.media_type
    rules = JSON.parse(@response.body)["rules"]
    assert rules.is_a?(Array)
    assert rules.any?, "expected at least one path-configuration rule"
  end

  test "renders web chrome for an ordinary browser" do
    sign_in @user

    get root_path

    assert_match "Sign out", @response.body
  end

  # Inside a native shell the app provides its own navigation, so the web
  # header must not render (it would double up with the native nav bar).
  test "hides web chrome inside a Hotwire Native app" do
    sign_in @user

    get root_path, headers: { "HTTP_USER_AGENT" => NATIVE_USER_AGENT }

    assert_response :success
    assert_no_match "Sign out", @response.body
  end
end
