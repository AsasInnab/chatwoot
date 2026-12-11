// Keep the underlying messages intact for search, paging and attachment access.
// Media can arrive minutes later, out of order, or between unrelated messages.
export function groupCallHistory(messages) {
  const calls = new Map();
  const children = new Set();
  const key = (m, source) => [m.inboxId, m.conversationId, source].join(':');
  const eligible = m =>
    m.private === true &&
    m.sourceId?.startsWith('cloud-voice/') &&
    !m.contentAttributes?.deleted;

  messages.forEach(message => {
    if (!eligible(message)) return;
    const info = message.cloudVoice || message.additionalAttributes?.cloudVoice;
    if (!info?.direction || !info.state) return;
    calls.set(key(message, message.sourceId), { info, message, parts: {} });
  });

  if (!calls.size) return messages;
  messages.forEach(message => {
    if (!eligible(message)) return;
    const match = message.sourceId.match(/^(.+)\/(audio|transcript|failed)$/);
    if (!match) return;
    const call = calls.get(key(message, match[1]));
    const kind = match[2];
    if (!call || call.parts[kind]) return;
    if (kind === 'audio' && !message.attachments?.[0]?.dataUrl) return;
    call.parts[kind] = message;
    children.add(message);
  });

  return messages
    .filter(m => !children.has(m))
    .map(message => {
      const call = calls.get(key(message, message.sourceId));
      return call?.message === message
        ? { ...message, callHistory: call }
        : message;
    });
}
