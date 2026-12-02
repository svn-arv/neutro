Rails.application.routes.draw do
  devise_for :users, controllers: { registrations: "users/registrations",
                                    omniauth_callbacks: "users/omniauth_callbacks" }

  # Tenant hosts (org subdomains): the app itself.
  constraints Constraints::SubdomainConstraint do
    root "home#show", as: :tenant_root
    resources :invitations, only: %i[index new create]
    resources :documents, only: %i[index new create show edit update destroy]
    get "search" => "searches#show", as: :search
    get "drive" => "drive_connections#show", as: :drive
    post "drive" => "drive_connections#create"
    post "drive/import" => "drive_connections#import", as: :drive_import
    delete "drive" => "drive_connections#destroy"
    # Asking posts, so a refresh cannot silently re-run the question (and
    # re-spend the tokens), and the input comes back empty.
    # /ask is a blank composer, so the nav link always starts something new; a
    # conversation is reached by id from the sidebar. Ids are digits so that no
    # future /ask/<word> route can be swallowed by this one.
    get "ask" => "asks#show", as: :ask
    post "ask" => "asks#create"
    get "ask/:id" => "asks#show", as: :conversation, constraints: { id: /\d+/ }
    post "ask/:id/stop" => "asks#stop", as: :stop_conversation, constraints: { id: /\d+/ }
    delete "ask/:id" => "asks#destroy", constraints: { id: /\d+/ }
    # Keyed on the answer rather than the conversation: the rating is about one
    # exchange, and a thread holds many.
    post "answers/:id/rate" => "asks#rate", as: :rate_answer, constraints: { id: /\d+/ }
    get "unanswered" => "unanswered_questions#index", as: :unanswered
    get "usage" => "usages#show", as: :usage
    get "settings" => "settings#show", as: :settings
    patch "settings" => "settings#update"
    # Its own route rather than a branch in update: rebuilding search and naming
    # an answering model share a page and nothing else. One rewrites every
    # document, the other writes a list.
    patch "settings/models" => "settings#update_models", as: :settings_models
  end

  # Apex host: org picker, org creation, invitation acceptance.
  root "accounts#index"
  resources :accounts, only: %i[new create]
  # On the apex rather than per-org: Google matches one registered redirect_uri, and
  # a tenant subdomain each would need registering separately.
  get "drive/callback" => "drive_callbacks#show", as: :drive_callback
  get  "invite/:token" => "invitation_acceptances#show", as: :accept_invitation
  post "invite/:token" => "invitation_acceptances#create"

  # Hotwire Native: path configuration the iOS/Android apps fetch at launch.
  get "hotwire/path_configuration", to: "hotwire/path_configurations#show", as: :hotwire_path_configuration
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Defines the root path route ("/")
  # root "posts#index"
end
