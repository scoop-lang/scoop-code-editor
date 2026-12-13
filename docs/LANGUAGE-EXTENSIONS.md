# 编辑器语言扩展设计

2026-12-14 · TextMate 和 LSP 首版已实现。可分别运行[本地着色示例](../extensions/scoop.ui.editor.textmate/examples/split)与[语言服务组合示例](../extensions/scoop.ui.editor.lsp/examples/language)。第 5 节仍为候选方向。编辑器现有行为以[编辑器规范](SPEC.md)为准。

## 1. 选择与边界

设计包含四个可独立选择的库。第一条交付路径是打开一份 TextMate 语法，在两个不同主题的编辑器中增量着色。第二条是同一份源码只向 `scoop-lsp` 打开一次，两个视图共享诊断，各自请求悬停和跳转。两条路径可以单独使用，任一条失败时普通编辑、历史和另一条路径仍可用。

| Cone | 主要 API | 直接使用的能力 | 不承担的工作 |
| --- | --- | --- | --- |
| [`scoop.textmate`](../extensions/scoop.textmate/src/grammar.scoop) | `TextMateGrammar`、`GrammarState`、`GrammarLine`、`ScopeToken` | `scoop.json`、首版的 `scoop.regex` 兼容子集 | 窗口、主题颜色、文件发现 |
| [`scoop.ui.editor.textmate`](../extensions/scoop.ui.editor.textmate/src/tokenizer.scoop) | `TextMateTokenizer` 实现 `CodeTokenizer`，`CodeLanguage.withTextMate` 安装着色器 | `scoop.textmate`、`scoop.ui.editor` | 再维护一份文档或逐行缓存 |
| [`scoop.lsp`](../extensions/scoop.lsp/src/client.scoop) | `LspClient`、`LspRequest<T>`、`LspFile`、协议数据类型 | `scoop.json`、`scoop.platform` 的进程、线程和管道 | 编辑器对象、面板、文件写入 |
| [`scoop.ui.editor.lsp`](../extensions/scoop.ui.editor.lsp/src) | `LspDocument`、`LspEditor` | `scoop.lsp`、`scoop.ui.editor`、窗口投递和界面组件 | 启动策略、项目发现、跨文件写盘 |

初期放在本仓库的 `extensions/<Cone 名>/`，各自有 `Cone.toml`、`src/` 和 `tests/`。组合示例单向依赖两个适配库。编辑器核心不反向引用扩展。协议收发和作用域处理先留在各自的库内。四个库之间没有公共的插件注册器。

```mermaid
flowchart LR
    App[宿主工作区] --> TMUI[scoop.ui.editor.textmate]
    App --> LUI[scoop.ui.editor.lsp]
    TMUI --> TM[scoop.textmate]
    TMUI --> Editor[scoop.ui.editor]
    LUI --> Editor
    LUI --> Client[scoop.lsp]
    Client <-->|stdio| Server[scoop-lsp 或其他服务器]
```

宿主选择语言 ID、语法文件、主题、工作区根目录和可执行文件。比如打开 `main.scoop` 时，宿主可同时选择 `source.scoop`、LSP 的 `scoop` 和该文件的 URI。这三个值用途独立。原有 `scoopCodeLanguage()` 保持可用，安装 TextMate 着色器时显式保留宿主的词边界、括号、注释和回车规则。

## 2. TextMate 语法与逐行着色

### 2.1 输入与输出

