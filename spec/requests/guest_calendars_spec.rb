require 'rails_helper'

RSpec.describe 'Guest calendar invitations' do
  let(:meeting) do
    ConversationMeeting.create!(
      conversation: create(:conversation), title: "Coffee, samples; order", request_key: SecureRandom.uuid,
      calendar_email: 'owner@example.com', host_email: 'host@example.com', guest_email: 'buyer@example.com',
      starts_at: 2.days.from_now, duration: 30, status: 'scheduled', meeting_type: 'whatsapp',
      description: "Discuss rates\r\nATTENDEE:#{'茶' * 45}", transcript: 'private transcript'
    )
  end

  it 'serves guest details without credentials, conversation content or email addresses' do
    get guest_calendar_path(token: meeting.invitation_token)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('WhatsApp call', 'Add to Google Calendar')
    expect(response.body).not_to match(/private transcript|example\.com|meet\.google\.com/)
    expect(response.headers['Cache-Control']).to include('no-store')
  end

  it 'uses the latest time, protects iCal boundaries and folds UTF-8 lines' do
    path = guest_calendar_path(token: meeting.invitation_token, format: :ics)
    meeting.update!(starts_at: 4.days.from_now)
    get path
    expect(response.media_type).to eq('text/calendar')
    expect(response.body).to include("DTSTART:#{meeting.starts_at.utc.strftime('%Y%m%dT%H%M%SZ')}", 'TRIGGER:-PT15M')
    expect(response.body).not_to match(/\r\nATTENDEE:|private transcript|example\.com/)
    expect(response.body.split("\r\n")).to all(satisfy { |line| line.bytesize <= 75 && line.dup.force_encoding('UTF-8').valid_encoding? })
  end

  it 'includes the Meet URL only for a Google Meet' do
    meeting.update!(meeting_type: 'google_meet', meet_url: 'https://meet.google.com/abc-defg-hij')
    get guest_calendar_path(token: meeting.invitation_token, format: :ics)
    expect(response.body).to include("URL:#{meeting.meet_url}")
  end

  it 'rejects invalid, expired and cancelled links for both formats' do
    get guest_calendar_path(token: 'bad')
    expect(response).to have_http_status(:gone)
    %i[html ics].each do |format|
      path = guest_calendar_path(token: meeting.invitation_token, format: format)
      travel_to(meeting.ends_at + 1.minute) do
        get path
        expect(response).to have_http_status(:gone)
      end
      meeting.update!(status: 'cancelled')
      get path
      expect(response).to have_http_status(:gone)
      meeting.update!(status: 'scheduled')
    end
  end
end
