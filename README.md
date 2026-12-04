# 如意听 · HarmonyOS 智慧屏音乐播放器

面向鸿蒙 NEXT 智慧屏 / 华为 MateTV 的音乐客户端，界面与交互参考 Android 开源项目
[SincereXing/walkman-tv](https://github.com/SincereXing/walkman-tv)，使用 ArkTS / ArkUI 重写。
单页应用，支持灵犀遥控（指向光标点击）与鼠标操作。

- 包名：`com.mymusictv.hm`
- 版本：`1.0.1`
- 仓库：<https://github.com/cubacupa/myMusicTV>
- 设备类型：`tv`

应用本身不内置任何音频内容，只调用各平台公开接口；第三方音源脚本由用户自行导入。

## 功能

### 内容浏览

- **推荐**：整屏主推封面，下方聚合「已播 / 收藏」统计、推荐歌单与推荐歌曲；四个平台并发拉取，失败可重试。
- **排行榜**：网易云 / 酷我 / 酷狗 / QQ 音乐四个平台，切换榜单查看歌曲。
- **MV**：聚合各平台热门榜单中带 MV 的歌曲，单独成列；点卡片直接全屏播放视频，无需先找哪首歌有 MV。
- **歌单**：平台与分类标签切换，支持「最热」等排序。
- **搜索**：多平台聚合搜索，结果统一展示。
- **我的**：收藏、播放历史、自建歌单。

### 播放

- 常驻底部播放条：列表点歌只在播放条播放，不打断当前浏览；点播放条进入全屏播放页。
- 全屏播放页：歌词、收藏、播放列表、上一首 / 下一首、播放模式。
- **MV 播放**：全屏视频层，点画面或按 OK 呼出控制条，包含进度、播放 / 暂停、快退 / 快进 10 秒、退出 MV；8 秒无操作自动收起。
- **音质**：网易云扫码登录后按账号权限取址，支持到无损 / Hi-Res；会员过期或版权受限时自动降到可用的最高档，并在播放页提示。
- 付费过滤：默认关闭；开启后在列表阶段隐藏 VIP / 试听歌曲。

### 设置

- 网易云扫码登录，显示会员状态。
- 自定义音源脚本：从链接导入、激活、删除；同一时间只有一个脚本生效。
- 播放设置、版本信息。

## 音源脚本说明

应用**不内置任何音源脚本**，只提供「从链接导入」入口。lx-music 格式脚本为第三方作品，
版权归各自作者所有；是否可用、是否合规取决于脚本来源与各平台条款，请自行确认后再导入。
部分脚本可能附带额外使用条款（如禁止商用、仅限技术学习、数据保留期限等），请以脚本自带声明为准。

如需寻找脚本，可在 GitHub 等开源社区搜索「lx-music 音源」相关汇总项目。
脚本随时可能失效，失败时会自动回退到内置直连。

播放地址解析顺序：

1. 网易云 VIP 歌曲 + 有效黑胶账号：优先走登录态直连；
2. 已激活的自定义脚本；
3. 内置直连兜底（网易云 eapi；酷我直连；酷狗 / QQ 按歌名歌手到网易云反查）。

## 构建

仓库不包含本机签名配置（`build-profile.json5` 已被 `.gitignore` 排除）。首次构建前先复制模板：

```bash
cp build-profile.template.json5 build-profile.json5
```

然后在 DevEco Studio 里 `File → Project Structure → Signing Configs` 勾选
**Automatically generate signature**（需登录华为账号）。

命令行构建：

```bash
export DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk
export PATH=/Applications/DevEco-Studio.app/Contents/tools/node/bin:$PATH

/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw \
  --mode module -p product=default -p module=entry@default -p buildMode=debug \
  assembleHap --no-daemon
```

产物：`entry/build/default/outputs/default/entry-default-signed.hap`

## 安装到电视

电视需开启开发者模式与无线调试，电脑和电视在同一网段：

```bash
export PATH=/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains:$PATH
hdc tconn <电视IP>:5555
hdc -t <电视IP>:5555 install -r entry/build/default/outputs/default/entry-default-signed.hap
```

`install -r` 覆盖安装会保留应用数据（登录态、收藏、播放历史、设置），不会启动 App。
需要重启时：

```bash
hdc -t <电视IP>:5555 shell "aa force-stop com.mymusictv.hm"
hdc -t <电视IP>:5555 shell "aa start -a EntryAbility -b com.mymusictv.hm"
```

## 已知限制

- **QQ 音乐扫码登录不可行**：第三方应用拿不到 `qm_keyst`，相关入口已移除。QQ 音乐 VIP 歌曲能否播放取决于音源脚本。
- **咪咕未接入**：搜索接口依赖手机号绑定的登录态，接入价值低。
- **网易云会员**：黑胶 VIP 过期后，VIP 歌曲只能取到标准音质；免费歌曲仍可取到 320k。
- **第三方脚本**：可能随时失效，且不在本仓库分发范围内。
- 酷我 / 酷狗 / QQ 的直连多为跨源到网易云反查，音质与可用性有限。
- 推荐 / 排行榜依赖各平台公开接口，平台改版或限流时可能超时，可稍后重试。

## 协议与署名

- 界面与交互参考 [SincereXing/walkman-tv](https://github.com/SincereXing/walkman-tv)（Apache License 2.0）。
  本工程是独立的 ArkTS 重写实现，保留原项目署名与许可证，非官方移植。
- 本工程不内置音频内容与第三方音源脚本；用户导入的脚本版权归其作者所有。
- 本项目仅供学习与技术交流。请遵守各音乐平台的服务条款，仅接入你拥有合法授权的内容。

作者：cubacupa（库巴）
