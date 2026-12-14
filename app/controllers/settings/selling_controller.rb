module Settings
  # Selling (docs/SELLING.md): postage rates, the least a book is worth
  # listing for, how prices come down — and the eBay connection: signing
  # in, setting up the policies, bringing existing listings in.
  class SellingController < ApplicationController
    def show
      @settings = SellingSettings.current
      @account = EbayAccount.current
      @env = Ebay::Environment.name
      @policies = (Selling::Setup.new(account: @account).available if @account&.connected?)
    rescue Ebay::Error => e
      flash.now[:alert] = "Couldn't read your eBay policies: #{e.message}"
    end

    def update
      @settings = SellingSettings.current
      pounds = %i[large_letter_pence small_parcel_pence minimum_pence].to_h { |f| [ f, (BigDecimal(params[f].to_s.delete("£").presence || "0") * 100).round ] }
      if @settings.update(**pounds, **params.permit(:cut_percent, :cut_every_days, :floor_percent, :floor_days, :postcode, :town).to_h.symbolize_keys)
        redirect_to settings_selling_path, notice: "Saved."
      else
        redirect_to settings_selling_path, alert: @settings.errors.full_messages.to_sentence
      end
    end

    # Off to eBay to sign in; it sends Mark back to #callback.
    def connect
      return redirect_to(settings_selling_path, alert: "opsimath's eBay developer keys and RuName aren't set up yet.") unless Ebay::Environment.seller_ready?

      session[:ebay_state] = SecureRandom.hex(16)
      redirect_to Ebay::UserAuth.new.authorize_url(state: session[:ebay_state]), allow_other_host: true
    end

    def callback
      if params[:code].blank? || params[:state].blank? || params[:state] != session.delete(:ebay_state)
        return redirect_to(settings_selling_path, alert: "eBay sign-in didn't complete#{": #{params[:error_description]}" if params[:error_description]}.")
      end

      account = Ebay::UserAuth.new.connect!(params[:code])
      redirect_to settings_selling_path, notice: "Connected to eBay as #{account.username}."
    rescue Ebay::Error => e
      redirect_to settings_selling_path, alert: e.message
    end

    def setup
      Selling::Setup.new.run(params.permit(:large_letter, :small_parcel, :return, :payment).to_h)
      redirect_to settings_selling_path, notice: "Your eBay policies and location are set up."
    rescue Ebay::Error => e
      redirect_to settings_selling_path, alert: e.message
    end

    def import
      SaleImportJob.perform_later
      redirect_to sales_path(tab: "on_sale"), notice: "Bringing in your eBay listings — they'll appear here in a minute or two."
    end
  end
end
