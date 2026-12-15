# ICAO 900 · OPI 口语练习

- 仓库：<https://github.com/DQ-HollyLee/icao900-opi>（公开，MIT）
- Release v1.0.0：<https://github.com/DQ-HollyLee/icao900-opi/releases/tag/v1.0.0>

在 900 句学习器基础上加 **OPI（PEPEC 口试面试）** 模块的测试版，与发行版 `com.icao.n900`
包名不同（`com.icao.opi`），可同机共存。

- 900 句部分：沿用 ASR 测试版（离线 Qwen3-ASR + 可选 AI 转写 + 组卷考试）
- **OPI 练习**：按 6 大类 / 69 话题的卡片练习（问题语音 / 文本 / 示例答案 / 翻译），
  录音回放，只有 **Pass**（计数）与 **收藏** 两个键，没有"已掌握/未掌握"
- **OPI 收藏夹**：按话题分类，入口在首页"已掌握 / 未掌握"下方，用分割区与 900 句隔开
- **模拟对话**：入口在「组卷」板块（属于口试考试），LLM 扮演考官，抽 3~4 个话题、≤15 问，
  逐题六维打分（2~5，语法不深究、其余照常），结束后给答题记录、文字总评与雷达图；录音只保留最近 5 次演练

---

## 1. 目录结构

```
icao900-opi-beta/
├─ app/
│  ├─ AndroidManifest.xml          com.icao.opi · 1.1.2 (11)
│  ├─ java/com/icao/opi/
│  │  ├─ MainActivity.java         WebView 外壳 + 虚拟域名资源分发 + 权限
│  │  ├─ TurnController.java       录音(AudioRecord→WAV，RMS 归一) + exam/opic 录音清理
│  │  ├─ LocalAsr.java             Qwen3-ASR 离线识别（模型下载 / 转写）
│  │  ├─ AiClient.java             OpenAI 兼容 /audio/transcriptions（可选）
│  │  └─ ChatClient.java           新增：OpenAI 兼容 /chat/completions（模拟对话）
│  ├─ res/                         图标、主题、字符串（应用名 ICAO900 OPI 测试）
│  └─ assets/
│     ├─ index.html                http 预览时额外加载 mock-bridge.js
│     ├─ css/app.css               900 句样式 + OPI/对话/雷达图样式
│     ├─ js/aviation.js            航空发音规则 + 评分引擎（900 句用）
│     ├─ js/app.js                 界面 / 状态 / 考试 / OPI 模块（单文件 IIFE）
│     ├─ data.json                 900 句
│     ├─ audio/0001.mp3 … 0900.mp3
│     ├─ opi.json                  OPI 题库（6 大类 / 69 话题 / 352 问）
│     └─ opi/611-01.mp3 …          352 条考官提问 TTS
├─ tools/
│  ├─ parse_opi.py                 PDF → opi_raw.md → 问答对（清洗音标/断行/中文注释）
│  ├─ opi_zh.py                    补齐缺失中文翻译
│  ├─ build_opi.py                 组装 opi.json + edge-tts 生成提问语音
│  └─ preview.py                   本地预览 / 截图（覆盖式同步 assets 与 preview）
├─ preview/                        只用于本地预览与自测，不进 APK
│  ├─ selftest.html                900 句回归（75 项）
│  ├─ opitest.html                 OPI 模块（41 项）
│  ├─ chattest.html                模拟对话全链路（25 项，配 mock-bridge.js）
│  ├─ mock-bridge.js               预览用假原生桥（http 才加载）
│  └─ shotview.html                按视图截图
├─ libs/lib/arm64-v8a/             13 个 native 库（llama.cpp / ggml / mtmd）
├─ dist/ICAO900-OPI.apk            217MB，debug 签名
└─ build.sh                        aapt2 → javac → d8 → 打包 dex+so → zipalign → apksigner
```

## 2. OPI 数据

来源：`2_opi最终打印口试版本—小郗运动了吗.pdf`，`tools/parse_opi.py` 解析。

| 字段 | 含义 |
|---|---|
| `groups[]` | 6 个大类：飞机与飞机系统 / 飞行环境 / 飞行程序 / 飞行相关人员 / 常用缩略词 / 其他话题 |
| `topics[]` | 69 个话题，`{id:"6.1.1", name:"飞机机型", group:"6.1", items[]}` |
| `items[]` | `{n:"611-01", q:"英文问题", cn:"中文翻译", a:"示例答案", au:"opi/611-01.mp3"}` |
| `count` | 352 |

解析时踩过的坑：PDF 里音标 `/.../`、中文注释、跨行断句混在问句里；问号断句不能跨句号；
连续追问要合并。现在 352 张卡片的 `q / cn / a / au` 四项都齐全（`opitest.html` 有断言）。

## 3. OPI 模块实现

### 3.1 首页入口

`renderHome()` 在"重点复习（已掌握 / 未掌握）"之后插入：

```
── OPI 口语部分 ──（中性细线分割，不另起配色）
OPI 口语练习
[OPI 话题目录]  [OPI 收藏夹]      ← 与上面的章节卡完全同款
```

两张卡**直接复用 `.ch-card` 结构**：蓝色小号编号（TOPICS / FAVORITES）、
右上角环形进度里放数字、深色名称、底部信息行。早期版本给 OPI 单独做了紫色
`OPI`/`★` 圆环 + 长英文编号，结果文案换行压到圆环上、卡片整体变灰，
与 900 句观感割裂——已改回同款样式。分割线也从中性色，不再用紫色胶囊。

**模拟对话入口在「组卷」页**（`renderExam`），用与等级卡同族的 `.lv-card` 白卡呈现，
因为它属于口试考试，不该跟首页的练习目录放一起。

### 3.2 话题目录 / 卡片

- 目录按 `groups` 分节，每节下是话题双列卡片（题数、Pass 数、收藏星标）
- 卡片复用 900 句的 `.flip` 3D 翻面与录音控件：
  - 正面：问题语音（`opi/xxx.mp3`）+ 波形
  - 背面：问题文本、中文翻译、示例答案（绿色块）、重听小喇叭
  - 下方：录音 + 回放（**「重听问题」键已移除**——卡片正面有播放提问、背面有小喇叭，
    二者已能重听 TTS，不再重复）；`Pass`（累计次数，存 `opi900.pass`）、`收藏`（存 `opi900.fav`）
- 录音走 `S.ctx='opi'`，复用 `startTurn/stopTurn/finalizeTurn`；练习不评分、不做识别
- **所有录音仅手动停止**：点麦克风开始、说完再点一次才结束；无时长上限、无静音自动停
  （900 句练习、考试、OPI 练习、模拟对话、设置页测试识别一致，见第 15 节）
