# Hydrate a page of private references from the original inbox, without
# putting transcript text or attachment URLs on the messaging inbox's cable.
class CloudVoice::LinkedHistory
  def initialize(conversation, user_context)
    @conversation = conversation
    @context = user_context
  end

  def fetch(markers)
    ids = markers.filter_map { |marker| reference_id(marker) }
    return {} if ids.empty?

    @calling = @conversation.account.inboxes.find_by(id: @conversation.inbox.calling_inbox_id)
    return {} unless @calling

    sources = @calling.messages.where(id: ids).includes(:attachments, :sender, conversation: :contact_inbox)
    visible = sources.select { |source| visible?(source) }
    calls, incoming = visible.partition(&:private?)
    call_history(calls).merge(message_history(incoming))
  end

  private

  def reference_id(marker)
    return unless marker.private? && !marker.deleted && marker.conversation_id == @conversation.id

    marker.source_id.to_s[%r{\Alinked-voice/(\d+)\z}, 1]&.to_i
  end

  def visible?(message)
    source = message.conversation
    return false if message.deleted || source.contact_id != @conversation.contact_id
    return false unless @conversation.contact_inbox.source_id == source.contact_inbox.source_id

    @permissions ||= {}
    @permissions.fetch(source.id) { @permissions[source.id] = ConversationPolicy.new(@context, source).show? }
  end

  def call_history(calls)
    sessions = calls.select { |call| valid_call?(call) }
    ids = sessions.flat_map { |call| %w[audio transcript failed].map { |kind| "#{call.source_id}/#{kind}" } }
    media = @calling.messages.where(private: true, source_id: ids).includes(:attachments, :sender).reject(&:deleted)
    grouped = media.group_by { |message| [message.conversation_id, message.source_id.rpartition('/').first] }

    sessions.to_h do |call|
      parts = grouped[[call.conversation_id, call.source_id]]
      [call.id, { messages: [call, *parts] }]
    end
  end

  def valid_call?(call)
    return false unless call.source_id.to_s.start_with?('cloud-voice/')

    CloudVoice::Session.new(call)
    true
  rescue ActiveRecord::RecordNotFound
    false
  end

  def message_history(incoming)
    return {} if incoming.empty?

    redirects = @calling.messages.outgoing.where(conversation_id: incoming.map(&:conversation_id))
                        .where("additional_attributes ->> 'calling_redirect_for' IN (?)", incoming.map { |message| message.id.to_s })
                        .index_by { |message| message.additional_attributes['calling_redirect_for'] }
    incoming.select(&:incoming?).to_h do |message|
      redirect = redirects[message.id]
      [message.id, { messages: [message], redirect: redirect_status(redirect) }]
    end
  end

  def redirect_status(message)
    return unless message
    return 'failed' if message.failed?

    message.source_id.present? ? 'sent' : 'queued'
  end
end
