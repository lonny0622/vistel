# Swift 编码、抽象与质量检查规范

| 状态 | 对应源码范围 | 创建日期 | 最后更新 |
| --- | --- | --- | --- |
| 当前工程采用，工具版本由 policy.json 固定 | app、四个 package targets、测试与 Swift 探针 | 2026-12-10 | 2026-12-30 |

<a id="scope"></a>
## 一、适用原则与规则来源

本规范约束代码的可读性、职责和可验证性，与[目录规范](../01-architecture/20261210-source-layout.md)及[业务契约](../03-contracts/20261210-domain-contracts.md)配套。清晰的调用点优先于短名字；先表达业务不变量，再决定用 class、actor、struct 或 protocol。Apple/Swift SDK 协议要求的命名保留，第三方生成代码不得混入手写源码。

命名依据 [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/)，其强调使用处的清楚含义。格式由[官方 swift-format](https://github.com/swiftlang/swift-format/blob/main/Documentation/Configuration.md)执行，规模度量由 [SwiftLint 规则](https://realm.github.io/SwiftLint/rule-directory.html)执行。查阅日期 2026-12-10；本项目阈值是团队约束，不声称是 Swift 官方统一要求。

<a id="naming"></a>
## 二、名称、单位与接口语言

| 对象 | 规则与项目示例 | 避免 |
| --- | --- | --- |
| module/type/protocol | UpperCamelCase；DocumentStore、PixelRect、CapturePort；缩写保持 OCR/ID/URL 习惯 | SP 前缀、ICapture、BaseManager、通用 Data/Info 类型 |
| 函数、变量、属性、enum case | lowerCamelCase；capture、contentRevision、selectedText、permissionLost | getData、doWork、tmp、obj、value1、拼音变量、下划线前缀成员 |
| Bool | is/has/can/should 表含义；isPaused、hasSelection、canUndo | pausedFlag、enable=false 的双重否定 |
| 动作 | 及物动词和参数标签；render(document:purpose:)、saveImage(_:to:) | 一个 handle(action:) 里塞所有业务 switch |
| 无副作用转换 | 明确返回新值；normalized()、clamped(to:) | 名为 update 却只返回副本，名为 get 却写文件 |
| 单位 | 类型封装优先；PixelRect、LogicalPoint，新接口优先 Duration，已有契约保持明确的 monotonicNanos；标量加后缀如 timeoutSeconds | 同一个 rect 混用 point/pixel、毫秒/秒未说明 |
| 集合和 ID | 复数内容名；annotations、windowsByID、DocumentID | list、dict；裸 String 在接口中混作各种 ID |
| 测试 | TypeTests.swift，testCopyFailureKeepsWindowOpen 或 Swift Testing 的对应行为名 | test1、把实现函数名逐个镜像为无行为测试 |

参数标签应让调用语句可读；`_` 只用于读来自然的直接对象、协议要求或数学约定。普通变量不用类型缩写后缀；只有确实需要区分原图像素、屏幕 point 等同数值概念时保留单位。i/j 仅限局部索引；x/y、dx/dy、id/pid 等惯用短名允许，不能由此引入跨层裸标量。

业务常量以名词命名，集中在拥有该规则的值类型；资源上限由 Limits 管理，不把颜色、磁盘路径、重试次数全部堆进 GlobalConstants。ScrollDriver 使用完整的 accessibility 名称，避免 ax 与最短标识符规则冲突；i/j 仅作为局部索引获工具短名豁免，语义用途仍由评审核对。首版不用泛型字典传业务上下文，不用字符串拼 action/state。

<a id="types"></a>
## 三、类型、成员与状态所有权

优先 struct 表达不可变 snapshot、几何、请求与结果；enum 表达互斥状态与有关联的错误原因，避免多个 Bool 组合出非法状态。actor 用于文档/像素仓库等共享可变真相，class 用于 AppKit 对象、系统身份和必须引用共享的生命周期，默认 final。只因“之后可能会有子类”不能建 BaseController。

能用 let 就不用 var，尽量 private/private(set)；默认 internal。只有跨 target 真正使用的符号才 public，禁止为方便测试公开内部实现，测试用 @testable。不依赖实例状态的纯操作才用 static func；class func 仅用于确需可重写的 SDK/继承边界，禁止用静态可变成员模拟全局仓库。计算属性应廉价且无 IO/Task 副作用，较重计算显式作为方法；property observer 不隐藏保存、采集或跨对象状态变更。lazy 只在隔离上下文且确有延迟初始化价值时使用，不当作并发保护。

初始化完成后对象必须可用；failable init/throws init 清楚表达失败，不先构造半初始化对象再四处 setup。应用入口与 SDK 回调所有权需明确，尽量 initializer 注入，不使用服务定位器或任意静态 shared。

一个文件包含一个主要类型与直接服务它的短小 enum/value 类型；主要类型优先与文件同名。系统协议实现可在同文件 extension 分组；确实独立且主体太长时用 `Type+Protocol.swift`，须登记文件。extension 不引入另一份状态，不把同一巨型对象按主题散到十个文件以逃避行数。无相关 API 时不为省文件把四个 service 塞到同一个文件。

顺序通常为嵌套类型/常量、依赖与状态、init/deinit、生命周期入口、业务 API、private helper、协议实现。状态所有权比顺序优先；注释说明为何、单位和 SDK 限制，不逐行翻译代码。跨模块公开 API 与非显然不变量写 /// 文档，包括错误、actor/线程、取消、像素和 lease 责任。

<a id="abstraction"></a>
## 四、函数与合理抽象

函数只完成一个可命名的意图，分开“校验/计算候选/提交/外部副作用”。例如拼接不是在单个函数中采屏、匹配、分配、滚动、刷新 UI；ScrollSession 调度，VerticalAlignment 计算，StitchEngine 提交，controller 展示。小 helper 只有封装稳定概念或减少理解负担才抽取，不能把原来连续的五行分成 step1/step2。

默认先具体实现。出现相同业务规则重复、可替换系统/测试边界，或明确不同实现策略时再引入抽象；不同业务只因有三行相似语法不强行共用。Application 的外部能力 ports 是已明确替换边界，即使首版只有一个实现仍可使用 protocol；纯几何函数不需要同时配 Protocol、Impl、Factory、Manager。

| 发现的变化 | 合理处理 | 不能用来掩盖问题 |
| --- | --- | --- |
| 计算与 IO 混在一个对象 | 将纯计算结果显式返回，外层负责提交和错误恢复 | 提取一个依赖更多全局状态的 helper |
| 参数过多且形成同一概念 | 建带校验的请求/参数值，如 CaptureSelection | Any 字典、任意 Context 或 options Bool 集合 |
| 多处工具仅几何不同 | 一个有类型的 ShapeInteraction/策略 | 逐个复制 ArrowManager、LineManager、RectangleManager |
| 状态由不同生命周期拥有 | 拆出各自 owner，通过事件/快照交接 | 为压行数任意分 extension，仍共享全部字段 |
| 接口巨大、依赖初始化越来越多 | 按调用者所需能力缩窄 ports；重看职责 | 把 10 个服务塞进一个 Dependencies 参数冒充少参数 |

先用 guard 校验和退出无效路径，正常路径靠左；复杂分支用有意义的 enum/policy 表达，不依靠嵌套闭包。循环优先清楚的 for，map/filter 仅做纯转换，不用 forEach 隐藏副作用。闭包捕获明确，持有者负责取消；不为了弱引用而无条件 weak self 导致必要提交静默丢失。

当一个对象依赖超过 5 个独立服务、持有超过 8 个独立可变状态、承担两个不同生命周期或接收不相干的一组事件时，必须检查拆分；这是人工责任检查，不是靠一个参数对象规避。合理例外是拥有统一生命周期的 CompositionRoot 或状态机，但它们仍不得承载算法/IO 内部实现。

<a id="size"></a>
## 五、规模与复杂度门槛

机器权威为 [policy.json](../../config/quality/policy.json)，派生到根 .swiftlint.yml。下面同步生成便于阅读。行数度量依据固定工具版本：function/type body 排除注释和空行；file length 是整个物理文件（含注释/空行），不能通过 minify、删文档或拆 extension 逃避。

<!-- metrics:start -->
| 检查项 | 警告 | 阻断 |
| --- | --- | --- |
| 文件物理行数 | 300 | 500 |
| 函数有效行数 | 40 | 60 |
| 类型有效行数 | 250 | 350 |
| 函数圈复杂度 | 8 | 12 |
| 函数参数数量 | 4 | 6 |
| 类型嵌套 | 2 | 3 |
| 函数嵌套 | 3 | 4 |
<!-- metrics:end -->

固定版本实测表明 SwiftLint 不检查 init 参数数目，因此 initializerParameters 由 SwiftSyntax 按同一参数 error 阈值补查；字段较多的 snapshot/settings 用内聚数据值构造，不把服务依赖塞入参数包。

警告必须在变更说明解释是否拆分及为何保留；错误阻断质量检查。SwiftUI body、计算属性、闭包即使不完全被 function_body_length 覆盖，也按同样意图拆为有名称的 view/helper；不能用超大 body 或闭包绕过。一个 owner 的主类型与同名 extension 合计应在 type 上限内，自动工具对跨文件聚合覆盖有限，评审必须看合计。核心复杂算法可保留内聚实现，但需要窄例外、依据和行为测试，不按函数机械切片。

<a id="concurrency"></a>
## 六、并发、错误与副作用

开发工具链以已核验的 Xcode 27.2 / Swift 6.4.2 为起点，变更工具链同步 policy 与验证证据。产品 target 的 Base.xcconfig 固定 `SWIFT_VERSION = 6.0`、`SWIFT_STRICT_CONCURRENCY = complete`、`SWIFT_TREAT_WARNINGS_AS_ERRORS = YES`，部署目标暂为 `MACOSX_DEPLOYMENT_TARGET = 14.4`；package 使用 `swiftLanguageModes: [.v6]`，不默认把所有 target 隔离到 MainActor。同时固定 SWIFT_DEFAULT_ACTOR_ISOLATION=nonisolated、SWIFT_APPROACHABLE_CONCURRENCY=NO、SWIFT_UPCOMING_FEATURE_NONISOLATED_NONSENDING_BY_DEFAULT=NO，不依赖模板默认值。SwiftPM 每个产品/测试 target 使用 .defaultIsolation(nil)，unsafeFlags 精确为 ["-strict-concurrency=complete", "-warnings-as-errors", "-disable-upcoming-feature", "NonisolatedNonsendingByDefault"]，禁止额外 upcoming/unsafe 设置绕过。该表达已在临时 manifest 和更新的编译探针验证；工程创建后仍由真实有效 build settings 核对。

Swift 6 language mode 与完整并发检查用于所有产品 target；AppKit/SwiftUI、窗口、选字 overlay 用 MainActor，纯算法不能因调用链便利整体标 MainActor。actor 隔离的是状态，不自动防止重入：await 返回后重新核对 token/revision，提交前校验预留预算。actor 内不使用阻塞 wait/semaphore 等待自己或主线程。

每个 Task、stream、observer、timer 都有明确 owner 与终止点。启动任务时记录句柄，取消时清空；取消后晚到结果丢弃并释放 lease，不自动创建新窗口。禁止 fire-and-forget 写磁盘、无限重试和 Task.detached 逃避隔离。确需 detached 的纯计算必须具备 Sendable 输入、取消传播与有界并发，设计说明原因。

禁止生产路径 force unwrap、try!、as!、无解释的 try?、空 catch。用户输入/图片/磁盘/权限错误应返回类型化错误并保留可恢复状态；只有程序员破坏内部不变量才考虑 precondition，并提供可定位信息，不用 fatalError 处理授权失败。取消是正常终结，错误只在边界转换一次，日志用 OSLog 和诊断 ID，不记录 OCR 正文、图像、标题、剪贴板或完整用户路径。

不得用 @unchecked Sendable、nonisolated(unsafe)、@preconcurrency import 或 assumeIsolated 消除告警了事；确有 SDK 桥接必要时限定到一个适配类型，写出谁保护可变状态、调用线程和释放路径，并加针对验证。不会用重复 dispatch 到 main 掩盖已经失效的 session。NSCursor 改变、窗口提示、权限请求、输入投递一律有恢复/清理责任。

<a id="format"></a>
## 七、格式与注释

使用 UTF-8、LF、末尾换行、4 空格缩进，Swift 目标行宽 100；不为满足行宽拆断 URL、字符串或编译器必须的声明。大括号采用 swift-format 输出，import 排序，每条声明单独一行，最多一个连续空行，不使用分号。参数换行、逗号和闭包布局以固定版本工具结果为准，不人工争论另一种排版。

[.editorconfig](../../.editorconfig) 负责通用编辑器配置，[.swift-format](../../.swift-format) 是派生的 Swift 格式权威，SwiftLint 不再运行重复空格/换行规则。长代码示例同样要读得懂，但 Markdown 段落不用按 100 列硬换行。注释可用中文解释业务，符号用英文；不写作者签名、复制 Git 历史或无跟踪的 TODO，未完成约束应在实施主题有位置。

查重不以代码行数为指标；更短但混杂副作用的链式表达式不优先。能让格式工具处理的内容不靠评审逐项纠错。

<a id="quality"></a>
## 八、测试与检查入口

```sh
python3 scripts/check_docs.py
python3 scripts/check_quality.py
python3 scripts/check_quality.py --fix-format
python3 scripts/check_quality.py --self-test
python3 scripts/run_sdk_probe.py
```

check_quality 默认只读，核验派生配置、清单 schema、文件归属/容量、全部条件分支 import 与危险语法、固定格式器/lint、实际 target 依赖和文件成员；不联网、不安装、不扫描旧项目。`--fix-format` 只格式化登记范围中的 Swift。修改清单或门槛后用 `--write-generated` 同步派生文档和配置，随后再次检查。首次准备执行 `python3 scripts/bootstrap_quality.py`，仅下载固定版本并核对 policy.json 记录的 SHA256，保存到已忽略的 local-results/tools。日常检查不联网。SwiftLint 依次从 `SWIFTLINT_BIN`、项目本地缓存或 PATH 获取，版本必须与 policy 一致，缺失/错版直接失败，不静默跳过。

P1 起同时执行 `python3 scripts/check_quality.py --require-production`。它要求最小应用、四个模块测试与共享 scheme，达到必要文件条件后实际运行 SwiftPM、Debug 测试构建、Release 构建和 Debug 宿主测试。检查两个配置的标识、Hardened Runtime 设置，以及生成的 Info.plist 和二进制中的开发诊断参数。两次构建均不签名，分发验签另行执行。阶段增量可以先单独验证当前目标，再记录整包门禁待补项。门禁通过命令行将 Xcode 的产物与中间文件落到仓库的 `local-results/DerivedData.noindex`，避免 Spotlight 把测试包收录为重复应用。测试宿主与开发版共用单实例锁，执行前见[生产检查前提](../06-delivery/20261210-implementation-validation.md#prepush-check)。SDK 探针只做 type-check。 [门禁命令](../../scripts/quality/build/production.py) · [阶段证据](../06-delivery/20261210-implementation-validation.md#p1-01-evidence)

.gitignore 的产物目录按根路径限定，不能用通用 build/ 把 scripts/quality/build 一并忽略。质量命令逐项核对维护输入在 Git tracked + untracked 非忽略集合内，漏入共享副本/提交即失败；.gitignore 本身也进入指纹。

检查记录包含 SHA256 输入文件、工具版本和源码目录清单，报告文件自身不参与自己的输入摘要，避免循环；不能用旧结果代表修改后的输入。

测试按行为与风险编写：几何、候选拒绝不修改原图、历史事务、复制失败保留界面、退出无浮层、schema 错误不覆盖。时钟/捕获/剪贴板用窄 fake；不依赖 sleep 等时序猜测，不测试 private helper 调用次数来锁死实现。变更影响哪个模块，就运行其有意义的测试，不能用数量代替结论。

<a id="exceptions"></a>
## 九、例外与规范更新

窄例外的机器权威为 config/quality/exceptions.json，默认空。每条含 id、path、rule、line、line_sha256、file_sha256、reason、evidence（真实项目文件）、expires_on、cleanup_trigger；未知/过期/重复/未使用项均失败。代码文件变化会使原豁免失效，不能仅凭不变的注释沿用旧豁免。

SwiftLint 只允许单规则 disable:next，上一行注明 SP-EXC-0001 形式的登记 ID，directive 行不能追加 // 或 -- 说明（固定版会把它当无效 rule）；禁止全文件/范围关闭。swift-format 只允许精确的 swift-format-ignore，上一行注明登记 ID；禁止 ignore-file。其他危险语法的例外必须在触发行用行尾注释标出完整登记 ID，例如 `// SP-EXC-0001`，同时匹配规则、位置和文件指纹。已有 SDK 边界可申请窄例外，但不自动提高权限或跳过检查。语法扫描覆盖直接的 @unchecked Sendable、nonisolated(unsafe)、@preconcurrency、assumeIsolated、Task.detached、try?、空 catch、fatalError 和过长 init；不宣称能代替类型检查发现经别名/生成代码隐藏的所有语义路径，这些由真实编译及评审补充。

纯格式变更与业务变化尽量分开，避免看不清实际差异。新增 port、target、目录、公共 API 或超限对象的评审，需要检查调用点、生命周期、依赖方向和异常结果，不能仅根据 lint 是否绿色。机器检查不覆盖设计意图、真实线程使用与所有隐式 SDK 引用，仍需人工核对。维护流程遵循[文档制度](20261210-documentation-policy.md#updates)，同轮同步单一权威与派生结果。

<a id="update-log"></a>
## 十、更新记录

| 日期 | 变更摘要 | 关联模块 / 说明 |
| --- | --- | --- |
| 2026-12-30 | 将构建检查产物移入免索引目录 | 构建检查 |
| 2026-12-30 | 规定危险语法例外在触发行标注完整登记 ID | 静态检查 |
| 2026-12-30 | 说明生产检查中的 Release 编译与产物验证范围 | P7-03 |
| 2026-12-28 | 关联真实构建测试与开发版单实例检查 | 工程核验 |
| 2026-12-10 | 按用户要求建立规范并修正条件导入、屏蔽登记、init 检查、真实构建及证据绑定 | 目录规范；policy.json；现有 Swift SDK 探针 |
