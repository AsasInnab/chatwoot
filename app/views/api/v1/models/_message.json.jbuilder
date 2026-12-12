json.id message.id
json.content message.content
json.inbox_id message.inbox_id
json.echo_id message.echo_id if message.echo_id
json.conversation_id message.conversation.display_id
json.message_type message.message_type_before_type_cast
json.content_type message.content_type
json.status message.status
json.content_attributes message.content_attributes
json.created_at message.created_at.to_i
json.private message.private
json.source_id message.source_id
json.account_id message.account_id if message.private? && message.source_id.to_s.start_with?('linked-voice/')
if message.private? && message.source_id.to_s.start_with?('cloud-voice/')
  info = message.additional_attributes&.dig('cloud_voice')
  json.cloud_voice info.slice('direction', 'state', 'seconds', 'capture') if info.is_a?(Hash)
end
if message.private? && message.source_id.to_s.start_with?('meeting/')
  json.scheduled_meeting message.additional_attributes['scheduled_meeting']
  json.account_id message.account_id
end
json.sender message.sender.push_event_data if message.sender
json.attachments message.attachments.map(&:push_event_data) if message.attachments.present?

json.set! :call, message.call.push_event_data if message.content_type == 'voice_call' && message.respond_to?(:call) && message.call.present?
