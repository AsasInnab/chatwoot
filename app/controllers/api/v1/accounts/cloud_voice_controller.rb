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
    template = permission_template
    render json: CloudVoice.options(@calling).merge(
      allowed: actions.include?('start_call'),
      last_request: CloudVoice::PermissionDelivery.recent(@conversation, template),
      calling_number: @main && @calling.channel.phone_number,
      can_request: actions.include?('send_call_permission_request') && (@conversation&.can_reply? || template.present?),
      template_id: template&.fetch('id'),
      template: template && template['components'].find { |part| part['type'] == 'BODY' }['text']
    )
  end

  def request_permission
    raise CloudVoice::Conflict unless @client.permissions(address).include?('send_call_permission_request')

    message = @conversation.can_reply? ? send_prompt : send_permission_template
    render json: CloudVoice::PermissionDelivery.status(message)
  end

  def permission_status
    raise ActiveRecord::RecordNotFound unless @conversation

    message = CloudVoice::PermissionDelivery.requests(@conversation).find(params.require(:message_id))
    render json: CloudVoice::PermissionDelivery.status(message)
  end

  def create
    raise CloudVoice::Conflict unless @client.permissions(address).include?('start_call')

    id = @client.dial(address, description, capture?)
    begin
      session = CloudVoice::Session.create!(@conversation, id, agent: current_user, capture: capture?, main: @main)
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
    verify_access!(@conversation)
    @calling = @conversation.inbox
    if !@session && params[:calling_inbox_id].to_s != @calling.calling_inbox_id.to_s
      raise CloudVoice::Conflict
    end
    route_call if !@session && @calling.calling_inbox_id
    raise ActiveRecord::RecordNotFound unless CloudVoice.enabled?(@calling)

    @client = CloudVoice::Client.new(@calling.channel)
  end

  def verify_access!(conversation)
    authorize conversation, :show?
    raise Pundit::NotAuthorizedError if !@session && conversation.contact.blocked?
    raise Pundit::NotAuthorizedError unless CloudVoice::InboxLink.member?(conversation.inbox, current_user)
  end

  def route_call
    @main = @conversation
    @calling = Current.account.inboxes.find(@main.inbox.calling_inbox_id)
    raise CloudVoice::Conflict unless CloudVoice.enabled?(@calling)
    raise Pundit::NotAuthorizedError unless CloudVoice::InboxLink.member?(@calling, current_user)

    route = CloudVoice::InboxLink.new(@main, @calling)
    @linked_address = route.address
    raise CloudVoice::Conflict unless @linked_address

    create_thread = %w[request_permission create].include?(action_name)
    @conversation = route.conversation(create: create_thread)
    verify_access!(@conversation) if @conversation
    raise CloudVoice::Conflict if !@conversation && create_thread
  end

  def permission_template
    return unless @main && !@conversation&.can_reply?

    CloudVoice::InboxLink.permission_template(@main.inbox)
  end

  def send_permission_template
    template = permission_template
    raise CloudVoice::Conflict unless template && params[:template_id].to_s == template['id'].to_s

    template_params = template.slice('name', 'language', 'category')
    body = template['components'].find { |part| part['type'] == 'BODY' }
    @conversation.messages.create!(account: Current.account, inbox: @calling, sender: current_user,
                                   message_type: :outgoing, content: body['text'],
                                   additional_attributes: { call_permission_request: true, template_params: template_params })
  end

  def send_prompt
    text = @calling.cloud_voice_permission_message || I18n.t('cloud_voice.request')
    result = @client.ask(address, text)
    @conversation.messages.create!(account: Current.account, inbox: @calling, sender: current_user,
                                   message_type: :outgoing, source_id: result.fetch('messages').first.fetch('id'),
                                   additional_attributes: { call_permission_request: true },
                                   content: text.presence || I18n.t('cloud_voice.permission_requested'))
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
    return @linked_address if @linked_address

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