- **注意**：`playAudio()` 必须取 `ctxItem()` 而不是 `curItem()`。后者只查 `S.deck`（900 句），
  OPI 卡片下为 null，表现为"点了播放没声音"。已修，自测里直接 spy `Audio` 构造参数断言 URL 以 `opi/` 开头。

### 3.2.1 考官 TTS 语音
- 题库 352 问的提问语音用 edge-tts 预生成：`app/assets/opi/{n}.mp3`（女声 en-US-AriaNeural，语速 `+0%` 原速——用户确认 1.0 播放下原速刚好，不放慢）；
  另生成 `app/assets/opi_m/{n}.mp3`（男声 en-US-GuyNeural，同样原速）。
- 设置页新增「OPI 考官语音」选项（女声/男声），存 `S.settings.opiVoice`；播放时 `opiAu()` 把 `opi/` 切换为 `opi_m/`（只影响 OPI 音频，900 句的 `audio/` 不动）。
- 模拟对话里考官读题也走同一条音频（受 voice 设置影响）。生成脚本：`tools/gen_opi_tts.py`（女声沿用现有 `opi/` 不重生成、男声始终重新生成到 `opi_m/`）。
- 注：早期曾把女声用 `-15%` 慢速生成到 `opi_f/`，用户反馈 1.0 播放下原速刚好后废弃，`opi_f/` 已删除。

### 3.3 收藏夹

- 入口在首页 OPI 区第二张卡；列表按 **话题** 分类（不按时间、不混 900 句）
- 每个话题显示收藏数量，点进去的卡片序列只含已收藏的那几张
- 收藏状态与 900 句的"已掌握/未掌握"完全独立（不同 localStorage 键）

### 3.4 模拟对话

**抽题（本地完成，不交给模型）**：打乱 69 个话题取 3~4 个，每个话题**按题库原顺序从第 1 题起连续取 `per` 题**
（不再打乱话题内题目：题库后段常见 `it / they / those` 指代前文，乱序会出现「When should flight crew check it?」
这类无上下文的题），均分并截断到 ≤15 问。模型只负责提问措辞与评分。

**话题切换**：从上一话题最后一题进入下一话题第一题时，考官插入一句「OK, next topic.」（附中文小字
「切换到下一话题 · 无需作答」，音频 `opi/next_topic.mp3` / `opi_m/next_topic.mp3`，跟随考官嗓音），
不占题目、不需要回答；自动播放模式下先播这句再播新话题第一题。

**流程**：

```
开始演练 → 考官展示第 1 问（文字 + TTS 小喇叭）→ 用户点麦克风开始
        → 用户说完**再点一次麦克风**才结束（不会自动停）
        → 转写（本地 Qwen3-ASR 优先，其次 AI 转写）
        → ChatClient 请求六维评分（JSON，语法宽松、其余标准）→ 气泡展示六维分数 + 一句简评
        → 下一问；换话题时先说「OK, next topic.」告知语（无需作答）→ 直接进入新话题第一题
        → …… 全部答完 → 请求总评 → 报告页
```

**录音手动结束**：口试回答里长考、停顿、重复组织语言都很正常，自动收会把回答腰斩；
现在三端所有录音都只能手动停止（无时长上限、无静音自动停），第一次点开始、第二次点才
`stopTurn()` 触发转写评分（见第 15 节）。

**评分口径（用户定调：语法不深究，其余照常）**：
- 只有 **结构 struct（语法/句型/时态）** 宽松——提示词写明"只要句子能达意、不影响理解就给 4 分，
  只有结构混乱到难以理解才降至 3"；前端兜底在此维度强制 ≥4（回答 ≥5 词且 `comp>=3` 时）。
- **发音 / 词汇 / 流畅 / 理解 / 应对** 五维恢复标准 ICAO 评分、有区分度：
  一般 3、较好 4、明显优秀才 5、答非所问或无法完成交际给 2。前端不做任何强制抬升。
- `comment` 仍是 30 字内一句简评。

**确定性校正**（防模型不听话，仅作用于结构）：解析完分数后，若回答 ≥5 词且模型给的 `comp >= 3`，
把 `struct` 抬到至少 4；其他维度完全保留模型评分。模型判"答非所问/几乎没说"时尊重低分。

**总评提示词**（`CHAT_FINAL_SYS`）：给每问的回答与分数，要求 150~250 字专业、直接、具体的中文总评：
ICAO 等级判断、六维优缺点、两三条最值得练的建议；注明语法维度不作主要短板、不因小错过度苛责。

**报告页**：六维平均分 + 纯 SVG 雷达图（`radarSvg`，2~5 分四层刻度，含各维度数值标签）
+ 总评 + 逐题答题记录（问题 / 翻译 / 我的回答 / 六维网格）。
**评级显示（用户要求：结束不能只给合格/不合格）**：报告页头部与历史列表每条都按均分映射并显示**具体 ICAO 等级**
（`chatIcaoText`/`chatIcaoLevel`，取整，等级名用民航局译法：3.6→ICAO 3 次工作级、4.2→ICAO 4 工作级、4.5+→ICAO 5 扩展级），
不再用模糊的"优秀/良好/合格"。

**保留策略**：

- 录音命名 `opic_{会话id}_{题号}.wav`，只保留最近 5 次演练
  （`TurnController.pruneChatAudio(最近5个id)`，交卷时调用）
- 历史记录存 `opi900.chats`（最多 20 条），超出 5 次的录音按钮自动隐藏；
  总评与雷达图始终保留，可随时回看

**依赖**：设置页「模拟对话模型」三项（接口地址 / 模型 / API Key，任意 OpenAI 兼容服务），
以及一种语音识别（本地模型或 AI 转写）。两项齐了「开始演练」才可点。
设置里的「AI 语音转写（识别兜底）」开关（原误称"AI 识别评分"）只是把语音转成文字交给考官判分的**兜底通道**，
不是考试评分接口——发行版删掉的线上评分与此无关，本开关不参与任何评分计算。

## 4. 与发行版的差异

| 功能 | 发行版 2.0.0 | 本应用 1.1.2 |
|---|---|---|
| 900 句练习 / 考试 / 记录 | ✅ | ✅ |
| 语音识别 | 仅本地 Qwen3-ASR | 本地 ASR + 系统识别 + AI 转写（保留测试开关） |
| OPI 练习 / 收藏夹 | ❌ | ✅ |
| 模拟对话（LLM 考官 + 雷达图） | ❌ | ✅ |
| 包名 | `com.icao.n900` | `com.icao.opi` |

## 5. 构建与自测

```bash
bash build.sh                       # → dist/ICAO900-OPI.apk（约 217MB）
python tools/preview.py             # http://127.0.0.1:8765
# 三套前端自测（headless Chrome 打开对应页面读取结果）
#   selftest.html  75 项（900 句回归）
#   opitest.html   41 项（OPI 数据 / 目录 / 卡片 + TTS URL / Pass / 收藏 / 收藏夹 / 卡片同款 / 组卷入口 / 报告）
#   chattest.html  25 项（模拟对话全链路 + 手动点两次 + 结构兜底，依赖 mock-bridge.js）
```

