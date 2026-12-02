require "test_helper"

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  # Default driver for when a real browser is available (CI, local with Chrome).
  # Individual tests may override with `driven_by :rack_test` where JS isn't needed.
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ]
end
