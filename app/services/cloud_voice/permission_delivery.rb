class CloudVoice::PermissionDelivery
  def self.requests(conversation)
    conversation.messages.outgoing.where(private: false)
                .where("additional_attributes ->> 'call_permission_request' = 'true'")
  end

  def self.recent(conversation, template)
    return unless conversation

    scope = requests(conversation)
    # Older permission templates have a template name but no request marker.
    if template
      legacy = conversation.messages.outgoing.where(private: false, status: :failed)
                           .where("additional_attributes -> 'template_params' ->> 'name' = ?", template['name'])
      scope = scope.or(legacy)
    end

    message = scope.where('created_at > ?', 24.hours.ago).reorder(id: :desc).first
    return if !message || message.deleted
    return if message.sent? && message.created_at < 2.minutes.ago

    status(message)
  end

  def self.status(message)
    raise ActiveRecord::RecordNotFound if message.deleted

    # Native sent is also the default for an outgoing message still in the queue.
    state = if message.failed?
              'failed'
            elsif message.delivered? || message.read?
              'delivered'
            else
              'pending'
            end
    code = message.external_error.to_s[/\A\s*(\d{1,8})\b/, 1] if message.failed?
    { message_id: message.id, delivery: state, code: code&.to_i }
  end
end