`preview.py` 采用**覆盖式同步**（不做 `rmtree`）：本机安全钩子会拦批量删除，
而且 `shutil.copytree(dirs_exist_ok=True)` 已经能保证拿到最新前端文件。

## 6. 已知限制 / 待办

- [ ] 未在真机验证：OPI 录音链路与 ChatClient 的真实服务商联调（预览用 mock 桥验证了请求/回包结构）
- [ ] 示例答案来自 PDF 原文，个别大小写不规范（如 `sr20`），如需可加清洗规则
- [ ] 雷达图目前是"六维平均"，可扩展到每题的六维趋势
- [ ] 模拟对话的追问（follow-up）目前不含模型自主追问，严格按抽好的题目走
- [ ] 话题内题目顺序随机，未做"同一话题连续提问"的语境铺垫

## 7. WebView 壳生命周期（息屏/切屏白屏修复）

用户真机反馈：切屏、息屏后回来**有几率整页白屏**，返回上一页再重进（JS 重新渲染）才恢复。
根因与修法（0.2.4-beta 起修复，1.0.0 起转正）：

- **不再调用 `web.onPause()`**：它会让 WebView 停止绘制，部分机型息屏时渲染面（surface）
  在"已暂停"状态下被销毁，回来后 `web.onResume()` 补不回最后一帧 → 白屏。
  屏灭时系统本来就不给 WebView 送帧，`onPause` 里只需 `turn.hardStop()` 停录音。
- **`onResume` 强制重挂**：`requestLayout() + invalidate()`，再 post 一个
  `INVISIBLE→VISIBLE` 可见性切换逼出新帧（同帧内完成，无闪烁），防御个别 ROM 不补画。
- **JS 侧 `visibilitychange` 兜底**：变可见时把 `body.opacity` 抖到 0.999 再还原
  （80ms），用合成层变化强制出帧。opacity 不产生 containing block，比 transform 安全。
- 已知边界：若系统内存压力下把渲染进程整个杀了，`onRenderProcessGone` 未处理（需重建
  WebView，暂未做）；表现为白屏且点页面内按钮无反应，只能重开 App。

## 8. iOS / iPadOS 壳（ios/）

同一套 `app/assets` 网页前端，iOS 侧用 **WKWebView + 原生 Swift 桥**（`ios/main.swift` 单文件，
对应 Android 的 MainActivity + TurnController + ChatClient + AiClient）：

| Android | iOS |
|---|---|
| `addJavascriptInterface(ICAOBridge/ICAOAsr/ICAOChat)` | `WKUserContentController` 注入 JS shim → `webkit.messageHandlers.icao` |
| `https://app.local/` 虚拟域名 | `app://local/` + `WKURLSchemeHandler`（读 Bundle/assets 与 Documents/rec） |
| `AudioRecord` 16k PCM + 静音检测 + 归一 | `AVAudioEngine` tap + `AVAudioConverter` 降采样，算法逐行移植 |
| 系统 `SpeechRecognizer` | `SFSpeechRecognizer`（en-US，与录音共用一条引擎） |
| `ICAOAsr` 本地 llama 模型 | **不提供**，前端自动降级为系统识别 / 云端 AI 转写 |
| `HttpURLConnection` | `URLSession`（对话 + multipart 转写） |

- `ios/Info.plist`：麦克风 / 语音识别用途说明、`NSAllowsArbitraryLoads`（用户常填本地 LLM 的 http 地址）
- `ios/build_ios.sh`：`swiftc -target arm64-apple-ios15.0` → 组 .app → ad-hoc 签名 → `Payload/` 打 ipa
- `.github/workflows/ios.yml`：Windows 本机无法编译 iOS，改由 GitHub Actions 的 macOS runner 构建；
  `workflow_dispatch` 手动触发，推 `ios-*` 标签自动发 prerelease（附带 RELEASE-ios.md 说明）
- 分发方式：`ios/dist/ICAO900-OPI-ios-<ver>.ipa` 交给用户用 Sideloadly / AltStore / SideStore / TrollStore 自签名
- 版本名见 `ios/Info.plist` 的 `CFBundleShortVersionString`；构建号由脚本写入时间戳

## 9. 夜间模式（1.1.0）

设置页「外观」三段切换：**跟随系统 / 浅色 / 夜间**，存 `S.settings.theme`（`auto|light|dark`，默认 auto）。

- **配色**：夜间为 `#000` 纯黑底 + `#fff` 白字；卡片 `#0e1116` 配 `rgba(255,255,255,.12)` 细描边，
  在纯黑上仍能分出层次。变量定义在 `html[data-theme="dark"]`，浅色主题不受影响。
- **渐变过渡**：`app.css` 顶部用 `@property` 把 15 个颜色变量注册成 `<color>`，并在 `:root` 上声明
  `transition: --bg1 .42s …`。切主题时变量本身逐帧插值，所有由变量派生的颜色（页面底色、文字、
  卡片、描边）一起渐变，不需要给每个元素写 transition。老 WebView 不支持 `@property` 时退化为瞬时切换。
- **不闪白**：`index.html` 的 `<head>` 里内联一段引导脚本，样式表加载前就按 localStorage 写好
  `data-theme`；`MainActivity` 再从 SharedPreferences 读上次主题设置窗口底色与系统栏颜色。
- **原生同步**：新增 JS 桥 `ICAOTheme.setDark(bool)`（`MainActivity.applySystemBars`）——
  状态栏/导航栏/WebView 底色随主题切换，并在 API 26+ 切换导航栏图标明暗
  （白底深图标 / 黑底浅图标），避免夜间模式下方留白条。
- **可视性修正**：见 `app.css` 末尾「夜间模式可视性修正」一节——浅色下的深褐/深金文字统一提亮，
  半透明白面板改为半透明白光，蓝底白字小药丸改用更深的蓝保证对比度。

## 10. 录音电平与增益（1.1.1）

**症状**：部分录音诊断显示"补偿 +0.0 dB"，但回放声音明显偏小（正常应该补到 +38 dB 上限）。

**根因**（`TurnController.normalize`）：旧版的门限与峰值参考都取"全片最响帧"，
麦克风刚打开的爆音/碰麦一下就把"最响帧"顶到接近满刻度，门限随之抬高 20 dB，
整句人声全落在门限以下 → 语音帧不足 3 个 → **函数原样返回**（`lastGainDb` 保持 0），
录到的就是原始的小声信号。极小声（低于 -58 dBFS）也会走到同一条早退分支。

**修法**：
1. **跳过开头 150 ms** 再统计（麦克风启动瞬态），且"最响帧"改用**帧 RMS 的 90 分位**，
   几个爆音帧无法改写参考值。
