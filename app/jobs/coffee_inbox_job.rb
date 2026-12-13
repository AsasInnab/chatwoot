require 'net/http'

class CoffeeInboxJob < ApplicationJob
  queue_as :medium
  class DeliveryError < StandardError; end
  retry_on DeliveryError, wait: :polynomially_longer, attempts: 6

  def perform(conversation_id, message_id, timestamp)
    return if ENV['COFFEE_INBOX_CONFIG'].blank?

    conversation = Conversation.find_by(id: conversation_id, account_id: ENV.fetch('COFFEE_INBOX_ACCOUNT_ID'),
                                        inbox_id: ENV.fetch('COFFEE_INBOX_ID'))
    return unless conversation && conversation.account.active? && conversation.inbox.whatsapp? && !conversation.contact.blocked?

    message = conversation.messages.find_by(id: message_id) if message_id
    return if message_id && (!message || message.private? || message.deleted || !message.webhook_sendable?)

    config = JSON.parse(File.read(ENV.fetch('COFFEE_INBOX_CONFIG')))
    return unless config['enabled'] == true

    occurred_at = message ? message.created_at : Time.at(timestamp.to_f)
    return if occurred_at < Time.iso8601(config.fetch('since'))

    event = classify(conversation, message)
    return unless event

    # Never forward a full Chatwoot webhook, message, phone or contact record.
    event_id = message ? "message-#{message.id}" : "handover-#{conversation.id}-#{timestamp.to_f}"
    data = { account_id: conversation.account_id, inbox_id: conversation.inbox_id, conversation_id: conversation.display_id,
             message_id: message_id, event_id: event_id, event: event }.compact
    self.class.deliver(config, data)
  end

  def self.deliver(config, data)
    # The URL and key live only in the worker secret file, never in job arguments.
    url = config.fetch('url')
    key = config.fetch('key')
    raise DeliveryError unless %r{\Ahttps://api2\.cursor\.sh/automations/webhook/[a-f0-9-]{36}\z}i.match?(url)
    raise DeliveryError if key.blank? || key.match?(/\s/)

    uri = URI(url)
    request = Net::HTTP::Post.new(uri, 'Authorization' => "Bearer #{key}", 'Content-Type' => 'application/json')
    request.body = JSON.generate(data)
    result = Net::HTTP.start(uri.host, 443, use_ssl: true, open_timeout: 5, read_timeout: 12, write_timeout: 5) do |http|
      http.request(request)
    end
    raise DeliveryError, "Coffee Inbox HTTP #{result.code}" unless result.is_a?(Net::HTTPSuccess)
  rescue IOError, SocketError, SystemCallError, OpenSSL::SSL::SSLError, Timeout::Error, Net::ProtocolError => e
    raise DeliveryError, e.class.name, cause: nil
  end

  private

  def classify(conversation, message)
    unless message
      return 'handover' if human?(conversation)

      return
    end

    return 'message_created' unless message.incoming? && message.sender_type == 'Contact'
    return 'message_created' if message.content_attributes['cloud_voice_permission'].present? || message.content_attributes['is_unsupported']
    return 'message_created' if human?(conversation)

    # Multiple threads may exist for one contact. A reopened thread isn't a new prospect.
    inbox = conversation.inbox
    threads = inbox.conversations.where(contact_id: conversation.contact_id)
    prior = inbox.messages.where(conversation_id: threads.select(:id), private: false, message_type: [:incoming, :outgoing, :template])
    return 'message_created' if prior.where('messages.id < ?', message.id).exists?
    related = conversation.account.conversations.where(inbox_id: [inbox.id, inbox.calling_inbox_id].compact,
                                                       contact_id: conversation.contact_id)
    return 'message_created' if related.tagged_with('nick-handling').exists?
    return 'message_created' if ENV['COFFEE_INBOX_NICK_ID'].present? && related.exists?(assignee_id: ENV['COFFEE_INBOX_NICK_ID'])

    'new_prospect'
  end

  def human?(conversation)
    conversation.label_list.include?('nick-handling') ||
      (conversation.assignee_id.present? && conversation.assignee_id.to_s == ENV['COFFEE_INBOX_NICK_ID'])
  end
end