首版读取文本形式的 `.tmLanguage.json`。以 [TextMate 语法手册](https://macromates.com/manual/en/language_grammars) 和 [VS Code 的语法说明](https://code.visualstudio.com/api/language-extensions/syntax-highlight-guide) 为依据。以下小语法同时是首个跨行测试的输入。

```json
{
  "scopeName": "source.sample",
  "patterns": [
    { "include": "#comments" },
    { "match": "\\b(let|var)\\b", "name": "keyword.declaration.sample" }
  ],
  "repository": {
    "comments": {
      "begin": "/\\*",
      "end": "\\*/",
      "name": "comment.block.sample"
    }
  }
}
```

| TextMate 接口 | 约定 |
| --- | --- |
| `TextMateGrammar.loadJson(source, includedGrammars, sourceName)` | 在安装前解析并编译一次。可选的 `includedGrammars` 按 `scopeName` 映射到外部语法的 JSON 文本。加载错误 `GrammarException` 带来源、规则路径及原因，例如 `repository.comments.end` |
| `grammar.tokenizeLine(text, incoming)` | 输入不含 CR 或 LF 的逻辑行。首行传 `grammar.initialState`，后续传上一行的 `GrammarLine.endState`。每个 `ScopeToken(start, end, scopes)` 保存行内 UTF-8 字节半开区间和由外到内的作用域栈 |
| `TextMateTokenizer(grammar, categories, onProblem)` | 将作用域栈映射到 `CodeToken.category`，可选的前缀映射覆盖默认表。无进展循环或正则执行失败时，`GrammarLine.problem` 给出定位，适配库保留此前的 token 并同步通知可选的 `onProblem` |
| `language.withTextMate(tokenizer)` | 返回带有新着色器的 `CodeLanguage`，保留原有的词边界、注释、括号、成对输入和回车规则。也可直接用 `CodeLanguage(tokenizer = Some(tokenizer))` |
| `grammar.close()` | 宿主在最后一份文档解除引用后释放编译好的正则。替换语法先编译新版本，成功后再切换，加载失败保留旧版本 |

对 `let x /* A` 和 `中 */ var` 两行，第一行的 `let` 占 `[0,3)`，注释从字节 6 起延续到下一行。第二行 `中 */` 占 `[0,6)`，`var` 占 `[7,10)`。删掉第一行的 `/*` 后，下一行从普通状态重新扫描。仅更换右侧视图的主题时，两行都无须重新扫描。

### 2.2 可承诺的格式范围

| 阶段 | 内容 | 边界 |
| --- | --- | --- |
| 首版 | `scopeName`、有序 `patterns`、`repository`、`include` 的 `#规则` / `$self` / 已登记的 `scope` 或 `scope#规则`、`match`、`begin/end`、`name/contentName`、静态 `captures`、`beginCaptures`、`endCaptures`、`applyEndPatternLast` | 捕获组号含 0。定界符使用 `name`，正文另叠 `contentName`。两端各自的捕获表优先，缺省时使用 `captures`，未参与匹配的组不输出。未解析的引用、影响匹配的未知规则或未支持的正则在加载时报告 |
| 兼容扩展 | XML plist 形式的 `.tmLanguage`、嵌套 repository、`$base`、动态 `end` 反向引用、`begin/while`、捕获再着色、注入和嵌入语言 | XML 与 JSON 生成同一规则图。按真实语法样本逐项加入。动态结束符须保存对应捕获文本，不能只保存规则编号 |
| 分开评审 | `.tmTheme`、完整 scope selector、VS Code 扩展包发现、语言编辑配置 | 不从语法文件推断缩进、自动闭合、快捷键或命令 |

**正则兼容是第一项可行性验证。** [vscode-textmate](https://github.com/microsoft/vscode-textmate) 使用 Oniguruma 方言，现有 [`scoop.regex`](https://github.com/scoop-lang/scoop/blob/main/docs/specs/SCOOP-REGEX-SPEC.md) 使用 PCRE2，索引按 Unicode 标量计。两者即使都能编译某个表达式，语义也可能不同。首版只承诺经过差分测试的共同子集，包括字面量、常用字符类、分组、选择、量词、行首尾和词边界。`\G`、`\A`、`\z`、子程序调用及引擎专有选项先明确报出所在规则。禁止静默跳过规则或改写整个正则。

加载器也会拒绝动态名称、反向引用、内联选项、命名组和字符类交集等写法。具体检查见[正则兼容范围](../extensions/scoop.textmate/src/dialect.scoop)。若目标语法大量依赖方言差异，需要先验证可维护的原生兼容引擎。[原 Oniguruma 仓库](https://github.com/kkos/oniguruma) 已归档，当前实现不引入该依赖。

以下样本来自 VS Code `1.100.0` 的 JSON 语法。表中记录了原始文件的第一处加载错误。宿主可根据 `GrammarException.source`、`path` 和 `detail` 定位，加载失败时继续使用旧语言。第三方语法文件仅用于外部对照。

| 语法 | 上游版本与许可 | 加载结果 |
| --- | --- | --- |
| [Diff](https://github.com/microsoft/vscode/blob/1.100.0/extensions/diff/syntaxes/diff.tmLanguage.json) | [0593bb7](https://github.com/textmate/diff.tmbundle/commit/0593bb775eab1824af97ef2172fd38822abd97d7) · [TextMate Bundle License](https://github.com/microsoft/vscode/blob/1.100.0/extensions/diff/cgmanifest.json) | 加载成功。文件头、变更区块、增删行、中文和 emoji 共 21 行，40 个区间与参考结果一致 |
| [INI](https://github.com/microsoft/vscode/blob/1.100.0/extensions/ini/syntaxes/ini.tmLanguage.json) | [2af0cbb](https://github.com/textmate/ini.tmbundle/commit/2af0cbb0704940f967152616f2f1ff0aae6287a6) · [TextMate Bundle License](https://github.com/microsoft/vscode/blob/1.100.0/extensions/ini/cgmanifest.json) | `patterns[0].end` 的 `(?!\G)` 使用了 `\G` |
| [Rust](https://github.com/microsoft/vscode/blob/1.100.0/extensions/rust/syntaxes/rust.tmLanguage.json) | [0.6.1 · 268fd42](https://github.com/dustypomerleau/rust-syntax/commit/268fd42cfd4aa96a6ed9024a2850d17d6cd2dc7b) · [MIT](https://github.com/microsoft/vscode/blob/1.100.0/extensions/rust/cgmanifest.json) | `patterns[1].patterns` 在 `match` 下又定义了子规则 |
| [Shell](https://github.com/microsoft/vscode/blob/1.100.0/extensions/shellscript/syntaxes/shell-unix-bash.tmLanguage.json) | [1.8.7 · 35020b0](https://github.com/jeff-hykin/better-shell-syntax/commit/35020b0bd79a90d3b262b4c13a8bb0b33adc1f45) · [MIT](https://github.com/microsoft/vscode/blob/1.100.0/extensions/shellscript/cgmanifest.json) | `repository.alias_statement.beginCaptures.2.patterns` 需要对捕获内容再着色 |

### 2.3 扫描、复用和主题

1. 编译时把引用解析成规则边，保留声明顺序。一个模式可以递归包含自身，例如嵌套注释。展开 `include` 时防止在同一入口无限展开，实际消耗分隔符后的递归仍可进入下一层。
2. 每次用完整逻辑行加一个虚拟 LF 进行匹配，保留行首语义。虚拟 LF 只影响状态，不进入输出。取起点最靠前的候选，同起点按规则顺序。当前层的 `end` 默认优先，`applyEndPatternLast` 打开时排在子规则之后。先压入 `begin` 的作用域，结束时仅弹出匹配的那层。
3. 零宽匹配可以改变状态。若同一位置回到同一配置或同一规则未消耗文本又递归入栈，终止该循环并报告规则路径，保留已消费的区间。不把空区间传给编辑器。捕获组叠在父作用域上，按端点切分，相邻且栈相同的区间合并。
4. 正则匹配的标量索引经本行的标量到字节映射转出，裁去虚拟 LF。交给 [`CodeTokenizer`](../src/extensions/tokens.scoop) 的区间须有序、不重叠、非空、在完整 Unicode 标量边界上。普通未着色文本可以留空隙。
5. `CodeTokenState.same` 比较语法实例、首行状态和决定后续匹配的持续规则栈。将来若使用动态结束符，也比较其实际内容。增量重算和后续行复用交给现有 `TokenCache`。热换语法或类别映射时替换 `document.language`，使原缓存失效。

底层保留完整作用域。适配库根据宿主给出的作用域前缀表从内到外映射到类别，同一层取最长的点分段前缀。默认映射到 [`CodeEditorTheme`](../src/view/theme.scoop) 已有的 `keyword`、`comment`、`string`、`number`、`literal`、`type` 和 `annotation`。无法识别的作用域继承外层类别，仍无匹配时沿用正文样式。字符串和注释内的细分类别保留 `string.` / `comment.` 前缀，使[括号匹配](../src/extensions/brackets.scoop)跳过这些区间。内置主题按类别精确查找，默认只输出基础类别，自定义细分类别需要显式配色。

文档级 token 中不放颜色。两个视图可分别选择深浅主题。编辑器当前只传入当前行和入口状态，首版不需要修改核心 API。遇到不能加载的语法，宿主保留旧语言或使用纯文本，显示第一条具体的加载诊断。

## 3. LSP 客户端

### 3.1 传输与会话

以 [LSP 3.17](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.17/specification/) 的 stdio 和 [JSON-RPC 2.0](https://www.jsonrpc.org/specification) 为首版互操作基线。`scoop.lsp` 是新的客户端库，`scoop-lsp` 是已有的语言服务器进程。编辑器不链接编译器 Rust crate。

| 对象 | 所有者和生存期 | 接口 |
| --- | --- | --- |
| [`LspClient`](../extensions/scoop.lsp/src/client.scoop) | 宿主工作区持有。按工作区、服务器命令和配置复用，允许多个文件共用一个进程 | `start(command, post, rootUri, preferred, onLog)` 自动启动并握手。自定义传输用 `LspClient(write)` 和 `initialize`。正常关闭用 `shutdown`，中止用 `close` |
| [`LspRequest<T>`](../extensions/scoop.lsp/src/request.scoop) | 一次请求，保存请求 ID、完成结果和取消入口。服务器返回错误、进程退出时也会完成 | `hover`、`definition`、`completion` 等返回请求句柄。`onComplete` 接收成功值或 `LspError`。`cancel()` 发送 `$/cancelRequest` 并在本地结束请求 |
| [`LspDocument`](../extensions/scoop.ui.editor.lsp/src/document.scoop) | 同一客户端中，一份 URI 对应一份 `CodeDocument`。宿主持有，最后一个视图关闭后文档仍可使用 | `open(client, uri, languageId, document)`、`saved()`、`refreshFolds()`、`close()` |
| [`LspEditor`](../extensions/scoop.ui.editor.lsp/src/editor.scoop) | 每个 `CodeEditorState` 各一个。拥有动作、当前请求和弹层，随视图或文档绑定关闭 | `attach(binding, state, openLocation)`、`showHover()`、`goToDefinition()`、`complete()`、`acceptCompletion()`、`dismiss()`、`close()` |

- 宿主以可执行文件路径和参数数组提供命令，例如 `scoop-lsp --stdio`。使用 `scoop.platform` 的 `Command.spawn` 和三个独立管道。专用读取端按 ASCII 头、空行、`Content-Length` 指定的 UTF-8 **字节数**组帧，覆盖半包和连续消息。写入端串行提交完整帧。持续读取 stderr 供宿主记录，避免日志堵塞。协议库不依赖 UI 事件循环。
- `initialize` 返回后按协商能力发送 `initialized` 并打开文档。只声明已实现的客户端能力。普通请求依 ID 匹配响应，允许乱序完成。请求和通知分开处理，未知请求返回方法不存在，未知通知忽略。取消与应答可能交叉，接收端仍要丢弃已过时的结果。
- 从读写线程回到窗口所属线程时，由适配库使用 `ApplicationProxy.post` 或宿主已有的投递入口。跨线程只传递不可变的协议数据。管道 I/O、等待进程和等待服务器应答均不阻塞窗口线程。
- 文件关闭时先解除订阅、取消视图请求、撤销本来源装饰，再按能力发 `didClose`。会话正常退出走 `shutdown` 应答后发 `exit` 并回收进程。异常断开使旧请求失效，编辑仍可继续。若宿主重启，重新握手，按最新快照发送 `didOpen`，不重放断开期间的编辑历史。

在窗口线程上创建客户端和绑定。下面的 `proxy` 为 `ApplicationProxy`，`rootUri` 和 `uri` 由宿主提供，`left` 和 `right` 共享 `document`。完整的启动和退出流程见[组合示例](../extensions/scoop.ui.editor.lsp/examples/language/src/session.scoop)。

```scoop
val client = LspClient.start(
    LspCommand("scoop-lsp", ["--stdio"]),
    proxy.lspDispatcher(),
    rootUri = Some(rootUri)
)
val binding = LspDocument.open(client, uri, "scoop", document)
val first = LspEditor.attach(binding, left)
val second = LspEditor.attach(binding, right)
```

`post` 按顺序把任务排入宿主线程，返回值表示是否接收。窗口适配器使用 `ApplicationProxy.lspDispatcher()`。自定义传输在读取完整消息时调用 `client.delivery(message)`，再把返回的函数投递到所属线程。这样客户端能区分接收时刻与界面应用时刻。`LspFrameReader` 和 `encodeLspFrame` 可单独用于字节流。

`shutdown()` 返回异步请求，宿主应继续处理回调。stdio 子进程超过 5 秒未应答关闭请求时，后台线程会终止进程。收到正常应答后发送 `exit`，给子进程 2 秒退出。`join()` 等待后台线程并回收线程资源，只能在会话关闭且窗口事件循环不再需要处理回调后调用。纯协议宿主可以用 `bind(uri, listener)` 取得 [`LspFile`](../extensions/scoop.lsp/src/files.scoop)，自行提供文档内容并接收诊断。

### 3.2 文档、版本与位置

宿主传入规范化的 URI、语言 ID 和实际项目根。打开同一 URI 的第二个视图复用已有绑定。若同一会话下该 URI 已绑定不同文档，返回冲突给宿主。文档另存为新 URI 或切换语言 ID 时，关闭旧绑定，再创建新绑定。

文档绑定保存上次排入发送队列的 [`CodeSnapshot`](../src/document/document.scoop) 及对应的协议版本。编辑器版本是 `Long`，LSP 文档版本是整数。为每个 URI 在会话内分配递增的协议版本，重开也不复用旧值。撤销、重做照常前进。请求还记录会话、文档绑定和发起时的快照版本。视图请求另外记录选择或悬停位置，关闭视图、切换目标或发出更新请求后，旧响应不能重新打开面板。

[协议位置](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.17/specification/#position)按零基逻辑行及协商的编码单位表示。首版声明 `utf-8`、`utf-16`，优先 UTF-8，服务器未说明时用 UTF-16。UTF-8 列直接对应 [`CodePosition.column`](../src/document/coordinates.scoop)。UTF-16 只扫描目标行并按码元计数，可缓存同一快照下已转换的行。视觉折行、制表符宽度、折叠和行内提示都不改变协议位置。

| 文本 `A🙂中\r\nB` 中的位置 | 文档字节偏移 | UTF-8 行、列 | UTF-16 行、列 |
| --- | ---: | --- | --- |
| `🙂` 前 | 1 | (0, 1) | (0, 1) |
| `中` 前 | 5 | (0, 5) | (0, 3) |
| 行尾，CR 前 | 8 | (0, 8) | (0, 4) |
| `B` 前 | 10 | (1, 0) | (1, 0) |

字节 9 位于 CR 和 LF 之间，不能独立表示成 LSP 位置。发送前检查端点转换后能否还原原始偏移。接收时按协议把超出行尾的列收至行尾，拒绝落在 UTF-8 标量或 UTF-16 代理对中间的位置。响应中的无效编辑整批拒绝，避免部分写入。

### 3.3 同步与回写

1. **打开。** 先在窗口线程取得快照并订阅一次 `CodeDocument.onChange`。在服务器要求时发送 `didOpen`。握手未结束时只记最新快照，打开后再接受该文档的语言请求。
2. **变更。** 每次 [`CodeDocumentChange`](../src/edit/mapping.scoop) 对应一个新版本和至多一条 `didChange`。`None` 不发变更，`Full` 发新快照全文，`Incremental` 从旧快照转换 `changes[].oldRange`，新文本取 `CodeChange.text`。发送队列保证文档请求排在对应的更新之后。
3. **编辑顺序。** 编辑器一批编辑共享旧版本，[LSP 的一次通知](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.17/specification/#textDocument_didChange)则依次应用各项变更。互不相接的范围按旧起点从后往前发送，前面的坐标保持有效。相接或同起点的变更合并为覆盖旧范围的一项，替换内容从新快照相应的合并范围读取。端点拆开 CRLF、旧版本不连续或无法正确表达时，改发从服务器上次已知快照开头到末尾的单次范围替换，仍遵守增量协议。
4. **保存与恢复。** 仅宿主确认保存成功并且服务器要求时发送 `didSave`。依据 `includeText` 决定是否带全文。服务器失联后恢复走新会话，旧进程的响应不能写入新会话。

例如在 `a🙂b` 同时把 `a` 改成 `aa`、`b` 改成 `c`，两项旧字节区间为 `[0,1)` 和 `[5,6)`。协商 UTF-16 时先替换第 0 行的 `[3,4)`，再替换 `[0,1)`，得到 `aa🙂c`。若把原范围从前向后发，第二次替换将落在代理对中间。

**服务器下发的编辑方向相反。** 同一响应内的 `TextEdit` 都针对发起请求时的快照。一次性转换全部坐标，合并同一点的有序插入，检查剩余范围不交叉。当前视图仍可写且版本一致时，只调用一次 [`executeEdits(expectedVersion, edits)`](../src/view/state.scoop)，保留一次撤销和正常的文档通知。返回 `Stale`、`ReadOnly`、`Busy` 或 `Invalid` 时不自动重试，也不额外手工发送一条变更。先只接受单文档纯文本编辑。跨文件 `WorkspaceEdit`、资源改名与创建需要宿主确认文档归属、保存策略和失败处理后再设计。

### 3.4 结果归属与界面

| 能力 | 接入方式和过期处理 |
| --- | --- |
| 诊断 | 每份绑定建立唯一的 [`document.diagnostics(owner)`](../src/extensions/diagnostics.scoop)。`publishDiagnostics` 按 URI 和版本整批替换，空数组只清空该来源。映射严重性、范围和消息，在窗口线程调用 `set(expectedVersion, values)`。保留原始诊断供后续操作使用 |
| 悬停 | 首版由动作显式触发，取当前光标，使用 `addContentWidget` 显示纯文本。仅接受同一视图、同一目标、同一版本的返回。已有诊断提示优先，首版不增加第二个鼠标悬停计时器 |
| 定义跳转 | 同文档使用 `setSelections` 和 `revealRange`。其他 URI 交给宿主打开，按目标文件的快照转换位置。多个结果交给宿主选择，不自动打开全部 |
| 补全 | `lsp.complete` 请求纯文本、单光标建议。输入法组合期间不接受建议。无 `textEdit` 时替换选区或光标之前的词前缀。主编辑和附加导入编辑合并成一笔事务。忽略片段、带命令的建议和双范围替换 |
| 折叠、行内提示和 CodeLens | `binding.refreshFolds()` 选择 LSP 作为文档[折叠范围](../src/extensions/fold_ranges.scoop)的单一提供方，保留手动折叠。视图调用 [`refreshHints(range)` 与 `refreshLenses(run)`](../extensions/scoop.ui.editor.lsp/src/annotations.scoop) 按需获取。支持 `codeLens/resolve` 时等待同一版本的解析结果再更新。点击后仅调用宿主传入的处理函数 |

[诊断消息的版本可省略](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.17/specification/#textDocument_publishDiagnostics)。带版本时只接收与当前绑定匹配的结果。没有版本时，仅在当前文档打开、变更已排入发送队列且收到通知至应用期间本地版本未改变时展示，下一次编辑清除这批结果。此时无法证明服务器分析的是当前文本，不能据此直接应用修复。关闭后丢弃该 URI 后续通知，不能清掉同一文档其他来源的诊断。

## 4. 交付顺序与验收

| 顺序 | 最小可运行结果 | 必测用例 |
| --- | --- | --- |
| 1 · 兼容性验证 | 在纯文本环境对照参考语法，并与实际 `scoop-lsp --stdio` 握手。先根据语法样本决定正则引擎 | JSON 中转义、Unicode 捕获、跨行状态、递归引用、零宽循环和不支持规则的错误路径。协议头拆包、粘包、中文与 emoji 字节长度、编码协商、退出回收 |
| 2 · 本地着色 | 两个 TextMate 库和一个双视图示例，不依赖服务器 | 在中文和 CRLF 文本中修改块注释边界，逐行比对增量与全量结果。检查状态重新一致后未改行的复用、括号跳过字符串、换主题和加载失败时保留旧语言 |
| 3 · 语言服务 | 两个 LSP 库接入 Scoop，打通打开、增量修改、诊断、显式悬停、跳转与关闭 | 模拟服务器记录一份文档两个视图只打开一次。乱序应答、取消后迟到、重开同 URI、撤销重做、CRLF 分拆、代理对中间、两处同时修改、子进程退出。用真实服务器验证错误出现和修正后清空 |
| 4 · 组合编辑 | 组合示例中保留本地着色，加入纯文本补全、折叠与按需扩展 | 补全与自动导入一次撤销。只读及过期编辑不写入。关闭一个视图不影响另一个，关闭服务器后主题、基础编辑与本地诊断仍工作 |

每个 Cone 使用自己的 `scoop.test` 用例。纯语法、协议编解码和坐标换算不启动窗口。只有实际跨进程、窗口和输入法行为走对应的集成入口。参考引擎用于生成和复核少量测试样本，普通宿主无须安装 Node.js。

### TextMate 首版验证

在 macOS arm64 上用 [`vscode-textmate` 9.4.1](https://www.npmjs.com/package/vscode-textmate/v/9.4.1) 和 [`vscode-oniguruma` 2.0.1](https://www.npmjs.com/package/vscode-oniguruma/v/2.0.1) 逐行生成参考结果。每行沿用上行的状态，裁去虚拟换行，按前缀的 UTF-8 字节数换算 UTF-16 偏移，合并相邻同栈区间，比较起止字节和整条作用域栈。Diff、第 2.1 节示例、嵌套注释与捕获、双视图示例共 51 行，107 个区间全部一致。仓库保留了[代表性对照用例](../extensions/scoop.textmate/tests/reference.scoop)和[增量与全量扫描对照](../extensions/scoop.ui.editor.textmate/tests/incremental.scoop)。

### LSP 首版验证

- [协议与进程](../extensions/scoop.lsp/tests)覆盖任意字节处拆包、粘包、UTF-8 消息长度、协商、乱序应答、取消、子进程退出以及启动失败。真实 `scoop-lsp --stdio` 对含中文和 CRLF 的文本发布语法错误，增量修正后发布空诊断。
- [适配库](../extensions/scoop.ui.editor.lsp/tests)验证两个视图只打开一次、同一 URI 重开、重连、无版本诊断在投递期间发生编辑、相邻与分离的批量变更、CRLF 拆分、UTF-16 代理对、只读及过期拒绝、单次撤销和按需解析。
- [组合示例集成测试](../extensions/scoop.ui.editor.lsp/examples/language/tests/live.scoop)在真实 Cone 中对 `greet` 请求悬停和定义，把 `message.charLength` 补全为 `message.byteLength`，从另一视图撤销。关闭客户端后检查本地诊断、着色和普通编辑。
- 已注册的视图动作有 `lsp.hover`、`lsp.definition`、`lsp.complete` 和 `lsp.dismiss`。宿主可自行配置快捷键。跨文件或多个定义交给 `openLocation(locations, encoding)`，由宿主选择目标并在对应快照上调用 `lspRange`。

### 早期协议实验

以下是实现前在 macOS arm64 上与 Scoop 语言服务器交互的结果。

- **能力协商。** 用 Scoop 0.1.0-alpha.3（`8efe3a6de`）启动 `scoop-lsp --stdio`。分别传入 `["utf-8","utf-16"]`、`["utf-16"]` 和省略编码列表，返回 `utf-8`、`utf-16`、`utf-16`。三次均返回增量同步、打开／关闭、保存时不附正文、悬停和以 `.` 触发的补全，并能正常关闭。其余能力按[服务器实际声明](https://github.com/scoop-lang/scoop/blob/8efe3a6de68016df351e22d29d31375db304005c/compiler/lsp/src/initialize.rs)协商。
- **同一行两处增量编辑。** 打开含 CRLF 的文件，第二行为 `public fun sample(): String { val a = "🙂"; return a }`。在同一条 `didChange` 中先将引用改为 `aa`，再将声明改为 `aa`。引用原列号在 UTF-8 下为 53、UTF-16 下为 51。两组 `textDocument/definition` 均跳回第 1 行的 `[34,36)`，验证了倒序和编码换算。

## 5. 后续可选库

以下两项各自有独立使用场景。先用上面的四个库完成端到端示例，再按宿主需要立项。

| 候选库 | 首个使用场景 | 最小边界与验收 |
| --- | --- | --- |
| `scoop.ui.editor.languageconfig` | 给已有 TextMate 语法配套导入 [VS Code 语言配置](https://code.visualstudio.com/api/language-extensions/language-configuration-guide) | 读取 `language-configuration.json` 的注释、括号、自动闭合和包围符，生成 [`CodeLanguage`](../src/edit/language.scoop)，接受宿主提供的着色器。遇到无法表达的 `notIn` 或正则条件要报告，不能扩大为无条件闭合。用注释切换、选区包围、不同语言切换验证 |
| `scoop.ui.editor.snippets` | 宿主手动插入代码片段，后续让 LSP 补全复用同一套[占位符语义](https://code.visualstudio.com/docs/editing/userdefinedsnippets#_tabstops) | 先支持有默认值的占位符、同编号联动、Tab 和 Shift+Tab、最终位置 `$0`。会话属于发起视图。片段插入一次撤销，其他视图的冲突编辑结束会话。实现完成前，客户端不声明 `snippetSupport` |
