# ICAO 900 · OPI 口语练习

面向民航飞行员 / 空管的**离线优先**英语学习应用：900 句跟读练习 + PEPEC OPI 口语面试演练 + AI 考官模拟对话。

> **平台**：Android（`app/` + `build.sh`，侧载 APK）· iOS / iPadOS（`ios/`，自签名 ipa，见 [iOS 版](#ios--ipados-版)）

<p>
  <img src="docs/screenshots/01_home.png" width="200" alt="首页">
  <img src="docs/screenshots/02_opi_card.png" width="200" alt="OPI 卡片">
  <img src="docs/screenshots/03_chat_report.png" width="200" alt="演练报告">
  <img src="docs/screenshots/04_settings.png" width="200" alt="设置">
</p>

## 功能

**900 句练习**
- 按 ICAO 发音规则逐词评分（数字逐位读、连字符、缩写、runners/niner 同化等）
- 3D 翻面卡片：正面语音 + 波形，背面英文 / 中文 / 发音要点
- 已掌握 / 未掌握标记、章节进度记忆、组卷考试（12 题三段式，录音存档 + 人工改判）
- 首页三种分类：按章节 / 按等级 / 按进度（已练习 = 标记过掌握或未掌握，未练习 = 还没标记）
- 分级按中飞院《PEPEC 900 句（整理版）》官方标注；一句同时标 3 级和 4 级时，角标显示 `LEVEL 3-4`，练习按较低级别归组

**OPI 口语面试（PEPEC）**
- 6 大类 / 69 话题 / 352 问，卡片式练习，考官提问语音（女声 / 男声可切换）
- Pass 计数与收藏夹（独立于 900 句进度）
- **模拟对话**：AI 扮演考官，随机抽 3~4 个话题、每个话题**按题库顺序从第 1 题连续出题**（保证 it/they 等指代有上下文），
  话题切换时考官先说「OK, next topic.」（告知语，无需作答，直接进入下一话题），逐题六维评分（发音 / 结构 / 词汇 / 流畅 / 理解 / 应对）
- 结束给出**具体 ICAO 等级**（如 ICAO 3 次工作级、ICAO 4 工作级）、六维雷达图、文字总评与逐题记录

**语音识别（两种通道）**
- 本地 **Qwen3-ASR-0.6B**（llama.cpp 推理，完全离线，首次使用在应用内下载约 1 GB 模型）
- 可选 OpenAI 兼容的云端转写接口作为兜底（Key 只存本机）
- 模拟对话需要一种识别通道 + 一个 OpenAI 兼容对话模型（用于提问与评分）

**外观**
- 夜间模式：**纯黑背景 + 白色文字**，可跟随系统，也可固定浅色 / 夜间；切换时整页颜色渐变过渡
- 系统栏（状态栏 / 导航栏）与页面底色同步换色，夜间不留白边

## 下载安装

**Android**：到 [Releases](../../releases) 下载最新 `ICAO900-OPI.apk`：
- Android 7.0+（minSdk 24），仅 **arm64-v8a**
- 侧载安装，无需 root；本应用不联网也能完成 900 句练习，仅模拟对话 / 云端转写 / 模型下载需要网络

**iOS / iPadOS**：见下节。

## iOS / iPadOS 版

同一套网页前端，iOS 侧用 **WKWebView + 原生 Swift 桥**重写（录音 = AVAudioEngine，识别 = SFSpeechRecognizer，
网络 = URLSession），不经过 App Store，**自签名安装**。

```bash
# 需要 macOS + Xcode 命令行工具；本机没有 Mac 时由 GitHub Actions 的 macOS runner 构建
bash ios/build_ios.sh          # → ios/dist/ICAO900-OPI-ios-<版本>.ipa
```

也可在仓库 **Actions → iOS beta build → Run workflow** 手动触发云端构建，从 Artifacts 下载 ipa。

安装（任选其一，都是用自己的 Apple ID 重签）：

| 工具 | 平台 | 说明 |
|---|---|---|
| **Sideloadly** | Windows / macOS | 拖入 ipa + 自己的 Apple ID，免费账号 7 天一签 |
| **AltStore / SideStore** | Windows / macOS | 配 AltServer，可自动续签 |
| **TrollStore** | 设备 | 支持的系统版本可直接安装 |
| 证书签名工具 | 设备 | 有企业 / 个人证书时使用 |

- 免费 Apple ID：7 天有效期、最多 3 个自签应用；首次启动需允许「麦克风」「语音识别」
- iOS 上**没有**本地 llama 模型（Qwen3-ASR），语音识别用**苹果系统接口**：
  先走设备端识别（`requiresOnDeviceRecognition`，不联网、不用开 Siri），失败自动换系统在线再试一次；
  仍失败时，若开启了「云端语音转写」则用它兜底，否则交卷后人工判分
- 识别统一用 `SFSpeechRecognizer`（en-US）：设备端优先（`requiresOnDeviceRecognition`），失败回落系统在线；
  未使用 iOS 26 的 `SpeechAnalyzer`（见 `PROJECT.md` 11.6 的取舍说明）
- **所有录音只能手动停止**：点麦克风开始，说完再点一次才结束；不设时长上限、不做静音自动停止
  （900 句练习、组卷考试、OPI 练习、模拟对话、设置页「测试识别」三端一致）
- **iPad 全尺寸适配**：`Info.plist` 的 `UIDeviceFamily` 已含 iPad，`@media` 在 720 / 1100 / 1300pt
  三档逐级放宽（章节 3~4 列、内容限宽居中）；iPadOS 26 窗口化后可任意拖拽尺寸
- 其余功能（900 句、OPI 卡片、考官双嗓音 TTS、模拟对话六维评分 + ICAO 等级）与 Android 版一致
- **录音回放由原生播放**（`AVAudioPlayer`）：`WKWebView` 对 `app://` 自定义 scheme 的支持不完整，
  网页 `<audio>` 会把未压缩 wav 判成不可播放；改走 base64 + `data:` 又受「必须处于用户手势内」限制。
  直接原生播放绕开这两层（`PROJECT.md` 14.1）
- **设置页有「诊断日志」开关**（默认关闭）：打开后把桥调用、录音参数、识别结果、回放状态逐条写进
  `Documents/debug/*.log`，关闭时保存，「导出日志」可存到「文件」App。
  只记状态与尺寸，不记录音内容，API Key 只记长度（`PROJECT.md` 14.2）

## 云端大模型功能（默认全部关闭）

会联网调用大模型的功能都有独立开关，**默认关闭**，开启前会明确提示 token / 计费：

| 功能 | 设置位置 | 默认 | 不开时 |
|---|---|---|---|
| 云端语音转写（兜底） | 设置 → 云端语音转写 | 关 | 只用设备/系统识别，识别不到就人工判分 |
| 模拟对话模型（OPI 考官） | 设置 → 模拟对话模型 | 关 | 入口显示「开关是关闭的」，填了 Key 也不会联网 |

API Key 只存在本机 `localStorage`，不上传到任何第三方；费用由你选择的模型服务商收取。

## 从源码构建

无 Gradle，`build.sh` 手写调用 SDK 工具链（aapt2 → javac → d8 → 打包 dex + so → zipalign → apksigner）。

依赖：
- JDK 17（`javac` / `jar` / `java`）
- Android SDK build-tools（`aapt2`、`d8.jar`、`zipalign`、`apksigner.jar`）与 `android.jar`（API 34）
- Python 3（仅打包步骤里合并 dex 与 native 库时用到）

```bash
# 指向你自己的 SDK 缓存目录（需包含 sdk_bt / sdk_jdk / sdk_plat 三个子目录）
export ICAO_SDK_CACHE=/path/to/sdk-cache
bash build.sh
# 产物：dist/ICAO900-OPI.apk
```

> 若没有现成的 `ICAO_SDK_CACHE` 结构，可直接改 `build.sh` 顶部的 `JDK` / `BT` / `PLATFORM` 三行指向本机 SDK 路径。

## 项目结构

```
app/
  assets/            前端（HTML/CSS/JS 单页应用）+ 900 句数据与音频 + OPI 题库与 TTS
  java/com/icao/opi/ MainActivity（WebView 外壳）、TurnController（录音）、
                     LocalAsr（离线识别）、AiClient（云端转写）、ChatClient（对话模型）
  res/               图标与主题
libs/                llama.cpp / ggml / mtmd 的 arm64-v8a 预编译库
ios/                 iOS/iPadOS 壳：main.swift（WKWebView + 原生桥）、Info.plist、图标、build_ios.sh
.github/workflows/   CI：ios.yml 在 macOS runner 上构建 ipa
tools/               PDF 题库解析、中文翻译补全、OPI 组装与 TTS 生成、本地预览与自测
preview/            前端自测页（selftest / opitest / chattest）与截图页，不进 APK
build.sh            构建脚本
```

## 数据与素材说明

- **900 句题库与真人录音**：整理自公开的民航英语学习资料（内容源自 ICAO Doc 9835 附件常用语句），本项目仅做整理与离线打包。
- **OPI 题库**：由 `tools/parse_opi.py` 从网络公开流传的 PEPEC OPI 面试资料整理为结构化 JSON，并补全中文翻译。
- **考官提问语音**：由本项目用 Microsoft edge-tts 自行合成（`en-US-AriaNeural` 女声 / `en-US-GuyNeural` 男声），非任何第三方音频。
- **本地识别模型**：Qwen3-ASR-0.6B（通义千问开源，Apache-2.0），以 llama.cpp 在设备端推理。

## 免责声明

本项目为个人学习交流用途，**非官方、非商业化**，与 ICAO、CAAC 及任何培训机构无关。
题库与音频资料的版权归各自权利人所有，本项目仅为学习目的整理；如有侵权，请联系删除。
考试评级与评分仅为练习参考，不代表任何官方成绩。

## License

[MIT](LICENSE) © 2026 DQ-HollyLee
