class CloudVoice::Incoming
  def initialize(inbox, event, contact)
    @inbox = inbox
    @event = event
    @contact = contact || {}
  end

  def ring
    id = @event.fetch('id')
    session = @inbox.with_lock do
      return if @inbox.messages.exists?(source_id: "cloud-voice/#{id}")

      target = conversation
      return unless target

      call = CloudVoice::Session.create!(target, id)
      call.store_sdp('offer', @event.fetch('session').fetch('sdp'))
      call.finish!('missed') if @event['timestamp'].to_i < 75.seconds.ago.to_i
      call
    end
    return if session.finished?

    session.schedule_timeout
    session.notify
  end

  private

  def conversation
    link = resolve_contact
    return if link.contact.blocked?

    scope = link.contact.conversations.where(inbox_id: @inbox.id)
    scope = scope.where.not(status: :resolved) unless @inbox.lock_to_single_conversation
    scope.last || @inbox.conversations.create!(account: @inbox.account, contact: link.contact, contact_inbox: link)
  end

  def resolve_contact
    phone = @event['from'].to_s.delete_prefix('+').presence
    normalized = Whatsapp::PhoneNumberNormalizationService.new(@inbox).normalize_and_find_contact_by_provider(phone, :cloud) if phone
    ids = Whatsapp::IdentitySourceIdOrderer.new(
      inbox: @inbox, phone_source_id: normalized, source_ids: [@event['from_parent_user_id'], @event['from_user_id']]
    ).perform
    raise CloudVoice::Invalid if ids.empty?

    name = @contact.dig('profile', 'name').presence || ids.first
    attrs = { name: name, phone_number: phone && "+#{phone}" }.compact
    ContactInboxSourceIdResolver.new(inbox: @inbox, source_ids: ids, contact_attributes: attrs, prefer_first_source_id: true).perform
  end
end
