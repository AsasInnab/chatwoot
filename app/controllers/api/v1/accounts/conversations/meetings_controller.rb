class Api::V1::Accounts::Conversations::MeetingsController < Api::V1::Accounts::Conversations::BaseController
  before_action :require_agent
  before_action :set_meeting, except: :create
  rescue_from Meetings::GoogleCalendar::Error, with: :calendar_error
  rescue_from ActiveRecord::RecordInvalid, with: :invalid_meeting

  def create
    connection = account_calendar
    return render_error('calendar_required', :unprocessable_entity) unless connection

    attributes = booking_params
    @meeting = ConversationMeeting.create_or_find_by!(conversation: @conversation, request_key: attributes.delete(:request_key)) do |row|
      row.assign_attributes(attributes)
      row.calendar_email = connection.calendar_email
      row.host_email = connection.host_email.presence || connection.calendar_email
    end
    @meeting.with_lock do
      if @meeting.status == 'pending'
        # A deterministic Google event ID also covers a timeout after Google commits.
        apply_event!(client.create(@meeting))
      end
    end
    present
  end

  def show
    present
  end

  def refresh
    @meeting.with_lock { apply_event!(client.fetch(@meeting)) }
    present
  rescue Meetings::GoogleCalendar::Missing
    mark_cancelled!
    present
  end

  def update
    return render_error('cancelled', :conflict) if @meeting.status == 'cancelled'

    @meeting.with_lock do
      raise Meetings::GoogleCalendar::Error if @meeting.status == 'cancelled'

      @meeting.assign_attributes(booking_params.slice(:starts_at, :duration, :description, :location))
      @meeting.validate!
      apply_event!(client.reschedule(@meeting))
    end
    present
  end

  def destroy
    @meeting.with_lock do
      client.cancel(@meeting) unless @meeting.status == 'cancelled'
      mark_cancelled!
    end
    present
  end

  def transcript
    @meeting.with_lock do
      @meeting.update!(transcript: params.require(:transcript).strip)
      @meeting.publish_card!
    end
    present
  end

  private

  def require_agent
    raise Pundit::NotAuthorizedError unless Current.account_user && Current.user.is_a?(User)
  end

  def booking_params
    params.permit(:request_key, :meeting_type, :location, :title, :starts_at, :duration, :description, :guest_email).tap do |values|
      values[:guest_email] = values[:guest_email].to_s.strip.presence if values.key?(:guest_email)
    end
  end

  def set_meeting
    @meeting = ConversationMeeting.find_by!(conversation: @conversation, id: params[:id])
  end

  def account_calendar
    @account_calendar ||= MeetingCalendar.find_by(account_id: Current.account.id)
  end

  def client
    connection = account_calendar
    raise Meetings::GoogleCalendar::Error unless connection && connection.calendar_email.casecmp?(@meeting.calendar_email)

    @client ||= Meetings::GoogleCalendar.new(connection)
  end

  def apply_event!(event)
    return mark_cancelled! if event['status'] == 'cancelled'

    @meeting.description = event['description'].to_s if event.key?('description')
    if @meeting.google_meet?
      apply_conference!(event)
    else
      @meeting.location = event['location'] if @meeting.in_person?
      @meeting.assign_attributes(status: 'scheduled', meet_url: nil)
    end
    sync_time(event)
    @meeting.save!(validate: false)
    @meeting.publish_card!
  end

  def apply_conference!(event)
    url = event['hangoutLink'].presence || Array(event.dig('conferenceData', 'entryPoints')).find { |point| point['entryPointType'] == 'video' }&.fetch('uri', nil)
    url = nil unless %r{\Ahttps://meet\.google\.com/[a-z]{3}-[a-z]{4}-[a-z]{3}\z}.match?(url.to_s)
    conference = event.dig('conferenceData', 'createRequest', 'status', 'statusCode')
    status = url ? 'scheduled' : (conference == 'failure' ? 'link_failed' : 'preparing')
    @meeting.assign_attributes(status: status, meet_url: url)
  end

  def sync_time(event)
    # Google may have been edited directly on the organizer's calendar.
    if event.dig('start', 'dateTime') && event.dig('end', 'dateTime')
      start_time = Time.iso8601(event.dig('start', 'dateTime'))
      duration = ((Time.iso8601(event.dig('end', 'dateTime')) - start_time) / 60).round
      @meeting.assign_attributes(starts_at: start_time, duration: duration)
    end
  end

  def mark_cancelled!
    @meeting.update_columns(status: 'cancelled', meet_url: nil, updated_at: Time.current)
    @meeting.publish_card!
  end

  def present
    data = @meeting.card.merge(transcript: @meeting.transcript)
    if @meeting.shareable?
      invite = Meetings::GuestInvitation.new(@meeting)
      data[:calendar_url] = invite.google_url
      data[:calendar_file] = invite.ical
    end
    render json: data
  end

  def calendar_error
    render_error('calendar_error', :bad_gateway)
  end

  def invalid_meeting(exception)
    return render_error('invalid', :unprocessable_entity) unless exception.record.is_a?(ConversationMeeting)

    errors = exception.record.errors
    render json: { error: 'invalid', message: "#{errors.full_messages.join('. ')}.", errors: errors.to_hash }, status: :unprocessable_entity
  end

  def render_error(code, status)
    render json: { error: code, message: I18n.t("errors.meetings.#{code}") }, status: status
  end
end
