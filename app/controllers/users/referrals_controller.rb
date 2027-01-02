# frozen_string_literal: true

class Users::ReferralsController < ApplicationController
  before_action :set_referral_code

  def index
    @referrals = current_user.referrals.includes(:referee).order(created_at: :desc)
  end

  def qr_code; end

  private

  def set_referral_code
    @referral_code = current_user.referral_codes.first_or_create!
    @referral_url = root_url(Refer.param_name => @referral_code.code)
  end
end
