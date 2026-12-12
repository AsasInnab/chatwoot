class Api::V1::Accounts::LinkedVoiceEventsController < Api::V1::Accounts::BaseController
  def show
    marker = Current.account.messages.where(private: true).find(params[:id])
    authorize marker.conversation, :show?
    @event = CloudVoice::LinkedHistory.new(marker.conversation, pundit_user).fetch([marker]).values.first
    raise ActiveRecord::RecordNotFound unless @event
  end
end