2. 语音帧不足 3 个时不再原样返回，**退回全帧统计并把增益推到上限**（+38 dB）。
3. 峰值参考同样取 90 分位，并限制在 **8 倍 RMS 的合理峰值因数**内——超出部分按瞬态处理，
   不再压住增益，由 tanh 软限幅兜住；`peakCap` 放宽到允许 1.2 倍过冲。
4. 只有真正的**数字静音**（参考 RMS < 1e-5）才原样返回，避免把底噪拉满。

**采集侧同时修**：
- 发声判定从固定阈值 `rms > 0.012`（-38 dBFS）改为**自适应底噪**：`max(0.0035, 底噪 × 2.5)`，
  低灵敏度机型也能判出"在说话"，自动停止能正常触发。
- 电平条改为 dB 映射（-58 dBFS → 0，-14 dBFS → 1），小声说话也看得见明显跳动。

**验证**（Python 复刻 Java 算法跑合成语音）：

| 输入 | 旧版增益 | 新版增益 |
|---|---|---|
| 安静说话 -46 dBFS + 开场爆音 -2 dBFS | **0 dB（原样返回）** | +35 dB |
| 小声 -52 dBFS + 爆音 -3 dBFS | **0 dB（原样返回）** | +38 dB |
| 极小声 -58 dBFS | **0 dB（原样返回）** | +38 dB |
| 正常 -20 dBFS / 较大声 -10 dBFS | 9.7 / 0 dB | 9.9 / 0 dB |
| 数字静音 | 0 dB | 0 dB（不放大底噪） |

## 11. 900 句分级重做（1.1.2）

**问题**：旧数据的 `lv` 不是官方定级，而是按"有没有真人录音"推导的（2026-11-04 的规则：
无真人录音的 L4 改判 L5）。所以 LEVEL 3/4 的划分与手册严重不符。

**数据来源**：中国民用航空飞行学院外国语学院《中国民航飞行人员英语等级考试 900 句（整理版）》五册：

| 分册 | 页面 | PDF 页数 |
|---|---|---|
| 飞行阶段 Phases of Flight | info/1012/1340.htm | 77 |
| 空中安全问题 Safety | 1341 | 25 |
| 天气 Weather | 1342 | 20 |
| 系统故障 System Failure | 1343 | 45 |
| 新技术 New Technology | 1344 | 13 |

PDF 在页面里以"转图片预览"呈现，真实文件是 `__local/...pdf`；文本层完整，可直接抽取不用 OCR。

**解析**（`tools/parse_cafuc900.py`，pypdf）：
- 句子格式 `12. English sentence.`，下一行中文译文带 `（3 级）`；
- 级别写法兼容 `3级 / 3 级 / 3-4级 / 5-6 级 / 4+级`；
- 需跳过每页页眉「…900 句（整理版）」和目录行；`128.35.` 这类续行不能当成新编号；
- 5 册合计 1075 条条目、1027 条带级别、848 个唯一编号（句号编号体系与 App 一致）。

**核查**：
- 与 App 现有 900 句按**编号 + 原文相似度**比对：**848 条同号，文本相似度全部 ≥0.95**（最低 0.97），编号体系一致。
- 其中 **806 条有官方定级**；**42 条手册漏标级别**；**52 条手册未收录**（多为脱敏改写版，
  原句里的 ZHO / LLK / JEMMY 等机场点在手册中不存在）。

**映射规则**：区间取**下限**（`3-4级`→3、`4-5级`→4、`5-6级`→5，保证"最低可接受级别"进对应练习组），
2 级归入 L3（App 只有 3/4/5 三档），6 级归入 L5。

**结果**：L3 **478** / L4 **375** / L5 **47**，共改动 **288** 句。
与手册去重句的分布（54.4% / 40.9% / 4.7%）吻合（App: 53.1% / 41.7% / 5.2%）。

**无官方级别的 94 句**（`tools/apply_cafuc_levels.py`）：
- 42 条（手册有句、只漏标级别）→ 同一分册内前后 5 条已标级句子的距离加权众数；
- 52 条（手册未收录）→ 先按原文相似度（Jaccard ≥0.40，10 条）取最相近句的级别，
  否则按编号前后 5 条已定级句子的距离加权众数（42 条）；
- 全部写进 `docs/level-review-1.1.2.csv`（编号/英文/原级别/新级别/来源/手册编号/备注）供人工复核。

**自检**：
- 806 条逐条回查手册，**0 条不一致**；900 条编号连续、字段完整、级别只含 3/4/5；
- 抽样 8 条人工目检（含 2 级归 L3、4-5 归 L4）均正确；
- 前端 selftest 75/75、opitest 49/49（已同步更新"L5 = 47 句""分级与录音来源解耦"两条断言）。

**UI 文案同步**：等级说明改为"分级依据：中飞院《PEPEC 900 句（整理版）》"；
考试题池说明改为"只取有真人录音的 3/4 级句子（5 级与合成音不入题库）"。

## 11.1 分级复核与修正（1.1.3）

用户反馈"逐句核对官网分级"后重做了一遍，**发现 1.1.2 里确实还有 24 句错级**，根因是解析器缺陷。

**解析器的三个缺陷**（`tools/parse_cafuc900.py` 已修）：
1. **级别标注跨行**被漏抓：排版会把 `（4 级）` 拆成 `（4` + `级）`，17 处。旧版要求级别与中文在同一行；
2. **级别标在英文行尾**（如 `… Runway 24. （3-4级）`）整条丢失，因为只从中文行找级别；
3. **中文段会吞掉下一句**：`344. Climb to FL290 …（3级）` 这行含「级」字被判为中文行，把 343 的级别覆盖成 3 级。

**独立交叉校验**（`tools/verify_cafuc.py`）：不复用解析器的切分逻辑，按「编号行 → 下一个编号行」重切句子块、
在块内宽松正则找级别，与解析结果比对：**5 册 1076 个句子块与 1076 条解析记录一一对应，级别不一致 0 条**。
其中 4 个块原文确实没有级别标注（#170/#263/#268/#297）。

**PDF 直读 + 页码**：`--pdf` 模式逐页 `extract_text`，每条记录 `page` 字段，报告可直接跳页复核。

**覆盖率**（900 句）：
- 845 句有官方同号证据（英文相似度 ≥0.968，最低 #768）；
- 4 句手册编号不同但原文一致（如 App#671 ↔ 手册#655，相似度 1.000）；
- 4 句手册有句但未标级（#170 #263 #268 #297）；
- 47 句手册未收录（多为脱敏改写，机场点改为 ZHO/LLK/JEMMY 等）。

**手册自身的标注分歧**（客观存在，不是我们的判断）：同册内同号不同级 12 处，跨册不同级 55 处。
例：`1340 p5` 与 `1340 p19` 对同一句分别标 4-4、3-3。规则：取所有标注的**区间并集**，再按最低适用级别归档
（2 级→L3、4+ 级→L4、6 级→L5）。无官方出处的不动原值。

