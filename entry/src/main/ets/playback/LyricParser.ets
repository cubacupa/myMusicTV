/**
 * 歌词解析，对应原项目 playback/LyricParser.kt。
 * 标准 LRC：time 单位为秒，-1 表示无时间轴的纯文本行。
 */

export class LyricLine {
  id: number = 0;
  time: number = -1;
  text: string = '';
  translation: string | null = null;

  constructor(id: number, time: number, text: string, translation: string | null = null) {
    this.id = id;
    this.time = time;
    this.text = text;
    this.translation = translation;
  }
}

const TIME_TAG: RegExp = new RegExp('\\[(\\d{1,2}):(\\d{1,2})(?:[.:](\\d{1,3}))?\\]', 'g');

class ParsedLine {
  time: number = 0;
  text: string = '';
}

export class LyricParser {
  static parse(raw: string, translation: string | null = null): LyricLine[] {
    const main = LyricParser.parseLines(raw);
    const trans = translation !== null ? LyricParser.parseLines(translation) : [];
    const transMap: Map<number, string> = new Map<number, string>();
    for (const t of trans) {
      transMap.set(Math.floor(t.time * 100), t.text);
    }
    const lines: LyricLine[] = [];
    let nextId = 0;
    for (const l of main) {
      const key = Math.floor(l.time * 100);
      const tr = transMap.get(key);
      lines.push(new LyricLine(nextId, l.time, l.text, tr === undefined ? null : tr));
      nextId++;
    }
    if (lines.length === 0) {
      const normalised = raw.split('\r\n').join('\n').split('\r').join('\n');
      for (const line of normalised.split('\n')) {
        const trimmed = line.trim();
        if (trimmed.length > 0) {
          lines.push(new LyricLine(nextId, -1, trimmed));
          nextId++;
        }
      }
    }
    return lines;
  }

  private static parseLines(raw: string): ParsedLine[] {
    const out: ParsedLine[] = [];
    const normalised = raw.split('\r\n').join('\n').split('\r').join('\n');
    for (const rawLine of normalised.split('\n')) {
      if (rawLine.trim().length === 0) {
        continue;
      }
      TIME_TAG.lastIndex = 0;
      const matches: RegExpExecArray[] = [];
      let m = TIME_TAG.exec(rawLine);
      while (m !== null) {
        matches.push(m);
        m = TIME_TAG.exec(rawLine);
      }
      if (matches.length === 0) {
        continue;
      }
      const last = matches[matches.length - 1];
      const text = rawLine.substring(last.index + last[0].length).trim();
      for (const mm of matches) {
        const mins = Number(mm[1]);
        const secs = Number(mm[2]);
        let msStr = mm[3] === undefined ? '0' : mm[3];
        if (msStr.length === 0) {
          msStr = '0';
        }
        if (msStr.length === 2) {
          msStr = `${msStr}0`;
        }
        const ms = Number(msStr);
        const p = new ParsedLine();
        p.time = (Number.isNaN(mins) ? 0 : mins) * 60 + (Number.isNaN(secs) ? 0 : secs)
          + (Number.isNaN(ms) ? 0 : ms / 1000);
        p.text = text;
        out.push(p);
      }
    }
    out.sort((a: ParsedLine, b: ParsedLine) => a.time - b.time);
    return out;
  }

  /** 当前时间点对应的歌词行下标，二分查找，无匹配返回 -1 */
  static activeIndex(time: number, lines: LyricLine[]): number {
    if (lines.length === 0) {
      return -1;
    }
    let lo = 0;
    let hi = lines.length - 1;
    let ans = -1;
    while (lo <= hi) {
      const mid = Math.floor((lo + hi) / 2);
      if (lines[mid].time <= time) {
        ans = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return ans;
  }
}
