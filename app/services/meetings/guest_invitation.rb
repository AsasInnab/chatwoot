class Meetings::GuestInvitation
  def initialize(meeting)
    @meeting = meeting
  end

  def location
    @meeting.whatsapp? ? 'WhatsApp call' : @meeting.meet_url
  end

  def google_url
    # Keep the WhatsApp link compact. Free-form notes stay out of the URL.
    params = { action: 'TEMPLATE', text: @meeting.title, dates: "#{timestamp(@meeting.starts_at)}/#{timestamp(@meeting.ends_at)}",
               location: location }
    params[:details] = 'Your host will call you on WhatsApp.' if @meeting.whatsapp?
    "https://calendar.google.com/calendar/r/eventedit?#{URI.encode_www_form(params)}"
  end

  def ical
    lines = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Calendar//Meeting Invitation//EN', 'BEGIN:VEVENT',
             "UID:#{Digest::SHA256.hexdigest(@meeting.event_id)}", "DTSTAMP:#{timestamp(@meeting.updated_at)}",
             "DTSTART:#{timestamp(@meeting.starts_at)}", "DTEND:#{timestamp(@meeting.ends_at)}",
             "SUMMARY:#{escape(@meeting.title)}", "LOCATION:#{escape(location)}", "DESCRIPTION:#{escape(details)}"]
    lines << "URL:#{location}" unless @meeting.whatsapp?
    lines.concat(['BEGIN:VALARM', "TRIGGER:-PT#{ConversationMeeting::REMINDER_MINUTES}M", 'ACTION:DISPLAY',
                  'DESCRIPTION:Meeting reminder', 'END:VALARM', 'END:VEVENT', 'END:VCALENDAR'])
    lines.map { |line| fold(line) }.join("\r\n") + "\r\n"
  end

  private

  def details
    [location, @meeting.description].compact_blank.join("\n\n")
  end

  def timestamp(time)
    time.utc.strftime('%Y%m%dT%H%M%SZ')
  end

  def escape(text)
    text.gsub(/[\\;,]/) { |char| "\\#{char}" }.gsub(/\r\n?|\n/) { '\n' }
  end

  # RFC 5545 counts bytes, including the space at the start of a continuation.
  def fold(line)
    parts = [+'']
    line.each_char do |char|
      parts << +' ' if parts.last.bytesize + char.bytesize > 75
      parts.last << char
    end
    parts.join("\r\n")
  end
end