**修正 24 句**（详见 `docs/level-check-1.1.2.csv`）：
- 方向性错误：`#838` 3→**5**、`#551` 4→**5**、`#576` 4→**5**、`#727` 4→**5**、
  `#383/#426/#442/#586` 3→**4**、`#635` 4→**3**、`#150/#370/#374/#501/#545` 4→**3**、
  `#515/#663/#665/#723/#725/#729/#731/#736/#745/#812` 5→**4**。

**结果**：L3 **479** / L4 **380** / L5 **41**（1.1.2 为 478/375/47）。

**交付的核查材料**：
- `docs/level-check-1.1.2.csv`：900 行逐句表（App 英文 / 1.1.2 值 / 应然值 / 判定 / 官方册·页·标注 / 官方原文 / 相似度）；
- `docs/level-check-1.1.2.html`：同数据可视页，可按「不一致 / 无依据 / 一致」筛选与搜索；
- `docs/level-review-1.1.2.csv`：1.1.2 当次的人工复核清单（94 条推断句），留档。

**自检**：selftest 76/76、opitest 49/49、chattest 25/25；APK 内 `assets/data.json` 与源文件 SHA-256 一致；
`aapt2 dump badging` = `1.1.3 (12)`。

## 11.2 一句多级标记与 12 题组卷规范（1.2.0）

用户指出：官方标「3-4 级」的句子不该只归到 3 级，数据里应同时标 3 级和 4 级；
练习界面右上角要能看出 `LEVEL 3-4`；考试要按 PEPEC 实际的 12 题位置规则组卷。

**数据结构**：`items[]` 新增 `lvs: [3] | [4] | [5] | [3,4] | [3,5] | [4,5] | [3,4,5]`，
`lv` 保留为主级别（= `lvs` 最小值），旧逻辑全部兼容 —— 校验脚本确认 **900 句中 `lv` 全部等于 `lvs[0]`**。

区间展开（2 级并入 L3、6 级并入 L5，App 只有 3/4/5 三档）：
`2-3 → [3]`、`3-4 → [3,4]`、`3-5 → [3,4,5]`、`4-5 → [4,5]`、`4-6 → [4,5]`、`5-6 → [5]`。

**分布**：`[3]` 402 / `[3,4]` 76 / `[3,4,5]` 1（#634）/ `[4]` 285 / `[4,5]` 95 / `[5]` 41，
**多级句共 172 句**。生成脚本仍是 `tools/audit_levels.py --write`（读 `entries3.json`，同号证据取区间并集）。

**UI**：
- 练习卡片顶栏右侧固定显示 `LEVEL 3` / `LEVEL 3-4` / `LEVEL 4-5` 胶囊（`.lv-chip`），
  多级句鼠标悬停给出说明；副标题让位给「第 n / 总数 · No.x」。
- 练习分组仍按 `lv`（下限）不重叠：`LEVEL 3-4` 的 76 句归 L3 组，作为「较长 3 级句」。
- 首页等级卡注明「含 77 句 3-4 级」等数量；等级说明补一句「考试里按较长 3 级句安排在第 5~12 题」。

**考试 12 题组卷**（`startExam`，三组 × 4 题，与 PEPEC 位置一致）：

| 题号 | 池子 | 规则 |
|---|---|---|
| 1~4 | 纯 3 级（`lvs=[3]`）且 ≤7 词 | 等概率，较短 3 级句 |
| 5~8 | `lv=3` 且 >7 词（含 3-4 区间句） | 词数加权 `(w-5)²+1`；3-4 区间句再 ×0.35（出现概率低） |
| 9~12 | 纯 4 级（`lvs` 含 4 不含 3，即 4 / 4-5） | 为主；按 85% / 10% / 5% 混入 0 / 1 / 2 句较长 3 级句（纯 3 长句或 3-4 区间句） |

- 判分按**每题自己的 `lv`**：第 9~12 题抽到 3 级句时仍按「一个词都不能错」，不因组别放宽。
- 4000 份模拟组卷实测混入分布 **85.3% / 9.6% / 5.1%**（只有约 15% 的试卷会在第 9~12 题掺进较长 3 级句），
  第二组平均出现 0.88 句 3-4 区间句。1.2.1 起把混入概率从 65/25/10 收紧到 85/10/5 —— 第 9~12 题更像真实 4 级卷。
- 题库只取真人录音（707 句），池子容量：短 3 级 295、纯 3 级长句 95（另有 75 句 3-4 区间句）、
  纯 4 级 241，不会组不满。

**考试说明文案**已同步：明确 12 题三段式、`LEVEL 3-4` 的含义、以及第 9~12 题可能混入长 3 级句（这是考生感觉难度不一致的真实原因）。

**自检**：selftest **84/84**（新增 11 条：多级句 172、`lvs` 含主级别、`lv=lvs[0]`、第二组全为长句、
第三组以纯 4 级为主、混入 ≤2 且均为长句、12 题不重复）、opitest 49/49、chattest 25/25；
连跑 5 次随机组卷均通过。版本 `1.2.0 (13)`。

## 11.3 首页「按进度」分类（1.2.2）

首页分段控件从「按章节 / 按等级」扩成三段，新增 **按进度**：

- **已练习** = 该句被标记为「已掌握」或「未掌握」（`progress[n].st` 有值）；
- **未练习** = 从未标记过；
- 两组都按**句子编号升序**排列（`S.items` 本身有序，filter 后顺序不变）；
- 卡片显示句数，已练习卡额外显示「已掌握 N 句 · 未掌握 M 句」与该比例进度条；
- 进入后沿用 `openDeck`，位置记忆 key 为 `pg:done` / `pg:todo`，可续上次位置。
- 原有的「重点复习 / 已掌握 / 未掌握」两张卡保留：按进度是两分法，重点复习是可操作的细分入口。

`selftest` 新增 6 条断言（两张卡、已练习数 = 标记数、两组之和 = 900、标题正确、
未练习首句 = 最小未标记编号以验证排序），合计 **90/90**。版本 `1.2.2 (15)`。

## 11.4 云端功能开关 / iOS 26 转写与适配（1.3.0）

**云端开关（默认全关）**：所有会联网调用大模型的功能都独立开关，开启前必须过一道 token 警告。

| 开关 | 键 | 默认 | 作用 |
|---|---|---|---|
| 云端语音转写（兜底） | `settings.ai` | **关** | 系统识别拿不到文字时，才把音频发给你配置的 OpenAI 兼容 `/audio/transcriptions` |
| 模拟对话模型（OPI 考官） | `settings.chat` | **关** | AI 扮演考官提问 + 六维打分，每场演练消耗 token |

