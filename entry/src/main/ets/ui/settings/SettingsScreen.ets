import { common, bundleManager } from '@kit.AbilityKit';
import { C, D, F } from '../../common/Theme';
import { UserScript } from '../../model/Script';
import { ScriptManager, ImportResult } from '../../services/ScriptManager';
import { CatalogScript, SCRIPT_CATALOG } from '../../services/ScriptCatalog';
import { NetEaseAuth } from '../../source/NetEaseAuth';
import { PayFilter } from '../../source/PayFilter';
import { QrCodeView } from '../components/QrCodeView';

/** 音源库一行：已安装的脚本 + 在线库里没装过的条目，合并成一张列表 */
class LibRow {
  key: string = '';
  name: string = '';
  meta: string = '';
  installed: boolean = false;
  active: boolean = false;
  id: string = '';
  url: string = '';
}

/** 设置页：左栏音源库（含已装脚本的激活/删除），右栏导入 */
@Component
export struct SettingsScreen {
  @State rows: LibRow[] = [];
  @State installedCount: number = 0;
  @State urlText: string = '';
  @State message: string = '';
  @State busy: boolean = false;
  @State loggedIn: boolean = false;
  @State nickname: string = '';
  @State vipText: string = '';
  @State qrVisible: boolean = false;
  @State qrContent: string = '';
  @State qrStatus: string = '';
  @State payFilterEnabled: boolean = false;
  @State versionText: string = '';
  private qrKeyValue: string = '';
  private qrTimer: number = -1;
  private ctx: common.UIAbilityContext | null = null;

