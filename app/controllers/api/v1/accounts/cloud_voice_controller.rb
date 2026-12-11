class Api::V1::Accounts::CloudVoiceController < Api::V1::Accounts::BaseController
  before_action :load_conversation

  rescue_from CloudVoice::Invalid do
    head :unprocessable_entity
  end
  rescue_from CloudVoice::Conflict do
    head :conflict
  end
  rescue_from CloudVoice::ProviderError do |error|
    render json: { code: error.message.to_i }, status: :bad_gateway
  end

  def show
    render json: @session.view(current_user)
  end

  def permission
    actions = @client.permissions(address)
    render json: CloudVoice.options(@conversation.inbox).merge(allowed: actions.include?('start_call'),
                                          can_request: actions.include?('send_call_permission_request') && @conversation.can_reply?)
  end

  def request_permission
    raise CloudVoice::Conflict unless @conversation.can_reply? && @client.permissions(address).include?('send_call_permission_request')

    # An empty override intentionally sends the native permission prompt alone.
    text = @conversation.inbox.cloud_voice_permission_message || I18n.t('cloud_voice.request')
    result = @client.ask(address, text)
    @conversation.messages.create!(account_id: Current.account.id, inbox: @conversation.inbox, sender: current_user,
                                   message_type: :outgoing, source_id: result.fetch('messages').first.fetch('id'),
                                   content: text.presence || I18n.t('cloud_voice.permission_requested'))
    head :ok
  end

  def create
    raise CloudVoice::Conflict unless @client.permissions(address).include?('start_call')

    id = @client.dial(address, description, capture?)
    begin
      session = CloudVoice::Session.create!(@conversation, id, agent: current_user, capture: capture?)
    rescue StandardError
      @client.call('terminate', call_id: id)
      raise
    end
    session.schedule_timeout
    render json: session.view(current_user)
  end

  def prepare
    update_session do
      raise CloudVoice::Conflict unless @session.state == 'ringing' && @session.sdp('offer')

      @client.answer(@session.call_id, 'pre_accept', description)
      @session.store_sdp('local', description)
      @session.note.sender = current_user
      @session.change!('connecting')
    end
  end

  def accept
    update_session do
      require_owner!
      answer = @session.sdp('local')
      raise CloudVoice::Conflict unless @session.state == 'connecting' && answer

      @client.answer(@session.call_id, 'accept', answer, capture: capture?)
      @session.change!('live', capture: capture?)
    end
  end

  def reject
    update_session do
      raise CloudVoice::Conflict unless @session.state == 'ringing'

      @client.call('reject', call_id: @session.call_id)
      @session.note.sender = current_user
      @session.finish!('declined')
    end
  end

  def terminate
    update_session do
      require_owner!
      next if @session.finished?

      @client.call('terminate', call_id: @session.call_id)
      @session.finish!
    end
  end

  private

  def load_conversation
    raise Pundit::NotAuthorizedError unless current_user && Current.account_user

    if request.path_parameters[:id]
      @session = CloudVoice::Session.new(Current.account.messages.where(private: true).find(params[:id]))
      @conversation = @session.note.conversation
    else
      @conversation = Current.account.conversations.find_by!(display_id: params.require(:conversation_id))
    end
    authorize @conversation, :show?
    raise Pundit::NotAuthorizedError if @conversation.contact.blocked? && !@session
    inbox = @conversation.inbox
    raise Pundit::NotAuthorizedError unless Current.account_user.administrator? || inbox.members.exists?(id: current_user.id)
    raise ActiveRecord::RecordNotFound unless CloudVoice.enabled?(inbox)

    @client = CloudVoice::Client.new(inbox.channel)
  end

  def description
    sdp = params.require(:sdp)
    raise CloudVoice::Invalid unless sdp.is_a?(String) && sdp.bytesize <= 65_536 && sdp.start_with?('v=0') && sdp.match?(/^m=audio /)
    raise CloudVoice::Invalid if sdp.match?(/^m=(?!audio )/)

    sdp
  end

  def capture?
    flag = params.fetch(:capture, false)
    raise CloudVoice::Invalid unless [true, false].include?(flag)

    flag
  end

  def address
    value = @conversation.contact_inbox.source_id.to_s
    raise CloudVoice::Invalid unless value.match?(RegexHelper::WHATSAPP_CHANNEL_REGEX)

    value
  end

  def require_owner!
    raise Pundit::NotAuthorizedError unless @session.note.sender == current_user
  end

  def update_session(&block)
    @session.note.with_lock do
      raise ActiveRecord::RecordNotFound if @session.note.deleted

      block.call
    end
    @session.notify
    render json: @session.view(current_user)
  end
end
