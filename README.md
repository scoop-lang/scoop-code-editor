# Scoop Code Editor

`scoop:scoop.ui.editor` 是一个独立的 Scoop 库 Cone。`CodeDocument` 保存 UTF-8 正文和共享撤销历史，`CodeEditorState` 保存一个视图的选区与阅读位置，`codeEditor(state)` 返回可嵌入布局的 `View`。正文由自己的 `Element` 排版、绘制、命中并接收原生输入。

## 运行原生演示

根 `Cone.toml` 登记了 Scoop Code、Playground 和 Review 三个示例。安装带 GUI 组件的 Scoop 工具链后，在仓库根目录运行下面的命令。Windows 将 `scoop` 换成 `sco`。

### Scoop Code 多栏编辑器

[`examples/demo`](examples/demo) 启动时打开一份临时的[冬季星空示例工程](examples/demo/sample)，光标停在 `visibleStars` 调用处。试试按 `Ctrl+W` 再按 `v`，然后在右栏按 `g d` 查看 `stars.scoop` 中的定义。要保留对临时文件的修改，请另存到示例目录外。也可以在启动时传入自己的文件或文件夹。

```sh
scoop run --example demo --release
scoop run --example demo --release -- examples/demo/sample/src/main.scoop examples/demo/sample/sky.json
```

| 操作 | 按键 |
| --- | --- |
| 插入、选择、返回普通模式 | `i`、`v`、`Esc` |
| 移动、选词、选行 | `h j k l`、`w` 或 `b`、`x` |
| 删除、修改、复制、粘贴、撤销、重做 | `d`、`c`、`y`、`p`、`u`、`U` |
| 切换标签页 | `Ctrl+Tab`、`Ctrl+Shift+Tab` |
| 左右拆分、上下拆分 | `Ctrl+W` 后按 `v`、`s` |
| 切换分栏、合并当前栏、只留当前栏 | `Ctrl+W` 后按 `w`、`q`、`o` |
| 悬停、定义、补全、下一条诊断 | `Space k`、`g d`、`Ctrl+Space`、`] d` |
| 查找、键盘帮助 | `/`、`?` |

