class Meetings::GoogleCalendar
  include GoogleConcern

  class Error < StandardError; end
  class Missing < Error; end
  class Duplicate < Error; end

  EVENTS_SCOPE = 'https://www.googleapis.com/auth/calendar.events'.freeze
  SCOPE = "openid email #{EVENTS_SCOPE}".freeze
  BASE = 'https://www.googleapis.com/calendar/v3/calendars'.freeze

  def self.callback_uri
    "#{ENV.fetch('FRONTEND_URL').delete_suffix('/')}/google/callback"
  end

  def initialize(connection = nil)
    @connection = connection
  end

  def authorization_url(state, challenge)
    google_client.auth_code.authorize_url(redirect_uri: self.class.callback_uri, scope: SCOPE, state: state,
                                         code_challenge: challenge, code_challenge_method: 'S256',
                                         access_type: 'offline', prompt: 'select_account consent')
  end

  def exchange(code, verifier)
    token = google_client.auth_code.get_token(code, redirect_uri: self.class.callback_uri, code_verifier: verifier)
    userinfo = token.get('https://openidconnect.googleapis.com/v1/userinfo').parsed
    raise Error unless userinfo['email_verified'] && userinfo['email'].present? && token.refresh_token.present?
    raise Error unless token.params.fetch('scope', '').split.include?(EVENTS_SCOPE)

    [userinfo.fetch('email'), token.refresh_token]
  end

  def create(meeting)
    body = attributes(meeting).merge(
      id: meeting.event_id,
      extendedProperties: { private: { chatwootMeeting: meeting.event_id } },
      reminders: { useDefault: false, overrides: [{ method: 'popup', minutes: ConversationMeeting::REMINDER_MINUTES }] }
    )
    if meeting.google_meet?
      body[:conferenceData] = { createRequest: { requestId: meeting.event_id, conferenceSolutionKey: { type: 'hangoutsMeet' } } }
    else
      body[:location] = meeting.calendar_location
    end
    call(:post, events_url(meeting), body)
  rescue Duplicate
    fetch(meeting)
  end

  def fetch(meeting)
    result = call(:get, event_url(meeting))
    raise Error unless result.dig('extendedProperties', 'private', 'chatwootMeeting') == meeting.event_id || result['status'] == 'cancelled'

    result
  end

  def reschedule(meeting)
    changes = attributes(meeting).slice(:start, :end, :description)
    changes[:location] = meeting.location if meeting.will_save_change_to_location? && meeting.in_person?
    call(:patch, event_url(meeting), changes)
  end

  def cancel(meeting)
    call(:delete, event_url(meeting))
  rescue Missing
    nil
  end

  private

  def attributes(meeting)
    guests = [meeting.guest_email, meeting.host_email].compact_blank.uniq.reject { |email| email.casecmp?(meeting.calendar_email) }
    {
      summary: meeting.title,
      start: { dateTime: meeting.starts_at.iso8601 },
      end: { dateTime: meeting.ends_at.iso8601 },
      attendees: guests.map { |address| { email: address } },
      description: meeting.description
    }
  end

  def events_url(meeting)
    "#{BASE}/#{ERB::Util.url_encode(meeting.calendar_email)}/events"
  end

  def event_url(meeting)
    "#{events_url(meeting)}/#{meeting.event_id}"
  end

  def access_token
    @access_token ||= OAuth2::AccessToken.new(google_client, '', refresh_token: @connection.refresh_token).refresh!.token
  end

  def call(method, url, body = nil)
    options = { headers: { 'Authorization' => "Bearer #{access_token}", 'Content-Type' => 'application/json' }, timeout: 10, follow_redirects: false }
    options[:query] = { conferenceDataVersion: 1, sendUpdates: 'all' } unless method == :get
    options[:body] = body.to_json if body
    response = HTTParty.public_send(method, url, **options)
    raise Missing if [404, 410].include?(response.code)
    raise Duplicate if response.code == 409
    raise Error unless response.success?

    response.body.present? ? response.parsed_response : {}
  rescue OAuth2::Error, Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, JSON::ParserError, Faraday::Error
    raise Error
  end
end
