// Only style labels already present in the source. Unlabelled lines remain prose.
const labelledLine =
  /^(?:(\[\d{1,2}:\d{2}(?::\d{2})?\])\s+)?([\p{L}\p{N}][\p{L}\p{M}\p{N} .'’()_-]{0,70}):(?:[ \t]+|$)(.*)$/u;

export function transcriptBlocks(text) {
  const blocks = [];
  let current = null;
  text.split(/\r\n|\n|\r/).forEach(line => {
    if (!line.trim()) {
      current = null;
    } else {
      const label = line.match(labelledLine);
      if (label || !current) {
        current = { time: label?.[1] || '', name: label?.[2] || '', lines: [] };
        blocks.push(current);
      }
      current.lines.push(label ? label[3] : line);
    }
  });
  return blocks.map(({ time, name, lines }) => ({
    time,
    name,
    text: lines.join('\n'),
  }));
}
