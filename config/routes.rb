Rails.application.routes.draw do
  root "home#show" # docs/HOME.md
  post "home/dismiss", to: "home#dismiss", as: :home_dismiss
  patch "home/goal", to: "home#goal", as: :home_goal
  resource :session
  resources :passwords, param: :token

  # The book page is catalogue management (docs/CATALOG.md, build step 5):
  # the reading log, copies, and whether it's wanted.
  resources :works, only: [ :index, :show, :destroy ] do
    resources :readings, only: [ :create, :update, :destroy ]
    # An edition's status / purchase details, or deleting a mistaken one.
    resources :editions, only: [ :destroy ] do
      patch :holding, on: :member
      post :better_copy, on: :member # want a nicer copy of exactly this printing
    end
    resource :want, only: [ :create, :destroy ]
    resource :review, only: [ :update ] # the book's rating and review, one per book
    # "Not this edition" (docs/CATALOG.md, build step 7)
    resources :edition_changes, path: "editions", only: [ :edit, :update ]
  end

  # Bargain hunting (docs/BARGAIN_HUNTING.md): the wishlist, and per book
  # the cover picker + target price + current eBay listings.
  # Adding a book (docs/CATALOG.md, build step 6): find the work, choose
  # the edition, say what it is to you.
  get "add", to: "add_books#new", as: :add_book
  get "add/editions", to: "add_books#editions", as: :add_book_editions
  post "add", to: "add_books#create"

  # Who and what a book belongs to, linked from the book page.
  resources :authors, only: [ :show ] do
    post :want_title, on: :member # "Want it" for a book of theirs not in the catalogue
  end
  # A story series' page; wanting a book in it, or the whole series.
  resources :series, only: [ :show ] do
    member do
      post :want_volume
      post :collect
      delete :collect, action: :stop
      post :exclude
      post :include
    end
  end
  # Reading lists — award shortlists and curated lists (docs/LISTS.md) —
  # wanting a book on one, or collecting the list.
  resources :periodicals, path: "magazines", only: [ :index, :show, :create ] do
    member do
      post :mark # the ticked issues: owned, wanted, not interested…
      post :barcode # whose it is, said once
      post :collect
      delete :collect, action: :stop
      get :ebay # what's for sale of the issues wanted
      patch :ebay, action: :target
    end
    resources :issues, controller: "periodical_issues", only: [ :edit, :update ]
  end
  resources :book_lists, path: "lists", only: [ :index, :show, :create ] do
    member do
      post :want_entry
      post :collect
      delete :collect, action: :stop
      post :exclude
      post :include
    end
  end
  get "publisher", to: "publishers#show", as: :publisher
  get "artist", to: "artists#show", as: :artist
  get "narrator", to: "narrators#show", as: :narrator # an audiobook reader's editions, keyed by name like an artist
  get "cover", to: "covers#show", as: :cover # provider cover images through the cache
  # Publishers' lines (ISFDB publication series), and collecting one.
  resources :lines, only: [ :show ] do
    member do
      post :want_entry
      post :collect
      delete :collect, action: :stop
      post :exclude
      post :include
    end
  end
  post "artist/want_cover", to: "artists#want_cover", as: :artist_want_cover
  post "artist/favourite", to: "artists#favourite", as: :artist_favourite

  resources :wishlist_items, path: "wishlist", only: [ :index, :show, :update ] do
    get :ebay, on: :member # everything found on eBay for one book
    # One cover in or out of the chosen set, from a find card.
    post "covers/:cover_id/drop", action: :drop_cover, on: :member, as: :drop_cover
    post "covers/:cover_id/restore", action: :restore_cover, on: :member, as: :restore_cover
  end
  resources :finds, only: [ :index ]
  resources :ebay_listings, only: [ :edit, :update ] do
    post :dismiss, on: :member
    post :restore, on: :member
  end

  # The offline shop-lookup PWA (docs/MOBILE.md) — bearer-token, no session.
  namespace :mobile do
    get "/", to: "app#show", as: :app
    get "manifest.webmanifest", to: "app#manifest", as: :manifest
    get "service-worker.js", to: "app#service_worker", as: :service_worker
    get "snapshot", to: "snapshots#show"
    get "snapshot/version", to: "snapshots#version"
  end
  resources :pending_decisions, only: [ :index, :show ] do
    member do
      post :accept
      post :reject
      post :resolve # edition_reconciliation kind only — see PendingDecisionsController#resolve
    end
  end
  resources :editions, only: [] do
    resource :metadata, only: [ :show, :update ], controller: "edition_metadata" do
      patch :title # the book's title, Mark's choice (the cog's Title section)
      patch :narrator # an audiobook's reader, set by hand
    end
  end

  # Selling duplicates and replaced copies (docs/SELLING.md): photograph,
  # review, list; on sale, to post, sold, to donate.
  resources :sales, only: %i[index new show update destroy] do
    collection do
      post :photos, action: :start # the first photo makes the book
      post :list_ready
    end
    member do
      post :photos, action: :add_photo
      post :submit
      post :prepare
      post :choose_printing
      post :catalogue
      post :list
      post :hold
      post :withdraw
      post :donate
      post :posted
    end
  end

  # Settings — authority control is the first section (docs/AUTHORITY_CONTROL.md).
  namespace :settings do
    # Selling: postage, the minimum, price cuts; the eBay connection.
    resource :selling, only: %i[show update], controller: "selling" do
      get "ebay/connect", action: :connect, as: :connect
      get "ebay/callback", action: :callback, as: :callback
      post "ebay/setup", action: :setup, as: :setup
      post "ebay/import", action: :import, as: :import
    end
    get "/", to: "authorities#index"
    # The collecting profile — what bargain hunting looks for (docs/BARGAIN_HUNTING.md).
    resource :collecting_profile, path: "collecting", only: [ :show, :update ]
    get "authorities", to: "authorities#index"
    get "authorities/:vocabulary", to: "authorities#show", as: :authority
    post "authorities/:vocabulary/rescan", to: "authorities#rescan", as: :authority_rescan
    get "authorities/:vocabulary/terms/preview", to: "authority_terms#preview", as: :authority_terms_preview
    post "authorities/:vocabulary/terms", to: "authority_terms#create", as: :authority_terms
    patch "authorities/:vocabulary/terms/:id", to: "authority_terms#update", as: :authority_term
    delete "authorities/:vocabulary/terms/:id", to: "authority_terms#destroy"
    post "authorities/:vocabulary/variants", to: "authority_variants#create", as: :authority_variants
    delete "authorities/:vocabulary/variants/:id", to: "authority_variants#destroy", as: :authority_variant
  end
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