- `cloudWarn()` 用 `sheet()` 弹确认框，写清「会消耗 token / 按服务商定价计费」，点「我知道了，开启」才真正翻转；
  关闭不弹警告。`applyToggle()` 统一处理联动（云端转写与本地模型互斥）。
- `chatReady()` 现在 = 开关 **且** 地址/模型/Key 齐全；开关关闭时即便填了 Key 也不会联网，
  入口页会明确提示「开关是关闭的」，而不是笼统的「还没配置」。
- iOS 隐藏「系统识别优先在线」开关（新链路固定设备端优先、失败自动在线，这个开关已无意义）。

**iOS 转写链路（改为苹果系统接口）**：
- 设置页按平台分叉：`ICAOMeta.platform()`（安卓返回 `android`，iOS 返回 `ios`，浏览器 `web`）。
  iOS 不再显示「本地离线识别（Qwen3-ASR）」整组，换成「语音识别（苹果系统）」说明。
- `SFSpeechRecognizer` 两段式：先 `requiresOnDeviceRecognition = true` 走**设备端**（不联网、不用开 Siri）；
  失败立刻 `startAsr(onDevice: false)` 换成系统在线再试一次（只切一次，避免来回重试）。
- 修掉「iPad 上 No speech detected」的根因：旧代码用 `rec.isAvailable` 当门槛，语言包没装时它返回 false，
  于是**整段录音根本没发起识别**，前端只能拿到空结果。现在不再用它卡门槛。
- 两段都失败 → 前端 `aiReady()` 时走云端转写，否则按 ICAO 规则近似比对 + 交卷后人工判分（原有能力）。

**iOS/iPadOS 适配**：
- CI runner `macos-14` → `macos-26`（Xcode 26 / iOS 26 SDK）。
- CSS 新增宽屏档：≥720pt 内容限宽 780（≥1100pt 放宽到 820）居中，章节卡 3 列，翻转卡片限宽 560，
  底部标签栏与弹层同宽对齐；`viewport-fit=cover` + `env(safe-area-inset-*)` 已覆盖刘海与圆角。
- 竖屏 768 / 横屏 1024·1366 实测无溢出；iPhone 横屏（800+）同样落在这档。

**自检**：selftest **98/98**（新增 8 条：两个开关默认关、开启前弹警告且未确认不生效、警告含 token/计费、
确认后开启并落盘、关闭不再弹）、opitest 49/49、chattest 25/25（改为预置 `chat: true`）。
版本 `1.3.0 (16)`；iOS `CFBundleShortVersionString = 1.3.0`。

**1.3.1**：补一个守卫 —— 模拟对话中途把开关关掉时，评分/总评请求不再发出（此前会漏一次请求），
直接按失败回调走完流程。版本 `1.3.1 (17)`。

## 11.5 iOS 音频链路重做与 iPad 真机适配（1.4.0）

真机（iPad）反馈四个问题，根因都在手工打包与音频链路上，逐条定位：

**① iPad 被当成 iPhone（兼容模式）**
`build_ios.sh` 用 `swiftc` 手工编译、手工拼 `.app`，没有 Xcode 构建系统自动注入的
`UIDeviceFamily`。缺这个键时 iOS 会把应用按 iPhone 尺寸（约 430pt 宽）居中渲染在黑底上，
`@media (min-width: 720px)` 永远不成立 —— 看起来就是"完全没适配"。
补 `UIDeviceFamily = [1, 2]`。CSS 宽屏档（720 / 1100 两档）随之生效：
iPad 820/1024/1366pt 与 iPadOS 26 窗口化后的任意宽度都能命中。

**② 录音回放失败**
`AssetSchemeHandler` 只回 `200` 全量。`<audio>` 背后是 AVPlayer，它一定先发
`Range: bytes=0-1` 探测；只能拿到 200 时会把资源当成不可 seek 的流，未压缩的 wav 直接解不出来。
新增 `parseRange` + `206 Partial Content`（`Content-Range` / `Accept-Ranges`），
顺带补齐非 Range 请求的 `Accept-Ranges`。

**③ 语音识别始终 No speech detected**
两处叠加：
- `handleBuffer` 第一行是 `guard let conv = converter`，`AVAudioConverter` 返回 nil 时**整段跳过后面的
  `recRequest.append`**，识别器一个字节都收不到；
- `recognitionTask` 在 `engine.start()` 之前创建，开头那段音频没人接。

改为：手写线性插值降采样到 16k（不依赖 `AVAudioConverter`，它只在 Int16 外接设备时兜底）；
识别与写文件共用**同一批 16k 样本**（`pcm16Buffer` 重建成 Int16 buffer 再 append）；
识别任务挪到 `engine.start()` 成功之后。

**④ 停止时机**
`stopAsr` 原来是 `endAudio()` 后立刻 `cancel()`，final 结果被自己扔掉，前端只能等 4.5s 超时。
改为 endAudio 后留 5s 收结果、兜底超时放到 6s；切页/中断才走 `stopAsr(immediate: true)`。

**⑤ 手动停止**
安卓与 iOS 的静音阈值其实都是 1200ms，差异在 `autoStop`。现在前端一律
`setAutoStop(false)`：说完自己再点一次麦克风。原生侧留两道保险 —— 30 秒上限 +
「检测到人声后静音 8 秒」兜底，避免忘点一路录空。iOS 同时把固定阈值 0.012 换成
安卓那套自适应底噪（`max(0.0035, 底噪×2.5)`），小声说话不再被判成静音。

**⑥ 设置页「测试识别」卡死**
只弹一句 toast 就把界面交回原生，且 `setAutoStop` 继承了上一次练习时的值（false = 手动），
于是录音一直不停、界面毫无反馈。现在给常驻浮层：看得见在录、随时「停止并识别」、
录音 8 秒 / 转写 30 秒两级超时，切页时连同定时器一起收掉。

**自检**：selftest 105/105（新增 6 条浮层与手动停止断言）、opitest 49/49、chattest 25/25。
版本 `1.4.0 (18)`；iOS `1.4.0`。

## 11.6 关于 `SpeechAnalyzer`：为什么 1.4.0 还没换（澄清）

**先纠正一处写错的文档**：README 原先写「iOS 26+ 走新版设备端识别模型」，
`app/assets/js/app.js` 里也有句注释说「iOS 26+ 走 DictationTranscriber」。
**实际代码里一个 `SpeechAnalyzer` 都没有**，iOS 侧始终是 `SFSpeechRecognizer`
（`SFSpeechAudioBufferRecognitionRequest` + `requiresOnDeviceRecognition`）。
1.4.0 的包内注释仍是旧表述（改注释会与已发布的 APK 不一致，留到下一版一起改）。

**为什么不直接换**（iOS 26 三个模块的定位差异，这是关键）：

