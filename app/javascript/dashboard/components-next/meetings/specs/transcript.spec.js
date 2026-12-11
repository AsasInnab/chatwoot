import { describe, expect, it } from 'vitest';
import { transcriptBlocks } from '../transcript';

describe('reading meeting transcripts', () => {
  it('retains explicit names, timestamps and multiline turns', () => {
    expect(
      transcriptBlocks(
        '[00:01] Zoë: Welcome.\r\nPlease take a seat.\r\n李明: 好的。'
      )
    ).toEqual([
      { time: '[00:01]', name: 'Zoë', text: 'Welcome.\nPlease take a seat.' },
      { time: '', name: '李明', text: '好的。' },
    ]);
  });
  it('keeps plain paragraphs, URLs and unlabelled timestamps readable', () => {
    expect(
      transcriptBlocks(
        '09:30 came up.\nhttps://example.org\n\nWe agreed to follow up.'
      )
    ).toEqual([
      { time: '', name: '', text: '09:30 came up.\nhttps://example.org' },
      { time: '', name: '', text: 'We agreed to follow up.' },
    ]);
  });
});
