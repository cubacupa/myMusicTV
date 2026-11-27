import { QrCode } from '../../common/QrCode';
import { D } from '../../common/Theme';

/** 本地生成并绘制的二维码，白底 + 4 模块静区，手机扫码即可识别 */
@Component
export struct QrCodeView {
  @Prop text: string = '';
  @Prop dimension: number = 180;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);

  private draw(): void {
    if (this.text.length === 0) {
      return;
    }
    let matrix: boolean[][] = [];
    try {
      matrix = QrCode.encode(this.text);
    } catch (e) {
      return;
    }
    const n = matrix.length;
    const quiet = 4;
    const cell = this.dimension / (n + quiet * 2);
    const c = this.ctx;
    c.fillStyle = '#FFFFFF';
    c.fillRect(0, 0, this.dimension, this.dimension);
    c.fillStyle = '#000000';
    for (let r = 0; r < n; r++) {
      for (let col = 0; col < n; col++) {
        if (!matrix[r][col]) {
          continue;
        }
        // 稍微外扩，消除浮点缝隙，保证扫码稳定
        c.fillRect((col + quiet) * cell, (r + quiet) * cell, cell + 0.3, cell + 0.3);
      }
    }
  }

  build() {
    Canvas(this.ctx)
      .width(this.dimension)
      .height(this.dimension)
      .borderRadius(D.radiusSmall)
      .backgroundColor('#FFFFFF')
      .onReady(() => {
        this.draw();
      })
  }
}