| 模块 | 模型 | 面向 | 语言覆盖 |
|---|---|---|---|
| `DictationTranscriber` | **与 `SFSpeechRecognizer` 同一套端侧模型** | 短语音（旧接口的对位替代） | 同 SFSpeechRecognizer |
| `SpeechTranscriber` | 新的长音频模型 | 会议、讲座、多人对话 | 与听写模块不同 |
| `SpeechDetector` | — | 只做 VAD | — |

我们的场景是「一句 5~15 秒」，对应 `DictationTranscriber` —— 而它跑的是**同一套模型**，
换过去准确率基本持平，收益只在 API 层面（不必再判 `isAvailable`、能拿置信度、AsyncSequence 更好接）。
真要提升准确率，得用 `SpeechTranscriber`，但它面向长音频，短句反而可能切分不当。

**换 API 也治不了的两个病因**（也是 No speech detected 的常见真凶）：
1. 语音识别权限被拒（`authorizationStatus != .authorized`）；
2. 设备端英语模型未下载、且系统在线识别不可用（Siri/听写关闭或无网）。
`SpeechAnalyzer` 同样要授权、同样要走 `AssetInventory` 下载模型，只是换了个入口。

**结论**：1.4.0 先把采集管道修对（这才是三个 iOS 故障的共同根因）。
若实测仍识别不出，顺序是：查权限/语言包 → 再考虑加 `DictationTranscriber` 分支（`if #available(iOS 26.0, *)`）
→ 最后才考虑塞 Core ML / whisper.cpp（+150~500MB 体积，A 系列芯片 3~5 倍实时，得不偿失）。

## 12. 开源（1.0.0 转正）
- 去掉全部"中飞 ICAO 帮手"音频署名（该音频并非其出品，与其无关），设置页底部只留"数据保存在本机"。
- beta → 正式版：`1.0.0 (8)`，应用名 `ICAO900 OPI`，页面标题 `ICAO 900句 · OPI`，APK 名 `ICAO900-OPI.apk`。
- 协议 **MIT**（可自由修改/商用，但须保留版权声明），版权人 `DQ-HollyLee`，见 `LICENSE`。
- `README.md` 含功能、截图（`docs/screenshots/`）、构建方法、素材来源与免责声明。
- `.gitignore` 排除 `.cache/`（SDK 工具链、调试 keystore、解析中间产物）、`.build/`、`dist/`（APK 走 Release）。
- `build.sh` 的 SDK 路径可用环境变量 `ICAO_SDK_CACHE` 覆盖，便于他人构建。
- 仓库体积约 365MB（音频 173MB + native 库 192MB），最大单文件 86MB（libllama-common.so），未超 GitHub 100MB 硬限。

## 13. 发布纪律（用户明确要求，务必遵守）

### 13.1 两端识别优先级不同，不许写成同一套

| 平台 | 优先级 | 降级链 |
|---|---|---|
| **Android** | **本机 Qwen3-ASR 优先**（离线、免费） | 模型未下载 / 硬件跑不动 → 在线模型 → 都没有才人工判分 |
| **iOS** | **在线模型优先**（苹果识别对非母语口音精度不够） | 未开启 / Key 或地址错 / 断网 / 超时 → 苹果系统识别（录音时已并行跑出结果）→ 人工判分 |

`app.js` 是两端共用，凡涉及识别顺序的地方**必须 `IS_IOS` 分叉**。
原生侧同理：Android 的 `aiEnabled` 会关掉系统识别（不抢麦克风）；
iOS 则必须同时启动系统识别，否则降级通道根本不存在。

### 13.2 Release 与 Pre-release 分家

- `v<版本>` → 安卓正式 **Release**，正文**只写安卓**，一个字都不提 iOS/iPad/ipa。
- `ios-<版本>` → iOS 未签名 ipa，必须 `prerelease: true`（GitHub 原生功能，不进 latest 列表）。
  正文只写 iOS；可以写一句「Android 版请看 vX」做指路。
- 任何时候发现正文串了，立刻 PATCH 改正（改正文不影响已发布资产）。

### 13.3 发布顺序

1. 先跑三套前端自测（selftest / opitest / chattest）+ 构建校验（APK 内 `data.json` SHA-256、`aapt2 dump badging`）；
2. 测试全绿后，才建安卓 Release 并上传 APK；
3. iOS 走 tag → CI → 自动建 prerelease，再补正文；
4. **发布过的资产不可变**：要改就发新版本号，绝不就地覆盖同一 tag 的下载文件。

## 14. iOS 诊断日志（1.4.2）与「回放失败」的真正根因

### 14.1 回放为什么一直失败

两次修法都只换了下游，没换根因：

| 版本 | 做法 | 为什么还是失败 |
|---|---|---|
| 1.4.0 | `<audio src="app://local/rec/x.wav">` + scheme handler 补 `206` | WKWebView 对自定义 scheme 的支持不完整，AVPlayer 仍常判成「不可播放」 |
| 1.4.1 | 原生读文件 → base64 → `new Audio('data:audio/wav;base64,…')` | `play()` 必须在**用户手势的调用栈**里；base64 是异步回来的，手势已失效 → `NotAllowedError` |
| **1.4.2** | **原生 `AVAudioPlayer` 直接播 `Documents/rec/*.wav`** | 不经过 WebKit 媒体栈、不要求手势、没有字符串长度上限 |

要点：`playWav()` 里 `IS_IOS && B.playRec` 是第一优先级，base64 只作旧壳兜底，
安卓继续用 `<audio>` 直读。OPI 记录页的「我的录音」也统一走 `playWav()`（原来是自己 `new Audio`）。

### 14.2 诊断日志开关（设置页 →「诊断日志」）

- **默认关闭**；关闭时 `dbg()` 直接 return，零开销。
- 打开：原生新建 `Documents/debug/opi-YYYYMMDD-HHmmss.log`，写入版本 / 设备 / 屏尺寸 / 语言 / 时区 / 音频路由，
  之后逐条记录：
  - 每条桥调用（`JS→N`）：方法名 + 参数摘要（每项截断 120 字）；`setAi` 只记 `keyLen`，**不记 Key 明文**
  - 录音（`REC`）：`seq / exp / asr / ai / autoStop / clip`、引擎实际采样率与声道、tap 次数、写盘样本数
  - 识别（`ASR` / `AI-ASR` / `B64`）：ok、文本长度、错误码与描述、base64 长度
  - 回放（`PLAY` / `ERR-PLAY`）：文件名、字节数、**WAV 头 12 字节十六进制**、时长、`play()` 返回值、
    音频会话类别 / 音量 / 输出端口、结束或失败原因
  - 前端（`APP` / `SET` / `ERR-JS` / `CHAT` / `PLAY`）：UA、屏尺寸、设置快照、未捕获异常与 promise 拒绝
