import { buffer } from '@kit.ArkTS';

/**
 * 本地二维码生成（byte mode，纠错级 M，版本 1-6，掩码 0）。
 * 只服务于登录二维码这种几十字节的短链接，超长按内容过长抛错。
 * 返回 moduleCount × moduleCount 的矩阵，true = 深色。
 */

class VersionSpec {
  totalData: number = 0;
  ecPerBlock: number = 0;
  g1Blocks: number = 0;
  g1Data: number = 0;
  g2Blocks: number = 0;
  g2Data: number = 0;
  align: number[] = [];
}

class QrTables {
  static specs(): VersionSpec[] {
    const out: VersionSpec[] = [];
    const mk = (totalData: number, ec: number, g1b: number, g1d: number, g2b: number, g2d: number,
      align: number[]): VersionSpec => {
      const s = new VersionSpec();
      s.totalData = totalData;
      s.ecPerBlock = ec;
      s.g1Blocks = g1b;
      s.g1Data = g1d;
      s.g2Blocks = g2b;
      s.g2Data = g2d;
      s.align = align;
      return s;
    };
    out.push(mk(16, 10, 1, 16, 0, 0, []));
    out.push(mk(28, 16, 1, 28, 0, 0, [6, 18]));
    out.push(mk(44, 26, 1, 44, 0, 0, [6, 22]));
    out.push(mk(64, 18, 2, 32, 0, 0, [6, 26]));
    out.push(mk(86, 24, 2, 43, 0, 0, [6, 30]));
    out.push(mk(108, 16, 4, 27, 0, 0, [6, 34]));
    return out;
  }
}

const SPECS: VersionSpec[] = QrTables.specs();

class Gf {
  private static exp: number[] = [];  private static log: number[] = [];

  static init(): void {
    if (Gf.exp.length > 0) {
      return;
    }
    let x = 1;
    for (let i = 0; i < 255; i++) {
      Gf.exp[i] = x;
      Gf.log[x] = i;
      x <<= 1;
      if ((x & 0x100) !== 0) {
        x ^= 0x11D;
      }
    }
    for (let i = 255; i < 512; i++) {
      Gf.exp[i] = Gf.exp[i - 255];
    }
  }

  static mul(a: number, b: number): number {
    if (a === 0 || b === 0) {
      return 0;
    }
    return Gf.exp[Gf.log[a] + Gf.log[b]];
  }

  static expOf(i: number): number {
    return Gf.exp[i];
  }
}

export class QrCode {
  /** 编码文本，返回矩阵（不含静区） */
  static encode(text: string): boolean[][] {
    Gf.init();
    const bytes = new Uint8Array(buffer.from(text, 'utf8').buffer);
    const version = QrCode.pickVersion(bytes.length);
    const spec = SPECS[version - 1];
    const data = QrCode.buildData(bytes, spec);
    const all = QrCode.addEcAndInterleave(data, spec);
    return QrCode.buildMatrix(all, version, spec);
  }

  private static pickVersion(len: number): number {
    for (let v = 1; v <= SPECS.length; v++) {
      if (4 + 8 + len * 8 <= SPECS[v - 1].totalData * 8) {
        return v;
      }
    }
    throw new Error('二维码内容过长');
  }

  private static buildData(bytes: Uint8Array, spec: VersionSpec): number[] {
    const bits: number[] = [];
    const push = (val: number, len: number): void => {
      for (let i = len - 1; i >= 0; i--) {
        bits.push((val >> i) & 1);
      }
    };
    push(4, 4); // byte mode
    push(bytes.length, 8);
    for (let i = 0; i < bytes.length; i++) {
      push(bytes[i], 8);
    }
    const capacity = spec.totalData * 8;
    const terminator = Math.min(4, capacity - bits.length);
    push(0, terminator);
    while (bits.length % 8 !== 0) {
      bits.push(0);
    }
    const out: number[] = [];
    for (let i = 0; i < bits.length; i += 8) {
      let b = 0;
      for (let j = 0; j < 8; j++) {
        b = (b << 1) | bits[i + j];
      }
      out.push(b);
    }
    const pads = [0xEC, 0x11];
    let p = 0;
    while (out.length < spec.totalData) {
      out.push(pads[p % 2]);
      p++;
    }
    return out;
  }

  private static rsGenerator(degree: number): number[] {
    let poly: number[] = [1];
    for (let i = 0; i < degree; i++) {
      const next: number[] = new Array<number>(poly.length + 1).fill(0);
      for (let j = 0; j < poly.length; j++) {
        next[j] ^= poly[j];
        next[j + 1] ^= Gf.mul(poly[j], Gf.expOf(i));
      }
      poly = next;
    }
    return poly;
  }

  private static rsEncode(data: number[], degree: number): number[] {
    const gen = QrCode.rsGenerator(degree);
    const res: number[] = new Array<number>(degree).fill(0);
    for (const d of data) {
      const factor = d ^ (res.shift() as number);
      res.push(0);
      if (factor === 0) {
        continue;
      }
      for (let i = 0; i < degree; i++) {
        res[i] ^= Gf.mul(gen[i + 1], factor);
      }
    }
    return res;
  }

