# 如意听 · HarmonyOS 智慧屏版（walkman-tv-hm）

把 Android 版 [walkman-tv](https://github.com/SincereXing/walkman-tv) 的界面与交互重写为 ArkTS，
跑在鸿蒙 NEXT 智慧屏 / 华为 MateTV 上的音乐客户端。单页应用：顶部导航 + 常驻底部播放条，
遥控器（指向式光标）和鼠标都能操作。

- 包名：`com.walkman.tv.hm`
- 版本：`1.0.1`
- 仓库：<https://github.com/cubacupa/myMusicTV>
- 设备类型：`tv`
- 技术栈：ArkTS / ArkUI；自定义音源脚本由内嵌 QuickJS（原生模块 `libentry.so`）执行

应用本身不内置任何音频内容，只调用各平台公开接口、以及用户自行导入的第三方音源脚本。

---

## 一、功能

| 模块 | 说明 |
|---|---|
| 推荐 | 整屏主推封面（点击进全屏播放），下方按「已播 / 收藏」统计与推荐歌单/歌曲；四个平台并发拉取，全部超时时给重试入口 |
| 排行榜 | 网易云 / 酷我 / 酷狗 / QQ音乐 四个平台；左侧 30% 榜单名（两列），右侧 70% 歌曲列表，右上显示「共 N 首」；平台按钮在榜单上方、网易云排第一 |
| 歌单 | 平台切换 + 标签行；标签单行显示，溢出时右侧出现 chevron，点开在同宽背板内展开全部标签，选中后自动横向滚到对应位置；封面 8 列（与推荐页同尺寸）；平台行右侧是「最热」等排序 |
| 搜索 | 多平台聚合搜索（网易云 / QQ / 酷狗 / 酷我），结果统一成 Track 模型 |
| 我的 | 我的收藏、播放历史（最近 200 首）、自建歌单 |
| 底部播放条 | 常驻；列表里点歌只在播放条播放，不抢全屏；三个圆形图标按钮 + 全屏按钮 |
| 播放页 | 歌词、收藏、播放列表浮层（直接跳到当前歌曲所在位置）、上一首/下一首、播放模式 |
| 设置 | 音源库、平台账号、播放设置、自定义音源导入 |

### 设置页

- **音源库**：内置 5 条 lx-music 格式的自定义源脚本（小熊猫、轻量音源、非常刃、废材公社、fish-music），点「安装」自动下载并激活；同一时间只有一个脚本处于激活状态。也可在「自定义音源导入」里粘贴脚本 URL。
- **平台账号**：网易云扫码登录。登录后识别黑胶 VIP，VIP 歌曲不再走 30 秒试听。
- **播放设置 → 付费过滤**：默认**关闭**。关闭时列表展示全部歌曲（含 VIP / 试听），播放时再尝试解析地址；开启后按平台付费字段在列表阶段隐藏这些歌。开关状态持久化。
- 右下角显示版本号与作者。

---

## 二、音源与播放取址

播放地址解析顺序（`source/SourceManager.ets`）：

1. 网易云 VIP 歌曲 + 已登录黑胶账号 → 先走登录态直连（避免脚本按匿名身份只给试听片段）
2. 自定义源脚本（`musicUrl`）→ 按音质档位级联降档
3. 内置直连兜底：
   - 网易云：eapi 加密接口
   - 酷我：`convert_url3`（未授权时只返回 DRM 占位音频，会被识别并跳过）
   - 酷狗 / QQ 音乐：按「歌名 + 歌手」到网易云反查，退化为跨源播放

歌词同样先走脚本的 `lyric`，失败再走内置歌词接口。

> 自定义源是第三方脚本，接口随时可能失效；内置目录来自开源汇总库
> [xzh767/lxmusic-source-all](https://github.com/xzh767/lxmusic-source-all)（MIT，经 jsDelivr 拉取）。

---

## 三、构建

仓库不包含本机签名配置（`build-profile.json5` 已被 `.gitignore` 排除）。首次构建前先复制模板：

```bash
cp build-profile.template.json5 build-profile.json5
```

然后在 DevEco Studio 里 `File → Project Structure → Signing Configs` 勾选
**Automatically generate signature**（需登录华为账号）；命令行打包再用下面的命令。

```bash
export DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk
export PATH=/Applications/DevEco-Studio.app/Contents/tools/node/bin:$PATH

cd walkman-tv-hm
/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw \
  --mode module -p product=default -p module=entry@default -p buildMode=debug \
  assembleHap --no-daemon
```

产物：`entry/build/default/outputs/default/entry-default-signed.hap`

用 DevEco Studio 打开工程、选择电视设备后 `Control + R` 也可以，会自动签名并安装启动。

## 四、安装到电视

电视需开启开发者模式与无线调试，电脑和电视在同一网段：

```bash
export PATH=/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains:$PATH
hdc tconn <电视IP>:5555
hdc -t <电视IP>:5555 install -r entry/build/default/outputs/default/entry-default-signed.hap
```

`install -r` 覆盖安装会保留应用数据（登录态、收藏、播放历史、设置），不会启动 App、不切换前台；
需要重启时再执行：

```bash
hdc -t <电视IP>:5555 shell "aa force-stop com.walkman.tv.hm"
hdc -t <电视IP>:5555 shell "aa start -a EntryAbility -b com.walkman.tv.hm"
```

---

## 五、目录结构

```
entry/src/main/ets
├── entryability/EntryAbility.ets
├── pages/Index.ets                 # 单页入口：顶部导航 + 内容区 + 底部播放条
├── ui
│   ├── recommend/RecommendScreen.ets
│   ├── board/BoardScreen.ets
│   ├── songlist/SonglistScreen.ets
│   ├── search/SearchScreen.ets
│   ├── library/LibraryScreen.ets
│   ├── player/PlayerScreen.ets
│   ├── settings/SettingsScreen.ets
│   └── components/                 # PlayBar / TrackRow / MediaCard / Pill / QrCodeView …
├── source                          # 各平台目录与取址
│   ├── BoardCatalog.ets            # 排行榜
│   ├── SonglistCatalog.ets         # 歌单
│   ├── SearchCatalog.ets           # 聚合搜索
│   ├── SourceManager.ets           # 播放地址解析中枢
│   ├── BuiltInResolver.ets         # 内置直连兜底
│   ├── BuiltInLyricResolver.ets
│   ├── NetEaseAuth.ets             # 网易云扫码登录 / 登录态
│   ├── NetEaseEapi.ets / EapiTransport.ets
│   └── PayFilter.ets               # 付费过滤开关与各平台判断
├── services
│   ├── HomeStore.ets               # 推荐页数据
│   ├── LibraryStore.ets            # 收藏 / 历史 / 自建歌单
│   ├── ScriptManager.ets           # 脚本导入、激活、持久化
│   ├── ScriptStore.ets
│   ├── ScriptCatalog.ets           # 内置音源目录
│   └── LxRuntime.ets               # QuickJS 运行时桥接
├── playback                        # Player / 歌词抓取与解析
├── model                           # Track / Catalog / Library / Script
└── common                          # Http / Json / QrCode / Theme

entry/src/main/cpp                  # QuickJS VM（libentry.so）
```

权限：`ohos.permission.INTERNET`、`GET_NETWORK_INFO`、`KEEP_BACKGROUND_RUNNING`；
已通过 `network_config.json` 放行明文 HTTP（部分平台接口仍是 http）。

---

## 六、已知限制

- **QQ 音乐扫码登录不可行**：第三方应用拿不到 `qm_keyst`，客户端桥接也不可用，相关入口已移除。QQ 音乐 VIP 歌曲在过滤关闭时可见，但能否播放取决于音源脚本。
- **咪咕未接入**：搜索接口需要手机号绑定的登录态，搜到的歌基本放不出来。
- **付费过滤默认关闭**：列表可能出现「能看到但放不出来」的歌；网易云未登录时 VIP 歌只有 30 秒试听，会有提示。
- **自定义源单激活**，且第三方脚本随时可能失效；脚本失败才走内置直连。
- 酷我 / 酷狗 / QQ 的直连多为跨源到网易云反查，音质与可用性有限。
- 推荐 / 排行榜依赖各平台公开接口，平台改版或限流时可能整体超时，可稍后重试。

---

## 七、协议与署名

- Android 原版：[SincereXing/walkman-tv](https://github.com/SincereXing/walkman-tv)，**Apache License 2.0**。
- 本工程是把原版界面与交互重写为鸿蒙 ArkTS 的独立实现，遵循 Apache-2.0：
  保留原项目版权与署名、附带许可证副本，并在此说明本工程为修改/重写版本。
- 内置音源目录来自 [xzh767/lxmusic-source-all](https://github.com/xzh767/lxmusic-source-all)（MIT）；
  各音源脚本版权归其作者所有，本工程只负责下载与执行。

> 本项目仅供学习与技术交流，不内置任何音频内容。请遵守各音乐平台的服务条款，
> 仅接入你拥有合法授权的内容。

作者：cubacupa（库巴）
