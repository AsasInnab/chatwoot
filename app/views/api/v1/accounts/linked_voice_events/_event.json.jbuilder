json.messages event[:messages] do |message|
  json.partial! 'api/v1/models/message', formats: [:json], message: message
end
json.redirect event[:redirect] if event[:redirect]
