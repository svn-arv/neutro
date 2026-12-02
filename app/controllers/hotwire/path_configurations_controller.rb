module Hotwire
  # Serves native path config. Public: client fetches before authenticating.
  class PathConfigurationsController < ApplicationController
    def show
      render json: {
        settings: {},
        rules: [
          { patterns: [ "/new$", "/edit$" ], properties: { context: "modal" } },
          { patterns: [ ".*" ], properties: { context: "default", pull_to_refresh_enabled: true } }
        ]
      }
    end
  end
end