  private static addEcAndInterleave(data: number[], spec: VersionSpec): number[] {
    const blocks: number[][] = [];
    const ecs: number[][] = [];
    let offset = 0;
    const totalBlocks = spec.g1Blocks + spec.g2Blocks;
    for (let b = 0; b < totalBlocks; b++) {
      const len = b < spec.g1Blocks ? spec.g1Data : spec.g2Data;
      const chunk = data.slice(offset, offset + len);
      offset += len;
      blocks.push(chunk);
      ecs.push(QrCode.rsEncode(chunk, spec.ecPerBlock));
    }
    const out: number[] = [];
    const maxLen = Math.max(spec.g1Data, spec.g2Data);
    for (let i = 0; i < maxLen; i++) {
      for (const chunk of blocks) {
        if (i < chunk.length) {
          out.push(chunk[i]);
        }
      }
    }
    for (let i = 0; i < spec.ecPerBlock; i++) {
      for (const ec of ecs) {
        out.push(ec[i]);
      }
    }
    return out;
  }

  private static buildMatrix(data: number[], version: number, spec: VersionSpec): boolean[][] {
    const size = 17 + version * 4;
    // -1 = 未定，0 = 浅，1 = 深
    const m: number[][] = [];
    for (let r = 0; r < size; r++) {
      m.push(new Array<number>(size).fill(-1));
    }
    QrCode.finder(m, 0, 0);
    QrCode.finder(m, 0, size - 7);
    QrCode.finder(m, size - 7, 0);
    for (let i = 8; i < size - 8; i++) {
      if (m[6][i] === -1) {
        m[6][i] = i % 2 === 0 ? 1 : 0;
      }
      if (m[i][6] === -1) {
        m[i][6] = i % 2 === 0 ? 1 : 0;
      }
    }
    for (const r of spec.align) {
      for (const c of spec.align) {
        if (m[r][c] !== -1) {
          continue;
        }
        for (let dr = -2; dr <= 2; dr++) {
          for (let dc = -2; dc <= 2; dc++) {
            const dark = Math.max(Math.abs(dr), Math.abs(dc)) !== 1;
            m[r + dr][c + dc] = dark ? 1 : 0;
          }
        }
      }
    }
    QrCode.format(m, 0);
    QrCode.placeData(m, data);
    const out: boolean[][] = [];
    for (let r = 0; r < size; r++) {
      const row: boolean[] = [];
      for (let c = 0; c < size; c++) {
        row.push(m[r][c] === 1);
      }
      out.push(row);
    }
    return out;
  }

  private static finder(m: number[][], row: number, col: number): void {
    const size = m.length;
    for (let r = -1; r <= 7; r++) {
      if (row + r < 0 || row + r >= size) {
        continue;
      }
      for (let c = -1; c <= 7; c++) {
        if (col + c < 0 || col + c >= size) {
          continue;
        }
        const dark = (r >= 0 && r <= 6 && (c === 0 || c === 6))
          || (c >= 0 && c <= 6 && (r === 0 || r === 6))
          || (r >= 2 && r <= 4 && c >= 2 && c <= 4);
        m[row + r][col + c] = dark ? 1 : 0;
      }
    }
  }

  /** 纠错级 M(00) + 掩码 0 的格式信息 */
  private static format(m: number[][], mask: number): void {
    const data = mask; // M = 00，故 (ec << 3) | mask 即 mask
    let rem = data;
    for (let i = 0; i < 10; i++) {
      rem = (rem << 1) ^ (((rem >> 9) & 1) === 1 ? 0x537 : 0);
    }
    const bits = ((data << 10) | rem) ^ 0x5412;
    const size = m.length;
    for (let i = 0; i < 15; i++) {
      const dark = ((bits >> i) & 1) === 1 ? 1 : 0;
      if (i < 6) {
        m[i][8] = dark;
      } else if (i < 8) {
        m[i + 1][8] = dark;
      } else {
        m[size - 15 + i][8] = dark;
      }
      if (i < 8) {
        m[8][size - i - 1] = dark;
      } else if (i < 9) {
        m[8][15 - i] = dark;
      } else {
        m[8][15 - i - 1] = dark;
      }
    }
    m[size - 8][8] = 1; // 固定暗点
  }

  private static placeData(m: number[][], data: number[]): void {
    const size = m.length;
    let inc = -1;
    let row = size - 1;
    let bitIndex = 7;
    let byteIndex = 0;
    for (let col = size - 1; col > 0; col -= 2) {
      if (col === 6) {
        col--;
      }
      while (true) {
        for (let c = 0; c < 2; c++) {
          if (m[row][col - c] !== -1) {
            continue;
          }
          let dark = false;
          if (byteIndex < data.length) {
            dark = ((data[byteIndex] >> bitIndex) & 1) === 1;
          }
          // 掩码 0：(r + c) % 2 == 0 取反
          if ((row + col - c) % 2 === 0) {
            dark = !dark;
          }
          m[row][col - c] = dark ? 1 : 0;
          bitIndex--;
          if (bitIndex === -1) {
            byteIndex++;
            bitIndex = 7;
          }
        }
        row += inc;
        if (row < 0 || row >= size) {
          row -= inc;
          inc = -inc;
          break;
        }
      }
    }
  }
}
