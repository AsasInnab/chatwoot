class MessageFinder
  MESSAGE_ID_MAX = 2_147_483_647

  def initialize(conversation, params)
    @conversation = conversation
    @params = params
  end

  def perform
    return chronological_page if WhatsappSyncBatch.inbox_ids.include?(@conversation.inbox_id) || @conversation.inbox.calling_inbox_id

    current_messages
  end

  private

  def conversation_messages
    @conversation.messages.includes(:attachments, :sender, sender: { avatar_attachment: [:blob] })
  end

  def messages
    return conversation_messages if @params[:filter_internal_messages].blank?

    conversation_messages.where.not('private = ? OR message_type = ?', true, 2)
  end

  # Historical messages have newer database IDs than recent live traffic.
  # Keep the public message-ID cursor, but compare the full chronological key.
  def chronological_page
    scope = messages
    before = @params[:before].presence
    after = @params[:after].presence
    return scope.none if oversized_message_id?(after)

    scope = scope.where(cursor_condition(before, :lt)) if before && !oversized_message_id?(before)
    if after
      scope = scope.where(cursor_condition(after, before ? :gteq : :gt))
      return scope.reorder(created_at: :asc, id: :asc).limit(before ? 1000 : 100)
    end

    scope.reorder(created_at: :desc, id: :desc).limit(20).reverse
  end

  def cursor_condition(value, operator)
    id = normalized_message_id(value)
    time = @conversation.messages.reorder(nil).where(id: id).pick(:created_at)
    table = Message.arel_table
    comparison = table[:id].public_send(operator, id)
    return comparison unless time

    direction = operator == :lt ? :lt : :gt
    table[:created_at].public_send(direction, time).or(table[:created_at].eq(time).and(comparison))
  end

  def current_messages
    return messages.none if oversized_message_id?(@params[:after])

    if @params[:after].present? && @params[:before].present?
      messages_between(normalized_message_id(@params[:after]), @params[:before].to_i)
    elsif @params[:before].present?
      messages_before(@params[:before].to_i)
    elsif @params[:after].present?
      messages_after(normalized_message_id(@params[:after]))
    else
      messages_latest
    end
  end

  def messages_after(after_id)
    messages.reorder('created_at asc').where('id > ?', after_id).limit(100)
  end

  def messages_before(before_id)
    return messages_latest if oversized_message_id?(before_id)

    before_id = normalized_message_id(before_id)
    messages.reorder('created_at desc').where('id < ?', before_id).limit(20).reverse
  end

  def messages_between(after_id, before_id)
    message_scope = messages.reorder('created_at asc').where('id >= ?', after_id)
    message_scope = message_scope.where('id < ?', normalized_message_id(before_id)) unless oversized_message_id?(before_id)
    message_scope.limit(1000)
  end

  def messages_latest
    messages.reorder('created_at desc').limit(20).reverse
  end

  def normalized_message_id(value)
    value.to_i.clamp(0, MESSAGE_ID_MAX)
  end

  def oversized_message_id?(value)
    value.to_i > MESSAGE_ID_MAX
  end
end

MessageFinder.prepend_mod_with('MessageFinder')
