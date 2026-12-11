class Whatsapp::Sync::ThreadImporter
  def initialize(inbox, directory)
    @inbox = inbox
    @directory = directory
    @business = inbox.channel.phone_number.delete_prefix('+')
  end

  def import(thread)
    identity = thread.fetch('context', {}).dup
    identity['phone_number'] = identity['wa_id'].presence || thread['id']
    items = Array(thread['messages']) + Array(thread['message_echoes'])
    pending = missing(items)
    return 0 if pending.empty?

    link = @directory.resolve(identity)
    raise Whatsapp::Sync::Directory::IdentityConflict unless link

    @contact = link.contact
    rows = pending.map { |message| attributes(message) }.sort_by { |row| row[:created_at] }
    first = rows.first[:created_at]
    last = rows.last[:created_at]
    conversation = thread_conversation(link, first, last)
    rows.each_slice(250) do |slice|
      Message.insert_all!(slice.map { |row| row.merge(conversation_id: conversation.id) }, returning: false)
    end
    update_dates(conversation, first, last)
    rows.size
  end

  private

  def missing(items)
    items = items.uniq { |item| item.fetch('id') }
    ids = items.map { |item| item.fetch('id') }
    existing = ids.each_slice(500).flat_map do |slice|
      Message.unscoped.where(account_id: @inbox.account_id, inbox_id: @inbox.id, source_id: slice).pluck(:source_id)
    end.to_set
    items.reject { |item| existing.include?(item['id']) }
  end

  def thread_conversation(link, first, last)
    scope = @inbox.conversations.where(contact_id: link.contact_id, account_id: @inbox.account_id)
    current = scope.order(:created_at, :id).lock.first
    return current if current

    # Archive historical threads quietly. Database triggers allocate display IDs.
    row = { account_id: @inbox.account_id, inbox_id: @inbox.id, contact_id: link.contact_id, contact_inbox_id: link.id,
            status: :resolved, created_at: first, updated_at: last, last_activity_at: last, last_message_at: last,
            agent_last_seen_at: last, additional_attributes: { 'whatsapp_history' => true } }
    id = Conversation.insert_all!([row], returning: %w[id]).rows.first.first
    Conversation.find(id)
  end

  def update_dates(conversation, first, last)
    imported = conversation.additional_attributes.to_h['whatsapp_history']
    attrs = { created_at: [conversation.created_at, first].min,
              last_activity_at: [conversation.last_activity_at, last].compact.max,
              last_message_at: [conversation.last_message_at, last].compact.max }
    attrs[:agent_last_seen_at] = [conversation.agent_last_seen_at, last].compact.max if imported && conversation.resolved?
    conversation.update_columns(attrs)
    @contact.update_columns(last_activity_at: last) if @contact.last_activity_at.nil? || @contact.last_activity_at < last
  end

  def attributes(message)
    sent = message['from'].to_s.delete_prefix('+') == @business || (message['from'].blank? && message['from_user_id'].blank? && message['to_user_id'].present?)
    at = Time.at(Integer(message.fetch('timestamp'))).utc
    status = message.dig('history_context', 'status').to_s.downcase
    body = content(message).delete("\u0000").first(150_000)
    {
      account_id: @inbox.account_id, inbox_id: @inbox.id, source_id: message.fetch('id'),
      message_type: sent ? :outgoing : :incoming, sender_type: sent ? nil : 'Contact', sender_id: sent ? nil : @contact.id,
      status: sent && %w[read delivered sent].include?(status) ? status : 'sent',
      content: body, processed_message_content: body, created_at: at, updated_at: at,
      content_attributes: sent ? { 'external_echo' => true } : {},
      additional_attributes: { 'whatsapp_history' => true, 'whatsapp_type' => message['type'] }
    }
  end

  def content(message)
    type = message.fetch('type')
    data = message[type] || {}
    case type
    when 'text' then data['body'].to_s
    when 'location' then [data['name'], data['address'], data['latitude'], data['longitude']].compact.join(' ')
    when 'contacts' then Array(data).map { |v| [v.dig('name', 'formatted_name'), *Array(v['phones']).pluck('phone')].compact.join(' ') }.join("\n")
    when 'reaction' then data['emoji'].presence || '[Reaction removed]'
    when 'interactive' then data.dig('list_reply', 'title') || data.dig('button_reply', 'title') || '[Interactive message]'
    else
      detail = data.is_a?(Hash) && (data['caption'].presence || data['filename'].presence || data['text'].presence || data['body'].presence)
      detail || "[#{type.humanize}]"
    end
  end
end
