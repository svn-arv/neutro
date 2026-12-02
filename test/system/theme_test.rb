require "application_system_test_case"

# First system test. CI's system-test job gates on this directory being non-empty.
class ThemeTest < ApplicationSystemTestCase
  setup do
    visit new_user_session_path
    # Capybara resets cookies but not localStorage. Clear it for clean state.
    page.execute_script("localStorage.clear()")
    visit new_user_session_path
  end

  # Stored value is choice ("system"), not resolved theme, so system preference travels with the user.
  test "the theme control cycles system, light and dark" do
    assert_selector "[data-theme-target='button'][title='Theme: matching your system']"

    find("[data-theme-target='button']").click
    assert_selector "[data-theme-target='button'][title='Theme: light']"
    assert_equal "light", page.evaluate_script("localStorage.getItem('theme')")
    assert_equal "light", page.evaluate_script("document.documentElement.dataset.theme")

    find("[data-theme-target='button']").click
    assert_selector "[data-theme-target='button'][title='Theme: dark']"
    assert_equal "dark", page.evaluate_script("document.documentElement.dataset.theme")

    find("[data-theme-target='button']").click
    assert_selector "[data-theme-target='button'][title='Theme: matching your system']"
    assert_equal "system", page.evaluate_script("localStorage.getItem('theme')")
  end

  test "a chosen theme survives a reload" do
    find("[data-theme-target='button']").click
    assert_selector "[data-theme-target='button'][title='Theme: light']"

    visit new_user_session_path

    assert_selector "[data-theme-target='button'][title='Theme: light']"
    assert_equal "light", page.evaluate_script("document.documentElement.dataset.theme")
  end
end
