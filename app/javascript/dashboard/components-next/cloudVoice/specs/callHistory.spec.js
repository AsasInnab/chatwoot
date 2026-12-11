import { describe, expect, it } from 'vitest';
import { groupCallHistory, transcriptTurns } from '../callHistory';

const info = { direction: 'incoming', state: 'ended', seconds: 30 };
const message = { inboxId: 52, conversationId: 1, private: true };
const session = {
  ...message,
  id: 1,
  sourceId: 'cloud-voice/a',
  cloudVoice: info,
};
const audio = {
  ...message,
  id: 2,
  sourceId: 'cloud-voice/a/audio',
  attachments: [{ dataUrl: '/recording' }],
};
const transcript = {
  ...message,
  id: 3,
  sourceId: 'cloud-voice/a/transcript',
  content: 'Transcript\n\nHello',
};

describe('Private WhatsApp call history', () => {
  it('uses the call ID across delays, unrelated notes and multiple calls', () => {
    const other = {
      ...message,
      id: 4,
      sourceId: 'cloud-voice/b',
      additionalAttributes: { cloudVoice: info },
    };
    const normal = { ...message, id: 5, content: 'Follow up' };
    const input = [session, other, normal, transcript, audio];
    const grouped = groupCallHistory(input);
    expect(grouped.map(item => item.id)).toEqual([1, 4, 5]);
    expect(grouped[0].callHistory.parts).toEqual({ audio, transcript });
    expect(grouped[1].callHistory.parts).toEqual({});
    expect(grouped[2]).toBe(normal);
    expect(session).not.toHaveProperty('callHistory');
  });

  it('keeps an unmatched recording visible until its parent page loads', () => {
    expect(groupCallHistory([audio])).toEqual([audio]);
    expect(groupCallHistory([audio, session])[0].callHistory.parts.audio).toBe(
      audio
    );
  });

  it('never folds public, deleted, cross-inbox or cross-conversation messages into a private call', () => {
    const inputs = [
      session,
      { ...audio, private: false },
      { ...audio, inboxId: 3 },
      { ...audio, conversationId: 5 },
      { ...audio, contentAttributes: { deleted: true } },
    ];
    expect(groupCallHistory(inputs)).toHaveLength(inputs.length);
    expect(groupCallHistory(inputs)[0].callHistory.parts).toEqual({});
  });

  it('keeps a stable parent as each late attachment arrives', () => {
    [[], [audio], [transcript], [audio, transcript]].forEach(parts => {
      const [item] = groupCallHistory([session, ...parts]);
      expect(item.id).toBe(session.id);
      expect(Object.values(item.callHistory.parts)).toEqual(parts);
    });
  });
});

describe('WhatsApp transcript speakers', () => {
  it('matches each turn to the call agent and contact, regardless of who speaks first', () => {
    expect(
      transcriptTurns('[Customer] Hi [Business] Hello\n[customer] Thanks', {
        agent: ' Maya ',
        customer: ' Jo ',
      })
    ).toEqual([
      { role: 'CUSTOMER', name: 'Jo', text: 'Hi' },
      { role: 'AGENT', name: 'Maya', text: 'Hello' },
      { role: 'CUSTOMER', name: 'Jo', text: 'Thanks' },
    ]);
  });

  it('keeps role fallbacks for blank and phone-only names and leaves unmarked text alone', () => {
    expect(
      transcriptTurns('Intro [Business] Hello [Customer] Hi', {
        agent: ' ',
        customer: '+1 (555) 010-1234',
      })
    ).toEqual([
      { text: 'Intro' },
      { role: 'AGENT', name: '', text: 'Hello' },
      { role: 'CUSTOMER', name: '', text: 'Hi' },
    ]);
    expect(transcriptTurns('[Business] Thanks', {})[0].name).toBe('');
    expect(transcriptTurns('', {})).toEqual([]);
  });

  it('does not infer speakers from recovered audio', () => {
    const text = 'Welcome [Customer] Hi';
    expect(transcriptTurns(text, { recovered: true })).toEqual([{ text }]);
  });
});
