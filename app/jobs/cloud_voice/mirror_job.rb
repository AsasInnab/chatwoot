class CloudVoice::MirrorJob < ApplicationJob
  queue_as :high
  self.enqueue_after_transaction_commit = true
  retry_on ActiveRecord::RecordNotUnique, ActiveRecord::Deadlocked, wait: 1.second, attempts: 4

  def perform(message_id, main_id, historical: false)
    message = Message.find_by(id: message_id)
    return unless message && message.account.active?

    @main = message.account.inboxes.find_by(id: main_id, calling_inbox_id: message.inbox_id)
    return unless @main && @main.whatsapp?

    @historical = historical
    @source = original(message)
    return unless @source
    return unless @source.private? || permission_granted? || (!@historical && customer_message?)

    @source.with_lock do
      existing = @main.messages.find_by(source_id: reference, private: true)
      return if existing && @historical
      return existing.send_update_event if existing
      return if @source.deleted

      target = destination
      return unless target

      marker = create_marker(target)
      handle_customer_message(marker) if customer_message?
    end
  end

  private

  def original(message)
    return message if message.incoming? && !message.private?
    return unless message.private? && message.source_id.to_s.start_with?('cloud-voice/')
    return message if message.additional_attributes&.dig('cloud_voice', 'direction')

    parent = message.source_id.sub(%r{/(audio|transcript|failed)\z}, '')
    message.conversation.messages.find_by(private: true, source_id: parent) if parent != message.source_id
  end

  def from_contact?
    @source.incoming? && !@source.private? && @source.sender.is_a?(Contact) && !@source.content_attributes['is_unsupported']
  end

  def permission_granted?
    from_contact? && @source.content_attributes['cloud_voice_permission'] == 'accept'
  end

  def customer_message?
    from_contact? && @source.content_attributes['cloud_voice_permission'].blank?
  end

  def reference
    "linked-voice/#{@source.id}"
  end

  def destination
    origin = @source.conversation
    link = CloudVoice::InboxLink.new(origin, @main)
    return unless link.address && !origin.contact.blocked?

    main_id = @source.additional_attributes&.dig('cloud_voice', 'main_id') if @source.private?
    if main_id
      return @main.conversations.joins(:contact_inbox).find_by(id: main_id, contact_id: origin.contact_id,
                                                               contact_inboxes: { source_id: link.address })
    end

    link.conversation(create: !@historical)
  rescue CloudVoice::Conflict
    nil
  end

  def create_marker(target)
    key = @source.private? ? 'cloud_voice.linked_call' : 'cloud_voice.linked_message'
    attrs = { account_id: @main.account_id, inbox_id: @main.id, conversation_id: target.id, private: true,
              message_type: :outgoing, content: I18n.t(key), source_id: reference, created_at: @source.created_at }
    return target.messages.create!(attrs) unless @historical

    # As with native history imports, don't trigger replies, notifications or conversation activity.
    Message.insert_all!([attrs.merge(updated_at: @source.created_at, content_attributes: {}, additional_attributes: {})])
  end

  def handle_customer_message(marker)
    user = @main.calling_notifier
    if user && CloudVoice::InboxLink.member?(@source.inbox, user)
      NotificationBuilder.new(notification_type: 'participating_conversation_new_message', user: user,
                              account: @main.account, primary_actor: marker.conversation, secondary_actor: marker).perform
    end

    return if redirect_paused?

    # Serialize across resolved/reopened conversations on the same calling number.
    @source.conversation.contact_inbox.with_lock do
      redirect unless recently_redirected?
    end
  end

  def redirect_paused?
    ENV.fetch('CLOUD_VOICE_PAUSED_REDIRECT_INBOX_IDS', '').split(',').map(&:strip).include?(@source.inbox_id.to_s)
  end

  def recently_redirected?
    threads = @source.conversation.contact_inbox.conversations.select(:id)
    @source.inbox.messages.outgoing.where(conversation_id: threads).where('created_at > ?', 24.hours.ago)
           .where("additional_attributes ->> 'calling_redirect_for' IS NOT NULL").exists?
  end

  def redirect
    phone = @main.channel.phone_number.to_s.delete_prefix('+')
    return unless phone.match?(/\A[1-9]\d{5,14}\z/) && @source.conversation.can_reply?
    return if @source.created_at < 24.hours.ago

    @source.conversation.messages.create!(
      account: @main.account, inbox: @source.inbox, message_type: :outgoing,
      additional_attributes: { calling_redirect_for: @source.id },
      content: I18n.t('cloud_voice.redirect', link: "https://wa.me/#{phone}")
    )
  end
end
