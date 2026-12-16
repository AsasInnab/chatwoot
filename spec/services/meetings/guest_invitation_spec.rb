require 'rails_helper'

RSpec.describe Meetings::GuestInvitation do
  let(:meeting) do
    ConversationMeeting.new(
      conversation: create(:conversation), title: 'Coffee, samples', request_key: SecureRandom.uuid,
      calendar_email: 'owner@example.com', host_email: 'host@example.com', guest_email: 'buyer@example.com',
      starts_at: 2.days.from_now, duration: 30, status: 'scheduled', meeting_type: 'whatsapp', updated_at: Time.current,
      description: "Discuss rates\r\nATTENDEE:#{'茶' * 45}", transcript: 'private transcript'
    )
  end
  let(:invite) { described_class.new(meeting) }

  it 'exports an independent invitation with no CRM links, addresses or transcript' do
    expect(invite.ical).to include('LOCATION:WhatsApp call', 'TRIGGER:-PT15M')
    expect(invite.ical).not_to match(/chatwoot|private transcript|example\.com|meet\.google\.com|\r\nATTENDEE:/i)
    expect(invite.ical.split("\r\n")).to all(satisfy { |line| line.bytesize <= 75 && line.dup.force_encoding('UTF-8').valid_encoding? })
    url = URI.parse(invite.google_url)
    expect(url.host).to eq('calendar.google.com')
    fields = URI.decode_www_form(url.query).to_h
    expect(fields).to include('location' => 'WhatsApp call', 'text' => meeting.title, 'action' => 'TEMPLATE')
    expect(fields['dates']).to eq([meeting.starts_at, meeting.ends_at].map { |time| time.utc.strftime('%Y%m%dT%H%M%SZ') }.join('/'))
    expect(fields.to_s).not_to match(/private transcript|example\.com|Discuss rates/)
  end

  it 'encodes a physical address in both invitations without a video link or private details' do
    meeting.assign_attributes(meeting_type: 'in_person', location: "Tower A, level 9; unit 09M\nSCBD & Plaza")
    expect(meeting).to be_shareable
    expect(invite.ical).to include('LOCATION:Tower A\, level 9\; unit 09M\nSCBD & Plaza')
    expect(invite.ical).not_to match(/URL:|example\.com|private transcript/)
    fields = URI.decode_www_form(URI.parse(invite.google_url).query).to_h
    expect(fields['location']).to eq(meeting.location)
    expect(fields).not_to have_key('details')
  end

  it 'includes the Meet URL in both exports for video bookings' do
    meeting.assign_attributes(meeting_type: 'google_meet', meet_url: 'https://meet.google.com/abc-defg-hij')
    expect(invite.ical).to include("URL:#{meeting.meet_url}")
    expect(URI.decode_www_form(URI.parse(invite.google_url).query).to_h['location']).to eq(meeting.meet_url)
  end

  it 'keeps cancelled or past bookings private' do
    meeting.status = 'cancelled'
    expect(meeting).not_to be_shareable
    meeting.assign_attributes(status: 'scheduled', starts_at: 1.day.ago)
    expect(meeting).not_to be_shareable
  end
end
