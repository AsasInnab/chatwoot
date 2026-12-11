class CloudVoice::ArchiveJob < ApplicationJob
  queue_as :high
  self.log_arguments = false
  retry_on CloudVoice::ProviderError, Timeout::Error, SocketError, SystemCallError, wait: :polynomially_longer, attempts: 7 do |job, _|
    job.report_failure
  end

  def perform(inbox_id, call_id, kind, media_id, checksum)
    @inbox = Inbox.find(inbox_id)
    return unless CloudVoice.enabled?(@inbox) && @inbox.account.active?

    @note = @inbox.messages.find_by(private: true, source_id: "cloud-voice/#{call_id}")
    return unless @note && !@note.deleted && CloudVoice::Session.new(@note).attributes['capture']

    @kind = kind
    return if saved?

    CloudVoice::Client.new(@inbox.channel).download(media_id, checksum) do |file|
      save(file)
    end
  end

  def report_failure
    return unless @note && @kind

    @note.with_lock do
      return if saved? || @note.deleted

      build_note(I18n.t("cloud_voice.#{@kind}_failed"), 'failed').save!
    end
  end

  private

  def saved?
    @note.conversation.messages.exists?(source_id: "#{@note.source_id}/#{@kind}")
  end

  def build_note(text, suffix = @kind)
    @note.conversation.messages.build(account_id: @inbox.account_id, inbox: @inbox, sender: @note.sender,
                                      private: true, message_type: :outgoing, content: text,
                                      source_id: "#{@note.source_id}/#{suffix}")
  end

  def save(file)
    audio = @kind == 'audio'
    text = I18n.t("cloud_voice.#{@kind}", id: @note.id)
    if audio
      raise CloudVoice::Invalid unless file.read(4) == 'OggS'
    else
      text += "\n\n#{JSON.parse(file.read).fetch('transcript').fetch('text').to_s.truncate(140_000)}"
    end
    file.rewind
    @note.with_lock do
      return if saved? || @note.deleted

      message = build_note(text)
      attachment = message.attachments.build(account_id: @inbox.account_id, file_type: audio ? :audio : :file)
      attachment.file.attach(io: file, filename: "whatsapp-#{@note.id}.#{audio ? 'ogg' : 'json'}",
                             content_type: audio ? 'audio/ogg' : 'application/json', identify: false)
      message.save!
    end
  end
end
