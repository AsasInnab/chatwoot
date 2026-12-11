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

// Meta marks the two audio channels independently of who initiated the call.
// Recovered recordings have no channel attribution.
export function transcriptTurns(text, { recovered, agent, customer }) {
  if (!text) return [];
  if (recovered) return [{ text }];
  return text
    .split(/(?=\[(?:Business|Customer)\])/i)
    .map(line => {
      const match = line.match(/^\[(Business|Customer)\]\s*/i);
      if (!match) return { text: line.trim() };
      const business = match[1].toLowerCase() === 'business';
      const name = (business ? agent : customer)?.trim();
      return {
        role: business ? 'AGENT' : 'CUSTOMER',
        name: name && !/^\+?[\d\s().-]+$/.test(name) ? name : '',
        text: line.slice(match[0].length).trim(),
      };
    })
    .filter(turn => turn.text);
}
