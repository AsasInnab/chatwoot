import { describe, expect, it } from 'vitest';
import { groupCallHistory } from '../callHistory';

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
