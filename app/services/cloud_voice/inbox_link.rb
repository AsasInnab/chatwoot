class CloudVoice::InboxLink
  # The admin inbox update transaction also saves the other native inbox settings.
  def self.configure(main, params)
    raise Pundit::NotAuthorizedError unless Current.account_user&.administrator?
    raise ActionController::ParameterMissing, :calling_link unless params.respond_to?(:permit) && params.key?(:inbox_id)

    main.account.lock!
    main.reload
    data = params.permit(:inbox_id, :notifier_id, :template_id)
    if params[:inbox_id].nil?
      main.assign_attributes(calling_inbox: nil, calling_notifier: nil, calling_template_id: nil)
      return
    end

    target = main.account.inboxes.find(data.require(:inbox_id))
    agent = main.account.users.find(data.require(:notifier_id))
    valid = main.whatsapp? && main.channel.voice_calling_supported? && !main.channel.voice_enabled? && !CloudVoice.enabled?(main) &&
            main.id != target.id && !main.messaging_inbox && CloudVoice.enabled?(target) && !target.calling_inbox_id &&
            !main.account.inboxes.where(calling_inbox_id: target.id).where.not(id: main.id).exists?
    unless valid && [main, target].all? { |inbox| member?(inbox, agent) }
      main.errors.add(:calling_inbox, :invalid)
      raise ActiveRecord::RecordInvalid, main
    end

    main.assign_attributes(calling_inbox: target, calling_notifier: agent, calling_template_id: data[:template_id].presence)
    return if main.calling_template_id.blank? || permission_template(main)

    main.errors.add(:calling_template_id, :invalid)
    raise ActiveRecord::RecordInvalid, main
  end

  def self.member?(inbox, user)
    inbox.account.account_users.exists?(user_id: user.id, role: :administrator) || inbox.members.exists?(id: user.id)
  end

  def self.permission_template(main)
    return if main.calling_template_id.blank?

    Array(main.calling_inbox.channel.message_templates).find do |template|
      next unless template['id'].to_s == main.calling_template_id && template['status'].to_s.upcase == 'APPROVED'

      components = Array(template['components'])
      components.any? { |part| part['type'] == 'CALL_PERMISSION_REQUEST' } &&
        components.any? { |part| part['type'] == 'BODY' && part['text'].present? } &&
        components.all? { |part| %w[BODY FOOTER CALL_PERMISSION_REQUEST].include?(part['type']) && !part['text'].to_s.include?('{{') }
    end
  end

  def initialize(source, destination)
    @source = source
    @destination = destination
    @contact = source.contact
  end

  # Never copy a business-scoped WhatsApp ID to a different business number.
  # Only route a verified phone address belonging to this exact contact.
  def address
    phone = @source.contact_inbox.source_id.to_s
    return unless phone.match?(/\A[1-9]\d{5,14}\z/) && @source.account_id == @destination.account_id
    return unless @contact.phone_number.to_s.delete_prefix('+') == phone

    phone
  end

  def conversation(create: false)
    return unless address && !@contact.blocked?

    @contact.with_lock do
      binding = @destination.contact_inboxes.find_by(source_id: address)
      raise CloudVoice::Conflict if binding && binding.contact_id != @contact.id

      if create && !binding
        binding = @destination.contact_inboxes.create!(contact: @contact, source_id: address)
      end
      return unless binding

      existing = binding.conversations.order(id: :desc).first
      existing || (ConversationBuilder.new(contact_inbox: binding, params: {}).perform if create)
    end
  end
end