  aboutToAppear(): void {
    this.ctx = getContext(this) as common.UIAbilityContext;
    this.refresh();
    this.syncAccount();
    PayFilter.init(this.ctx);
    this.payFilterEnabled = PayFilter.enabled;
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      this.versionText = info.versionName.length > 0 ? info.versionName : '1.0.1';
    } catch (e) {
      this.versionText = '1.0.1';
    }
  }

  aboutToDisappear(): void {
    this.stopQr();
  }

  /** 名字主干：去掉括号说明、空格和版本号，用来对齐「库标签」和「脚本 @name」 */
  private static coreName(n: string): string {
    const cut = n.split(/[（(\s]/)[0];
    return cut.replace(/v?\d+(\.\d+)*/gi, '').replace(/[^0-9a-zA-Z\u4e00-\u9fa5]/g, '').toLowerCase();
  }

  /** 库条目与已装脚本是否同一条：优先按来源链接，其次按名字主干 */
  private static match(c: CatalogScript, s: UserScript): boolean {
    if (s.sourceUrl.length > 0 && s.sourceUrl === c.url) {
      return true;
    }
    return SettingsScreen.coreName(s.name) === SettingsScreen.coreName(c.name);
  }

  private refresh(): void {
    if (this.ctx === null) {
      return;
    }
    const data = ScriptManager.list(this.ctx);
    const list: LibRow[] = [];
    // 库里固定的条目就是主列表；装没装只影响右侧按钮和「使用中」标记
    for (const c of SCRIPT_CATALOG) {
      const hit = data.scripts.find((s: UserScript) => SettingsScreen.match(c, s));
      const r = new LibRow();
      r.name = c.name;
      r.url = c.url;
      r.meta = c.desc;
      r.installed = hit !== undefined;
      r.id = hit === undefined ? '' : hit.id;
      r.active = hit !== undefined && hit.id === data.activeId;
      // key 带上安装/激活状态，否则 ForEach 复用旧节点，按钮不会变
      r.key = `c_${c.url}_${r.installed ? 'i' : 'n'}_${r.active ? 'a' : ''}`;
      list.push(r);
    }
    // 通过链接/源码导入、但不在库里的脚本，附在最后，避免导入后无法管理
    for (const s of data.scripts) {
      if (SCRIPT_CATALOG.some((c: CatalogScript) => SettingsScreen.match(c, s))) {
        continue;
      }
      const r = new LibRow();
      r.name = s.name;
      r.id = s.id;
      r.installed = true;
      r.active = s.id === data.activeId;
      r.meta = `${s.version}${s.author.length > 0 ? ' · ' + s.author : ''}`;
      r.key = `u_${s.id}_${r.active ? 'a' : ''}`;
      list.push(r);
    }
    this.rows = list;
    this.installedCount = data.scripts.length;
  }

  private async doInstallUrl(url: string, label: string): Promise<void> {
    if (this.ctx === null || this.busy) {
      return;
    }
    this.busy = true;
    this.message = `正在下载「${label}」…`;
    const res: ImportResult = await ScriptManager.importFromUrl(this.ctx, url);
    this.busy = false;
    this.message = res.ok ? `已激活：${res.name}` : `导入失败：${res.error}`;
    if (res.ok) {
      this.urlText = '';
    }
    this.refresh();
  }

  private doActivate(id: string): void {
    if (this.ctx === null) {
      return;
    }
    const item = this.rows.find((r: LibRow) => r.id === id);
    ScriptManager.activate(this.ctx, id);
    this.refresh();
    this.message = item !== undefined ? `已激活：${item.name}` : '已切换';
  }

  private doRemove(id: string): void {
    if (this.ctx === null) {
      return;
    }
    ScriptManager.remove(this.ctx, id);
    this.refresh();
    this.message = '已删除';
  }

  private syncAccount(): void {
    this.loggedIn = NetEaseAuth.isLoggedIn();
    this.nickname = NetEaseAuth.account.nickname.length > 0 ? NetEaseAuth.account.nickname : '已登录';
    this.vipText = NetEaseAuth.account.vipText.length > 0 ? NetEaseAuth.account.vipText : 'VIP 状态未知';
  }


  private async startLogin(): Promise<void> {
    this.stopQr();
    this.qrVisible = true;
    this.qrContent = '';
    this.qrStatus = '正在获取二维码…';
    let key = '';
    try {
      key = await NetEaseAuth.qrKey();
    } catch (e) {
      key = '';
    }
    if (key.length === 0) {
      this.qrStatus = '获取二维码失败，请检查网络后重试';
      return;
    }
    this.qrKeyValue = key;
    this.qrContent = NetEaseAuth.qrText(key);
    this.qrStatus = '等待扫码';
    this.qrTimer = setInterval(() => {
      this.pollQr();
    }, 2500);
  }

  private async pollQr(): Promise<void> {
    if (this.qrKeyValue.length === 0) {
      return;
    }
    try {
      const r = await NetEaseAuth.qrCheck(this.qrKeyValue);
      if (r.code === 801) {
        this.qrStatus = '等待扫码';
      } else if (r.code === 802) {
        this.qrStatus = '已扫码，请在手机上确认登录';
      } else if (r.code === 803) {
        this.stopQr();
        this.qrVisible = false;
        this.syncAccount();
        this.message = `已登录：${NetEaseAuth.account.nickname}`;
      } else if (r.code === 800) {
        this.stopQr();
        this.qrStatus = '二维码已过期，请取消后重新获取';
      } else if (r.message.length > 0) {
        this.qrStatus = r.message;
      }
    } catch (e) {
      // 单次轮询失败不影响下一轮
    }
  }

  private stopQr(): void {
    if (this.qrTimer >= 0) {
      clearInterval(this.qrTimer);
      this.qrTimer = -1;
    }
    this.qrKeyValue = '';
  }

  private logoutAccount(): void {
    NetEaseAuth.logout();
    this.syncAccount();
    this.message = '已退出网易云登录';
  }

  @Builder
  private accountSection() {
    Column({ space: D.s }) {
      Text('平台账号')
        .fontSize(F.bodyLarge)
        .fontWeight(FontWeight.Medium)
        .fontColor(C.TextPrimary)
        .width('100%')
      if (!this.qrVisible) {
        Row({ space: D.m }) {
          Column({ space: 2 }) {
            Text(this.loggedIn ? `网易云 · ${this.nickname}` : '网易云 · 未登录')
              .fontSize(F.body)
              .fontColor(C.TextPrimary)
            Text(this.loggedIn ? this.vipText : '扫码登录后可显示并播放 VIP 歌曲（需账号本身是黑胶 VIP）')
              .fontSize(F.caption)
              .fontColor(C.TextMuted)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Text(this.loggedIn ? '退出登录' : '扫码登录')
            .fontSize(F.caption)
            .fontColor(this.loggedIn ? C.Danger : C.BgDeep)
            .padding({ left: D.m, right: D.m, top: 8, bottom: 8 })
            .borderRadius(D.radiusSmall)
            .backgroundColor(this.loggedIn ? '#14FFFFFF' : C.BrandPrimary)
            .focusable(true)
            .onClick(() => {
              if (this.loggedIn) {
                this.logoutAccount();
              } else {
                this.startLogin();
              }
            })
        }
        .width('100%')
        .padding(D.m)
        .borderRadius(D.radiusMedium)
        .backgroundColor(C.Card)
        .alignItems(VerticalAlign.Center)
      } else {
        Row({ space: D.l }) {
          if (this.qrContent.length > 0) {
            QrCodeView({ text: this.qrContent, dimension: 180 })
          } else {
            Stack()
              .width(180)
              .height(180)
              .borderRadius(D.radiusSmall)
              .backgroundColor(C.CardElevated)
          }
          Column({ space: D.s }) {
            Text('用手机网易云 App 扫码')
              .fontSize(F.body)
              .fontColor(C.TextPrimary)
            Text(this.qrStatus)
              .fontSize(F.caption)
              .fontColor(C.BrandBright)
            Text('取消')
              .fontSize(F.caption)
              .fontColor(C.TextSecondary)
              .padding({ left: D.m, right: D.m, top: 6, bottom: 6 })
              .borderRadius(D.radiusSmall)
              .backgroundColor('#14FFFFFF')
              .focusable(true)
              .onClick(() => {
                this.stopQr();
                this.qrVisible = false;
              })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .padding(D.m)
        .borderRadius(D.radiusMedium)
        .backgroundColor(C.Card)
        .alignItems(VerticalAlign.Center)
      }

    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private playSection() {
    Column({ space: D.s }) {
      Text('播放设置')
        .fontSize(F.bodyLarge)
        .fontWeight(FontWeight.Medium)
        .fontColor(C.TextPrimary)
        .width('100%')
      Row({ space: D.m }) {
        Column({ space: 2 }) {
          Text('付费过滤')
            .fontSize(F.body)
            .fontColor(C.TextPrimary)
          Text(this.payFilterEnabled
            ? '列表隐藏 VIP / 试听歌曲'
            : '列表显示全部歌曲，播放时再尝试解析')
            .fontSize(F.caption)
            .fontColor(C.TextMuted)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Toggle({ type: ToggleType.Switch, isOn: this.payFilterEnabled })
          .selectedColor(C.BrandPrimary)
          .switchPointColor(C.TextPrimary)
          .onChange((isOn: boolean) => {
            this.payFilterEnabled = isOn;
            if (this.ctx !== null) {
              PayFilter.setEnabled(this.ctx, isOn);
            }
            this.message = isOn ? '已开启付费过滤（重新进入列表生效）' : '已关闭付费过滤';
          })
      }
      .width('100%')
      .padding(D.m)
      .borderRadius(D.radiusMedium)
      .backgroundColor(C.Card)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private libCard(r: LibRow) {
    Row({ space: D.m }) {
      Column({ space: 2 }) {
        Text(r.name)
          .fontSize(F.body)
          .fontWeight(FontWeight.Medium)
          .fontColor(C.TextPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(r.meta)
          .fontSize(F.caption)
          .fontColor(C.TextMuted)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .onClick(() => {
        // 已安装但未激活时，点条目本体即可切回
        if (r.installed && !r.active) {
          this.doActivate(r.id);
        }
      })

      if (r.active) {
        Text('● 使用中')
          .fontSize(10)
          .fontColor(C.BrandBright)
      }

      if (r.installed) {
        Text('删除')
          .fontSize(F.caption)
          .fontColor(C.Danger)
          .padding({ left: D.m, right: D.m, top: 5, bottom: 5 })
          .borderRadius(D.radiusSmall)
          .backgroundColor('#14FFFFFF')
          .focusable(true)
          .onClick(() => {
            this.doRemove(r.id);
          })
      } else {
        Text(this.busy ? '…' : '安装')
          .fontSize(F.caption)
          .fontColor(this.busy ? C.TextMuted : C.BgDeep)
          .padding({ left: D.m, right: D.m, top: 5, bottom: 5 })
          .borderRadius(D.radiusSmall)
          .backgroundColor(this.busy ? C.CardElevated : C.BrandPrimary)
          .focusable(true)
          .onClick(() => {
            this.doInstallUrl(r.url, r.name);
          })
      }
    }
    .width('100%')
    .padding(D.m)
    .borderRadius(D.radiusMedium)
    .backgroundColor(r.active ? C.CardElevated : C.Card)
    .border({ width: r.active ? 1 : 0, color: C.FocusBorder })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column({ space: D.m }) {
      Row({ space: D.xl }) {
        // ── 左：音源库 ──────────────────────────────────
        Column({ space: D.s }) {
          Row({ space: D.s }) {
            Text('音源库')
              .fontSize(F.bodyLarge)
              .fontWeight(FontWeight.Medium)
              .fontColor(C.TextPrimary)
            Text(`已装 ${this.installedCount}`)
              .fontSize(10)
              .fontColor(C.TextMuted)
            Blank()
          }
          .width('100%')

          Text('同一时间只能启用一个音源，点条目可切换')
            .fontSize(10)
            .fontColor(C.TextMuted)
            .width('100%')

          List({ space: D.s }) {
            ForEach(this.rows, (r: LibRow) => {
              ListItem() {
                this.libCard(r)
              }
            }, (r: LibRow) => r.key)
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Auto)
          .cachedCount(8)
        }
        .width('44%')
        .height('100%')
        .alignItems(HorizontalAlign.Start)

        // ── 右：账号 + 导入 ──────────────────────────────
        Column({ space: D.l }) {
          this.accountSection()

          this.playSection()

          Text('自定义音源导入')
            .fontSize(F.bodyLarge)
            .fontWeight(FontWeight.Medium)
            .fontColor(C.TextPrimary)
            .width('100%')

          Column({ space: D.s }) {
            Text('从链接导入')
              .fontSize(F.caption)
              .fontColor(C.TextSecondary)
              .width('100%')
            Row({ space: D.s }) {
              TextInput({ text: this.urlText, placeholder: 'https://…/xxx.js' })
                .layoutWeight(1)
                .height(44)
                .fontSize(F.caption)
                .fontColor(C.TextPrimary)
                .placeholderColor(C.TextMuted)
                .placeholderFont({ size: F.caption })
                .backgroundColor(C.Card)
                .borderRadius(D.radiusMedium)
                .onChange((v: string) => {
                  this.urlText = v;
                })
              Text(this.busy ? '…' : '下载')
                .fontSize(F.caption)
                .fontColor(this.busy || !this.urlText.trim().startsWith('http') ? C.TextMuted : C.BgDeep)
                .padding({ left: D.m, right: D.m, top: 12, bottom: 12 })
                .borderRadius(D.radiusMedium)
                .backgroundColor(this.busy || !this.urlText.trim().startsWith('http') ? C.Card : C.BrandPrimary)
                .focusable(true)
                .onClick(() => {
                  this.doInstallUrl(this.urlText.trim(), this.urlText.trim());
                })
            }
            .width('100%')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          if (this.message.length > 0) {
            Text(this.message)
              .fontSize(F.caption)
              .fontColor(this.message.startsWith('导入失败') ? C.Danger : C.TextSecondary)
              .width('100%')
              .maxLines(2)
              .padding({ left: D.m, right: D.m, top: D.s, bottom: D.s })
              .borderRadius(D.radiusSmall)
              .backgroundColor('#14FFFFFF')
          }
        }
        .layoutWeight(1)
        .height('100%')
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .layoutWeight(1)
      .alignItems(VerticalAlign.Top)

      Row() {
        Blank()
        Text(`v${this.versionText} · 作者 cubacupa（库巴）`)
          .fontSize(10)
          .fontColor(C.TextMuted)
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding({ left: D.xxl, right: D.xxl, bottom: D.l })
    .alignItems(HorizontalAlign.Start)
  }
}