每栏有自己的标签、选区和滚动位置。同一文件在各栏共享编辑、撤销和诊断。拖动分隔线可调节宽高。Scoop、JSON 和 TOML 使用[内置 TextMate 定义](examples/demo/syntaxes)。点击状态栏右侧的语言名，可为当前文档加载另一份 [`.tmLanguage.json`](docs/LANGUAGE-EXTENSIONS.md#22-可承诺的格式范围)。

Scoop 源文件按最近的 `Cone.toml` 共享一个 `scoop-lsp --stdio` 进程。可通过 `SCOOP_EDITOR_LSP` 指定可执行文件路径。默认先查找 `~/.scoop/bin`，再查找 `PATH`。未安装语言服务器时仍可编辑、分栏和使用语法高亮。

在目标系统上按 [Bundle.toml](examples/demo/Bundle.toml) 打包。macOS 生成应用包，Linux 配置了 deb 和 AppImage，Windows 配置了 NSIS 和 MSI。图标、示例工程和语法随应用分发，语言服务器单独安装。

```sh
scoop bundle examples/demo --profile release --frozen
```

### Playground 海岸色板

```sh
scoop build --examples --release
scoop run --example playground --release
```

“海岸色板”左侧是可编辑的 Scoop 源码，右侧从当前文档中的 `Swatch("名称", "#RRGGBB")` 行生成色板。点击色板中的任意一行，会选中源码里对应的色值。

![海岸色板原生窗口，左侧是带行内提示和 CodeLens 的源码，右侧是实时色板和诊断](docs/images/playground.png)

- 点 **定位问题**，把暮蓝的 `#5976A` 替换为 `#5976A8`。斜纹色块会变蓝，编辑器里的波浪线和右侧警告一起消失。
- 点源码第一个色值上方的 **批量编辑 4 个色值**，然后输入一个新色值。四个选区会一起改动，点一次 **撤销** 即可还原。
- 点 **对照视图**，修改左侧源码，两栏会同步更新。右侧只读，默认折叠了 `printPalette`，两边可以独立折叠和滚动。
- 在源码右侧的小地图上拖动视口框，滚到 [`printPages` 的循环](docs/images/minimap-sticky-scroll.png)。点顶部吸附的任一行可以回看该层定义。工具栏的 **小地图** 和 **父级吸顶** 可分别切换左栏的显示。
- 点 **查找** 试用正则查找和替换，或用 **还原示例** 重新开始。示例在内存中编辑，还原操作也可以撤销。

完整示例见 [examples/playground](examples/playground)。

## 比较和三路合并

运行 [Review 示例](examples/review/src/main.scoop) 对比两份 `sync.scoop`，再用共同祖先合并它们。输入和结果都留在内存中。

```sh
scoop run --example review --release
```

![Review 在并排模式下显示四个变更块](docs/images/review-split.png)

1. 在 **Side by side** 和 **Unified** 间切换，观察四处变化。并排视图共用纵向滚动，统一视图先显示删除行，再显示新增行。点击标题或按 F6 切换复制来源，F7 和 Shift+F7 跳到下一处或上一处。行号、空位和提示不进入剪贴板。
2. 点 **Three-way merge**。结果已保留两边各自新增的 `trace()` 和 `flush()`。点 **Base** 查看祖先，点 **Compare** 回到两份输入。
3. 在下方把超时值从 `10` 改为 `20`，点 **Confirm edits**。点 **Next**，选择 **Ours + theirs** 并确认预览。结果中 `audit()` 应紧接在 `check()` 之前。点 **Undo** 后恢复一处冲突，点 **Redo** 后可用 **Finish** 取得结果快照。

[查看统一视图](docs/images/review-unified.png) · [查看三路合并](docs/images/review-merge.png)

```scoop
val comparison = scope.resource {
    CodeDiffState(compareCode(ours, theirs), Some(scoopCodeLanguage()))
}
val merge = scope.resource {
    CodeMergeState(planCodeMerge(base, ours, theirs), Some(scoopCodeLanguage()))
}
val compareView = codeDiffViewer(comparison)
val mergeView = codeMergeEditor(merge, Some({ snapshot -> save(snapshot) }))
```

这里的 `base`、`ours`、`theirs` 是 `CodeSnapshot`，`save` 由宿主提供。大文件可通过 `ApplicationProxy.codeDiffWorker()` 在后台调用 `compare` 或 `merge`。同一 worker 只交付最后一项请求，关闭时取消计算。用 `comparison.replace(diff)` 更新两方视图，重新开始合并时单独创建会话，避免覆盖手改结果。[算法、边界和操作规则](docs/DIFF-MERGE.md)

## 嵌入编辑器

使用 Scoop `0.2.0-alpha.1` 时，宿主 Cone 可从 Scoop Registry 安装编辑器主库。

```toml
[dependencies]
"scoop:scoop.ui" = "0.2.0"
"scoop:scoop.ui.component" = "0.2.0"
"scoop:scoop.ui.editor" = "0.2.0"
```

四个扩展库的源码也已升级到 `0.2.0`，本次只发布主库。使用扩展时，请检出与主库对应的 [源码](https://github.com/scoop-lang/scoop-code-editor/tree/scoop/scoop.ui.editor/v0.2.0)，让宿主、适配库和示例指向同一份编辑器源码。以下假设仓库与宿主项目位于同一父目录。将上面的主库依赖替换为本地路径，并按需添加扩展。

```toml
[dependencies]
"scoop:scoop.ui.editor" = { version = "0.2.0", path = "../scoop-code-editor" }
"scoop:scoop.textmate" = { version = "0.2.0", path = "../scoop-code-editor/extensions/scoop.textmate" }
"scoop:scoop.ui.editor.textmate" = { version = "0.2.0", path = "../scoop-code-editor/extensions/scoop.ui.editor.textmate" }
"scoop:scoop.lsp" = { version = "0.2.0", path = "../scoop-code-editor/extensions/scoop.lsp" }
"scoop:scoop.ui.editor.lsp" = { version = "0.2.0", path = "../scoop-code-editor/extensions/scoop.ui.editor.lsp" }
```

两个视图可以从同一份文档开始，共享语法 token，各自选择配色并拥有焦点、选区、折叠、滚动和扩展。配对括号可跳转或扩选，选区同文与当前视觉行独立高亮。宿主可按来源发布诊断，用户可悬停查看并用 F8／Shift+F8 导航。下面的左侧视图支持用主修饰键加 F 打开查找面板。滚动条、查找和转到行列面板沿用宿主的 `ThemeSource`。独立挂载时使用内置浅色主题。使用 Scoop UI 控件的应用在 `handle(Context(themeSource)) { Application().run(host) }` 中挂载。

```kotlin
import scoop.ui.*
import scoop.ui.component.*
import scoop.ui.editor.*

class SplitEditor(scope: ComponentScope) : Component(scope) {
    private val document = CodeDocument("val count = 1\n", Some(scoopCodeLanguage()))
    private val left = scope.resource { CodeEditorState(document) }
    private val right = scope.resource { CodeEditorState(document) }

    init {
        val common = codeEditorOptions {
            theme = darkCodeTheme()
            text { fontSize = 16.0 }
            insertSpaces = true
            indentSize = 2L
        }
        left.options = common.copy {
            minimap = true
            stickyScroll = true
        }
        right.options = common.copy { softWrap = true }
    }

    fun setWrap(enabled: Boolean) {
        left.updateOptions { softWrap = enabled }
    }

    public override fun render(): View {
        val first = codeEditor(left)
        val second = codeEditor(right)
        return row {
            item(first) { grow = 1.0 }
            item(second) { grow = 1.0 }
        }
    }
}
```

用 `codeEditorOptions { … }` 从默认值开始，`options.copy { … }` 从已有配置派生。编辑器和 Diff 视图都支持 `updateOptions { … }`，未改动的设置继续保留。视图独占查找对象，宿主可直接设置 `left.find.query`，无需手动创建或释放。

[小地图和父级吸顶](docs/MINIMAP-STICKY-SCROLL.md) 默认关闭。`minimapWidth` 默认为 88 个逻辑像素，窄窗会自动收起地图。`stickyScrollMaxLines` 默认保留最外面 3 层，可设为 1–10。父级优先取 `setFoldingRanges` 提交的范围，缺省时按缩进推导，`scroll.revealParent` 可回到最内层可见标题。普通编辑器和三路合并结果区支持这两项，差异视图仍按对齐行滚动。

文档可以脱离窗口使用。`document.applyEdits` 接受同一版本的一批 UTF-8 字节范围替换。视图操作通过 `executeEdits` 加入同一份撤销历史。宿主也可以登记动作、设置范围装饰，或安装跟随文档位置的控件、行前／行后批注、按需解析的 CodeLens 按钮，以及参与折行和点击的行内提示。详见[公开接口约定](docs/SPEC.md)和[设计](docs/DESIGN.md)。

## 可选的 TextMate 着色

[`scoop.textmate`](extensions/scoop.textmate) 单独加载 `.tmLanguage.json`，按逻辑行返回带完整作用域的 UTF-8 字节区间。需要在编辑器中着色时，再依赖 [`scoop.ui.editor.textmate`](extensions/scoop.ui.editor.textmate)。首版支持静态 `match`、`begin/end`、捕获组和递归引用。[支持范围与真实语法验证](docs/LANGUAGE-EXTENSIONS.md#22-可承诺的格式范围)列出了尚未支持的 Oniguruma 语法和规则。

```scoop
import scoop.textmate.*
import scoop.ui.editor.*
import scoop.ui.editor.textmate.*

fun preview(text: String, json: String) {
    TextMateGrammar.loadJson(json).use { grammar ->
        val language = scoopCodeLanguage().withTextMate(TextMateTokenizer(grammar))
        val document = CodeDocument(text, Some(language))
        for (token in document.lineTokens(0L))
            println(token.category)
    }
}
```

[双视图示例](extensions/scoop.ui.editor.textmate/examples/split)让两栏共享文档、撤销历史和着色缓存。删除第 2 行开头的 `/`，观察两侧注释内的代码如何恢复着色，再在另一侧撤销。

```sh
scoop run extensions/scoop.ui.editor.textmate --example split --release
```

## 可选的 LSP 语言服务

[`scoop.lsp`](extensions/scoop.lsp) 负责 stdio、请求与文档同步。[`scoop.ui.editor.lsp`](extensions/scoop.ui.editor.lsp) 把诊断、悬停、定义跳转、纯文本补全和折叠接入现有编辑器，还提供按需请求行内提示和 CodeLens 的接口。编辑器核心不依赖服务器。宿主按工作区管理客户端，按 URI 绑定文档，再为每个视图单独挂接动作。[接口与生命周期](docs/LANGUAGE-EXTENSIONS.md#3-lsp-客户端)

将 `scoop-lsp` 放在 `PATH` 中，安装 Scoop GUI 组件后，在仓库根目录运行 [TextMate 与 LSP 组合示例](extensions/scoop.ui.editor.lsp/examples/language)。

```sh
scoop run extensions/scoop.ui.editor.lsp --example language --release
```

两栏共享[示例工程](extensions/scoop.ui.editor.lsp/examples/language/sample/src/main.scoop)的内存副本。工具栏操作左栏，编辑不会写回磁盘。

1. 光标初始停在 `greet` 的调用处。点击 **左栏悬停** 查看函数签名，再点 **转到定义**。
2. 把光标移到 `message.charLength` 的成员名上，点 **补全**，选择 `byteLength`，再从右栏撤销。
3. 保留点号并删掉 `charLength`，观察两个视图的诊断，撤销后确认诊断消失。点击 **更新折叠** 读取函数的折叠范围。
4. 点击 **关闭语言服务**，继续编辑。两栏仍共享撤销历史和 TextMate 着色。

## 本地验证

宿主需要安装 Scoop 工具链和当前平台的 GUI 组件。2026-12-15 在 macOS arm64 使用 Scoop `0.1.0-alpha.3`（`8efe3a6de`）做本机 Release 验证。通过 127 项 AppKit 回归、4 项 Scoop Code 测试、2 项 Playground 测试、1 项 Review 测试、8 项 TextMate 编辑器适配测试和 15 项 LSP 编辑器适配测试。性能记录包含 15 次原有测量和 36 次视口导航测量。[原生无障碍接口](https://github.com/scoop-lang/scoop/pull/219) · [视口滚动条](https://github.com/scoop-lang/scoop/pull/222) · [跨 Cone 泛型修复](https://github.com/scoop-lang/scoop/pull/225)

`validation/appkit.sh` 在当前 macOS 桌面会话中以前台应用运行测试，覆盖真实原生输入、拖选、窗口焦点和辅助技术。可按用例或测试容器名称筛选。性能测量比较十万短行和同字节数的单条长行，分别在普通及开启扩展时各启动三个新进程，另有三个独立进程测量差异比较和合并。`navigation` 对比全关、仅小地图、仅吸顶和全开，覆盖短行、长行与嵌套折行。[本机测量结果](docs/PERFORMANCE.md)

```sh
scoop check . --tests --release
scoop build . --examples --release
scoop test . --example demo --release --filter WorkspaceTests
scoop test . --example demo --release --filter DemoLanguageTests  # 需要 scoop-lsp
scoop test . --example playground --release
scoop test . --example review --release
./validation/appkit.sh
./validation/appkit.sh test NativePointerTests ViewportCommandTests
./validation/appkit.sh benchmark
./validation/appkit.sh navigation
```

两个 TextMate 扩展各有独立的 Cone。下面的测试使用内置样本，无需 Node.js 或语言服务器。

```sh
scoop test extensions/scoop.textmate --release
scoop test extensions/scoop.ui.editor.textmate --release
scoop test extensions/scoop.ui.editor.textmate --example split --release
scoop build extensions/scoop.ui.editor.textmate --examples --release
```

LSP 适配库使用模拟服务器。协议库的进程测试和组合示例的端到端测试会启动真实的 `scoop-lsp --stdio`。

```sh
scoop test extensions/scoop.lsp --release
scoop test extensions/scoop.ui.editor.lsp --release
scoop test extensions/scoop.ui.editor.lsp --example language --release
scoop build extensions/scoop.ui.editor.lsp --examples --release
```

Linux 和 Windows 的原生协议用例需要一个独立客户端。先运行常规测试，再从仓库根目录启动相应客户端。[桌面协议验证入口](validation/desktop.py)

| 平台 | 运行方法 | 覆盖 |
| --- | --- | --- |
| Linux | `scoop test . --release` 和 `python3 validation/desktop.py`。协议用例在独立的 D-Bus 与 Xvfb 会话中运行，需要 GTK 4、系统 Python 的 PyGObject 与 AT-SPI 2、Openbox 及 xdotool。常规窗口用例需要可用显示 | GTK 组合输入、提交中文、AT-SPI 全文读取、非 ASCII 选区与辅助编辑 |
| Windows x64 | 在已登录的桌面运行 `sco test . --release`。在带 MSVC 和 Windows SDK 的 x64 开发者终端运行 `python validation/desktop.py` | TSF 查询当前行和候选窗坐标、组合输入与提交，独立 UI Automation 客户端读取全文、设置选区与改写正文 |

三平台均用包含 CRLF、中文和 emoji 的正文验证原生输入。常规测试中标为忽略的桌面协议用例由上面的专用入口执行。

## CI 与发布

CI 和 Release 每次运行都从[官网发行索引](https://release.scoop-lang.org/latest.toml)读取一次最新版本，测试、打包和发布共用这一版 Scoop。CI 先用 `pm resolve` 根据当前工具链调整工作目录里的 `Cone.lock`，优先沿用兼容的依赖版本。随后用 `pm fetch --locked` 下载对应平台的原生库，再以 `--frozen` 构建和测试。

[CI](.github/workflows/ci.yml) 在 PR 和推送到 `main` 时，按三个目标的锁定依赖检查主库、构建三个示例并运行不依赖语言服务器的示例测试。Linux x86-64 使用独立的 D-Bus、Xvfb 与 Openbox 会话运行窗口测试、GTK 组合输入和 AT-SPI 协议测试。macOS ARM64 和 Windows x64 运行无需 Metal 或 D3D12 的模型测试。Windows 桌面协议、AppKit 交互和性能测量使用上面的本地命令。

[Release](.github/workflows/release.yml) 仅在推送 `scoop/scoop.ui.editor/v版本号` 标签时发布。先将改动合入 `main`，再为已验收的提交打标签。发布流程复用同一提交成功的 `main` CI，无匹配记录时重跑。手动运行时只生成可下载的 `registry-candidate`，不读取发布凭据。

候选包来自 Git 快照。Scoop PM 打包后核对坐标和标签，在模拟 S3 桶中验证上传、重试和冲突。只有正式发布作业会读取仓库 secrets `R2_ACCESS_KEY_ID`、`R2_SECRET_ACCESS_KEY` 和 variables `R2_ENDPOINT_URL`、`R2_BUCKET_NAME`。上传后写入版本详情，更新[主库索引](https://registry.scoop-lang.org/packages/scoop/scoop.ui.editor.json)和 Registry 的 `packages.json` 搜索目录，保留手动部署的 `index.html`。四个扩展库在各自的 Cone 中维护，暂不单独发布。
