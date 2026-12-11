class Whatsapp::Sync::Importer
  class MissingMediaMessage < StandardError; end

  def initialize(inbox)
    @inbox = inbox
    @directory = Whatsapp::Sync::Directory.new(inbox)
    @threads = Whatsapp::Sync::ThreadImporter.new(inbox, @directory)
    @result = { contacts: 0, messages: 0, media: 0, progress: [], errors: [] }
  end

  def perform(value)
    @result[:errors].concat(Array(value['errors']).pluck('code'))
    Array(value['state_sync']).each_slice(30) do |slice|
      @inbox.with_lock do
        slice.each { |event| sync_contact(event) }
      end
    end
    Array(value['history']).each { |phase| sync_phase(phase) }
    (Array(value['messages']) + Array(value['message_echoes'])).each { |event| attach_media(event) }
    @result
  end

  private

  def sync_contact(event)
    return unless event['type'] == 'contact' && %w[add remove].include?(event['action'])

    link = @directory.resolve(event.fetch('contact'), change: event)
    @result[:contacts] += 1 if link
  rescue Whatsapp::Sync::Directory::IdentityConflict
    @result[:errors] << 'contact_conflict'
  end

  def sync_phase(phase)
    @result[:errors].concat(Array(phase['errors']).pluck('code'))
    @result[:progress] << phase.fetch('metadata', {}).slice('phase', 'chunk_order', 'progress')
    Array(phase['threads']).each do |thread|
      @inbox.with_lock { @result[:messages] += @threads.import(thread) }
    rescue Whatsapp::Sync::Directory::IdentityConflict
      @result[:errors] << 'thread_conflict'
    end
  end

  def attach_media(event)
    type = event['type']
    return unless %w[image video document sticker audio].include?(type)

    data = event.fetch(type)
    message = Message.unscoped.find_by(account_id: @inbox.account_id, inbox_id: @inbox.id, source_id: event.fetch('id'))
    raise MissingMediaMessage unless message
    return if message.attachments.exists? || !message.additional_attributes.to_h['whatsapp_history']

    CloudVoice::Client.new(@inbox.channel).download(data.fetch('id'), data.fetch('sha256')) do |file|
      message.with_lock do
        next if message.attachments.exists?

        kind = { 'document' => 'file', 'sticker' => 'image' }.fetch(type, type)
        attachment = message.attachments.build(account_id: @inbox.account_id, file_type: kind)
        mime = data.fetch('mime_type').split(';').first
        extension = Marcel::Magic.new(mime).extensions.first
        name = data['filename'].presence || [type, extension].compact.join('.')
        attachment.file.attach(io: file, filename: File.basename(name), content_type: mime)
        attachment.save!
        @result[:media] += 1
      end
    end
  end
end