- 关闭：补一行「共 N 行 / X 字节 / 错误 M 条 / 记录 S 秒」并 `close()`。
- **导出**：「导出日志」→ `UIActivityViewController`（iPad 用 `sourceRect` 锚点）→ 存到「文件」/ AirDrop / 发消息。
- 另开了 `UIFileSharingEnabled` + `LSSupportsOpeningDocumentsInPlace`，
  「文件」App → 我的 iPhone/iPad → ICAO900 OPI → `debug/` 也能直接取。
- 保留策略：最多 6 份、单份 4MB 上限，超限写一行提示后停止（不刷屏、不撑爆沙盒）。

### 14.3 排查顺序（下次再报"回放失败"）

1. 开关打开 → 进练习页录一句 → 点回放 → 关闭开关；
2. 导出日志，看 `PLAY` 行的 `bytes / head / dur / play=`：
   - `读不到文件` → 被 `trimRecDir` / `prune` 清掉了（考试录音超 60MB 会从最旧的开始删）；
   - `head` 不是 `52 49 46 46 … 57 41 56 45`（RIFF…WAVE）→ 写盘有问题；
   - `play=0` → 会话被别的音频抢占，看同一行的 `cat/vol/out`；
   - 完全没有 `PLAY` 行 → 前端根本没调到 `playRec`，看 `ERR-JS` 与 `JS` 行。

### 14.4 日志第一战：真正的元凶不是播放器（1.4.3）

1.4.2 的日志（用户 iPad，iOS 27.2.1）关键三行：

```
+14707ms [REC]  stop seq=2 url=app://local/rec/turn2.wav ms=3800 samples=60800 err=-
+16470ms [JS]   playRec turn2.wav
+16471ms [ERR-PLAY] 读不到文件 turn2.wav
```

写盘成功后 **1.7 秒**文件就没了 → 播放器换了几轮都没用，问题一直不在播放器。

根因：`TurnEngine.prunePracticeKeep(_ keep: URL)` 用 **URL 相等**判断"该保留哪一个"：

```swift
for f in files where f != keep && !f.lastPathComponent.hasPrefix("exam_") { remove(f) }
```

`contentsOfDirectory(at:)` 返回的 URL 与 `appendingPathComponent` 拼出来的 URL
并不保证相等（`/var` 与 `/private/var` 这类标准化差异），一旦不等，
**刚录好的那一段会被当成"旧录音"删掉**。于是：
1.4.0 `<audio>` 404、1.4.1 base64 读到空文件、1.4.2 原生 `Data(contentsOf:)` 抛错 ——
三个版本同一个病根，只是报错位置不同。

修法：
1. 比较改 `lastPathComponent`（名字），不再比 URL；
2. 写盘时在内存留一份 WAV（≤4MB），`cachedWav(name)` 作为回放兜底 ——
   就算文件再次被清掉，当前这一段也能放；
3. 日志补 `写盘后 exists=` / `清理后 exists=` / 读不到时的目录清单，下次可直接定位。

教训：**"文件不存在"类报错必须先打印目录与 exists，再去怀疑播放器**。


## 15. 三端统一：所有录音仅手动停止（Android 1.5.0 / iOS 1.4.4 / 桌面 1.0.1）

用户反馈 OPI 测试录音时间太短，要求取消自动结束：**所有录音都只能点按钮结束，不点就一直录**。

### 15.1 改动点

| 端 | 文件 | 移除的自动停止 |
|---|---|---|
| 共用前端 | `app/assets/js/app.js`（桌面同源副本同步） | 测试识别 8 秒超时自动结束；文案中的「最长 30 秒」「最多 8 秒」；`setAutoStop` 一律传 `false` |
| Android | `app/java/com/icao/opi/TurnController.java` | 20/30 秒时长上限；静音 3.5 秒 / 8 秒自动收；`setAutoStop` 保留为空实现兼容旧前端 |
| iOS | `ios/main.swift` | 20/30 秒时长上限；静音 3.5 秒 / 8 秒自动收；`setAutoStop` 桥分支保留空操作 |
| Windows | `src/preload.js` | `limitMs`（20/30 秒）到点自动 `finishTurn`；静音 3.5 秒自动收；`setAutoStop` 空实现 |

### 15.2 行为约定

- 练习 / 考试 / OPI 练习 / 模拟对话 / 设置页「测试识别」「测试本地识别」：第一次点麦克风开始，
  再点一次结束；中间停顿多久都不会自动结束。
- 测试识别浮层仍有「停止并识别」按钮；录音阶段不再有 8 秒超时（点停后等待识别结果的 30 秒超时保留）。
- 切页 / 退出 / 系统中断仍会收掉录音（`abortTurn` / `cancelTurn` / `hardStop`），这不是定时自动停止。
- 识别超时（本地 100s、云端 20s/60s、系统识别兜底等）仍保留，它们只在录音结束后的转写阶段生效。

### 15.3 自测

- selftest 115 / opitest 49 / chattest 25 全绿。
- 桌面版实测（假麦）：练习录音持续 35 秒以上仍保持录音态，手动点击才结束；测试识别浮层 10 秒后
  仍在录音，点「停止并识别」后才转写。


## 16. 模拟对话：话题内按题库顺序出题 + 切换话题告知语（Android 1.5.1 / iOS 1.4.5 / 桌面 1.0.2）

### 16.1 问题与修法

- 现象：模拟对话里突然出现「When should flight crew check it?」（`文件与手册` 话题的第 11 题）。
  根因：`chatPick()` 原来把每个话题的题目**打乱后随机取前 `per` 个**，后半段题目里的
  `it / they / these` 指代前文语境，前文没被问到就变成指代不明。
- 修法（仅 `app/assets/js/app.js` + CSS + 音频，桌面副本同步）：
  1. 同一话题内**不再打乱**，按题库原顺序从第 1 题起连续取 `per` 题（`t.items.slice(0, per)`）；
     话题本身的抽取仍随机。测试断言每话题从 index=0 开始、逐题 +1。
  2. 话题切换（`k>0 && topic != 上一题 topic`）自动插入考官气泡 **「OK, next topic.」**，
     带中文小字「切换到下一话题 · 无需作答」；不占题目、不需要点麦克风，下一个话题第一题直接可答。
  3. 自动播放开启时先播 `next_topic` 音频，`onended` 再播新话题第一题（`onerror` 直接落回问题音频）；
     手动模式下两条气泡各自带试听按钮。
  4. 新音频（edge-tts，原速）：`app/assets/opi/next_topic.mp3`（女声 Aria，14976 B）、
     `app/assets/opi_m/next_topic.mp3`（男声 Guy，13968 B），沿用 `opiAu()` 随考官嗓音切换；
     `tools/gen_opi_tts.py` 也补了这两份的生成。

### 16.2 自测

- chattest 新增 3 条断言（总数 25 → 28）：首个话题从第 1 题开始、每个话题按题库顺序连续出题、
  每次切换话题都有 `OK, next topic` 告知语。
- selftest 115 / opitest 49 / chattest 28 全绿。
