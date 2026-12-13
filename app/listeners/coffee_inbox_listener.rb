# Only the worker with a configured destination subscribes to this integration.
class CoffeeInboxListener < BaseListener
  def message_created(event)
    message = event.data[:message]
    return unless message && eligible?(message) && message.webhook_sendable? && !message.private?

    enqueue(message.conversation_id, message.id, event.timestamp.to_f)
  end

  def conversation_updated(event)
    conversation = event.data[:conversation]
    changes = event.data[:changed_attributes].to_h.stringify_keys
    return unless conversation && eligible?(conversation)

    previous, current = changes['label_list']
    newly_tagged = (Array(current) - Array(previous)).include?('nick-handling')
    assigned = Array(changes['assignee_id']).last
    return unless newly_tagged || (assigned.present? && assigned.to_s == ENV['COFFEE_INBOX_NICK_ID'])

    enqueue(conversation.id, nil, event.timestamp.to_f)
  end

  private

  def eligible?(record)
    record.account_id.to_s == ENV['COFFEE_INBOX_ACCOUNT_ID'] && record.inbox_id.to_s == ENV['COFFEE_INBOX_ID']
  end

  def enqueue(conversation_id, message_id, timestamp)
    CoffeeInboxJob.perform_later(conversation_id, message_id, timestamp)
  rescue StandardError => e
    # Never replay other listeners (including customer-facing automations) on a queue failure.
    Rails.logger.error("Coffee Inbox enqueue failed: #{e.class}")
  end
end
