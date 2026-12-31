# frozen_string_literal: true

# Refuses the forms and the delete button for records that Stripe, a customer's identity
# provider, their owner or their own actions change. Admin::ReadOnlyPolicy says the same,
# but Avo applies policies only when the paid avo-authorization gem is installed.
module Avo::ReadOnlyRecords
  extend ActiveSupport::Concern

  included do
    before_action :refuse_change, only: %i[new create edit update destroy] # rubocop:disable Rails/LexicallyScopedActionFilter
  end

  private

  def refuse_change
    redirect_back_or_to avo.root_path, alert: "These records are read-only here.", status: :see_other # rubocop:disable Rails/I18nLocaleTexts
  end
end
