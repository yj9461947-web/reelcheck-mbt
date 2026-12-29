# ReelCheck · 逐帧交付检查

**收到七张渲染图，就能拼出七帧动画吗？**  如果编号是 `2, 3, 7, 4, 3, 1, 6`，第 3 帧有两份，第 5 帧却没到。核对文件总数会漏掉这两个问题。

ReelCheck 是用 MoonBit 编写的离线序列检查工具。它能核对单镜文件，也能区分跨镜头的剪辑空档、重叠和需补渲的源帧。输入和结果都可以留在本机。当前仓库没有客户内容、用户路径、访问凭据或外部数据依赖。

## 用命令行检查本机交付

安装 [MoonBit](https://www.moonbitlang.com/download/) 和 Node.js 22.12 或更高版本。无需下载 npm 包。以下命令在仓库根目录执行。已实测 Moon 0.1.20261218、moonc v1.0.0-rc3+59b6157b9、Node.js 24.14.0。

```sh
npm test
moon build --target js
node reelcheck.mjs --help
node reelcheck.mjs plan handoff.json
```

最后一行会输出 JSON，**预期退出码为 1**。[示例](handoff.json)故意保留了第 102 帧的冲突和第 105 帧的空档。把 B 的 `edit_in` 改成 103，另存一份再检查，结果应当是 0。用 `node reelcheck.mjs demo` 可直接查看内置反例。

| 退出码 | 含义 | 怎么处理 |
|---|---|---|
| 0 | 通过当前范围的检查 | 继续核对实际画面 |
| 1 | 检查成功，发现交付缺陷 | 按报告定位责任镜头和源帧 |
| 2 | 请求无效、缺少构建或输入无法读取 | 修正输入并重新运行 |

清单为 UTF-8 JSON。根对象必须包含 `first`、`last`、`shots`，另可指定 `worklist`。每个镜头只允许 `id`、`local_first`、`local_last`、`edit_in`、`frames`。镜头的五个字段都必须提供。帧号为有符号 32 位整数，`expected` 和 `present` 在输出中是十进制字符串。命令行限制为 4 MiB、256 个镜头、总计 200,000 个帧号，每个镜头名最多 128 个 UTF-16 代码单元。

### 给剪辑和渲染员的离线交接单

```sh
node reelcheck.mjs --html demo > cut.html
node reelcheck.mjs --html plan pickup.json > pickup.html
```

在 demo、plan、frames 或 batch 前面加 `--html`。终端输出一个包含时间线和问题表格的中文 HTML 文件，仍沿用 0、1、2 三种退出码。演示和补渲样例均故意返回 1。使用能原样保存 UTF-8 的终端重定向，如 cmd、PowerShell 7.4 或 Bash。不需浏览器扩展，打开后可打印为 PDF。页面不含脚本或联网资源。

时间线上的横条表示剪辑位置。相交和未分配的区间另列，逐帧交付问题可按镜头定位。待处理的编号争议会阻止生成补渲批次。时间线最多画 18 个镜头、每行最多 120 段，明细表各限 120 行，超限有提示。超长片段和重叠特别多时用默认 JSON 获取精确全量记录。报告会含镜头名和文件名，分享前请先检查。

### 怎样把缺口交给渲染员

运行 `node reelcheck.mjs plan pickup.json`。[示例](pickup.json)中 A 镜在预卷段缺 −2 到 0，B 镜缺 51 和 52。清单顶层的可选 `"worklist": {"batch_size":2,"max_jobs":3}` 要求一批至多两帧。输出 3 批共 5 帧。每批均带镜头名、源帧和对应的全片位置。缺口仍在，故退出码仍为 1。检查程序不调用渲染器。

| 镜头 | 源帧 | 全片位置 |
|---|---|---|
| A | −2 至 −1 | 100 至 101 |
| A | 0 | 102 |
| B | 51 至 52 | 106 至 107 |

`batch_size` 必须是 1 至 2,147,483,647，`max_jobs` 为 1 至 100,000。先用 64 位整数算出批次数，超限返回错误，不会返回一份不完整的清单。出现剪辑空档、交叠、越界或源文件重复时，`holds` 列出原因，`jobs` 保持为空。先处理争议，再重新生成清单。只考虑帧号，帧头或像素损坏需另查。

### 收到 PNG 序列时

```sh
node reelcheck.mjs frames DIR 1 120 1280 720 16 2 0
```

将 DIR 换成静止、可信的单镜头文件夹。示例要求第 1–120 帧，1280 × 720、16 位、RGB、非隔行。颜色类型 0、2、3、4、6 分别是灰度、RGB、索引、灰度带透明度、RGBA。末位隔行参数可以省略，默认为 0，Adam7 使用 1。

- 接受 `1.png`、`take_0001.png`、`take.-0001.png` 等末尾为帧号的名字，扩展名大小写不限。目录中所有前缀共享同一条序列。读到无法解析的 PNG 文件名会明确报告。
- 仅读取这一层，最多 20,000 个目录项。跳过非 PNG 文件，不跟随末级符号链接。只读检查，不修改或删除输入。目录在扫描中可能被其他程序写入，请在交付完成后运行。
- 每张只读前 33 字节，验证签名、IHDR 长度、类型、CRC 与格式约束。读到的编号文件即使帧头损坏，也会计入 `coverage`，另记入 `failures`。请同时查看两处。此检查不解压像素，不验证后续块，无法发现所有截断、黑帧或重复画面。
- Node.js 处理目录和读取。MoonBit 完成帧号、剪辑、帧头和报告判定。依据 [PNG 规范](https://www.w3.org/TR/png-3/) 和 [MoonBit 导出接口](https://docs.moonbitlang.com/en/stable/language/attributes.html)。

### 紧贴编号的帧名前缀

有的渲染器导出 `P0001.png`。默认规则只接受单独的帧号或用点、下划线分隔的编号，因此不会将 `take12.png` 猜成第 12 帧。确定命名规则后可以指定精确前缀。

```sh
node reelcheck.mjs --prefix P frames preview 1 24 640 360 16 2
node reelcheck.mjs --html --prefix P batch ROOT roster.json 640 360 16 2 > review.html
```

前缀按大小写精确匹配，首字符为英文字母，总长 1 至 32 个字符，其余可用英文字母、数字、短横线或下划线。去掉前缀后要求有符号或无符号的十进制帧号，加 PNG 扩展名。负号表示负帧，正帧省略加号。以短横线结尾的前缀会消耗该短横线，例如指定 `F-` 后 `F-1.png` 表示第 1 帧，`F--1.png` 表示第 −1 帧。

同目录其他 PNG 仍会报告名称不符。比如指定 `P`，`p2.png` 会报错，不能把它当作第 2 帧补缺。多目录模式对所有镜头使用同一个前缀。HTML 开关放在前缀开关前面。

### 一次核对多个实拍或渲染文件夹

```sh
node reelcheck.mjs batch ROOT roster.json 1280 720 16 2
```

[镜头表](roster.json)写明每个镜头占据的全片位置。`ROOT/A` 和 `ROOT/B` 是同级目录。两者分别收齐 `1.png`、`2.png` 和 `3.png` 才符合这个样例。实际文件名按单镜模式解析。删除 B 的第 2 帧副本会在 `timeline.repairs` 中指出 B 的局部 2 对应全片 104。如果 A 的某张图片位深不对，会在 `folders` 中逐文件列出。退出码同时考虑编号、剪辑和每个文件的帧头。

- 使用独立的 `batch` 模式时，`frames` 必须是空数组。程序从目录取帧号，忽略未列入镜头表的其他子目录。输出按剪辑顺序排列。此模式不接受 `worklist`，请先处理帧头错误。
- 镜头名必须是 1 至 48 位 ASCII 字母、数字、下划线或短横线，首位为字母或数字。禁止 Windows 设备名、仅大小写不同的同名镜头、链接目录和路径片段。镜头名要与实际目录项逐字一致。
- 目录项上限对根目录和每个镜头目录单独计算。全批最多 60,000 个 PNG 目录项。单个目录缺失、无法访问或合计超限返回 2，避免把未完成的扫描当成交付清单。请只在自己信任且无人写入的目录上运行。

## 从补渲单跳到剪辑时间

渲染场次可能从第 501 帧起，剪辑却把这段放在全片第 124 帧。补第 503 帧时，剪辑师应该跳到全片第 126 帧。下面的 `origin` 表示播放器显示 `00:00:00:00` 时的全片帧号。取 100 为起点、25 fps 时，两者相差 26 帧。

```moonbit
let label = @reelcheck.relative_timecode(126, 100, 25).unwrap()
assert_eq(label, "00:00:01:01")
let edit_frame = @reelcheck.frame_at_timecode(label, 100, 25).unwrap()
assert_eq(edit_frame, 126)
```

传入补渲单的 `edit.first` 或 `edit.last` 可定位缺口两端。这里按整数 24、25、30、48、50 或 60 fps 计算相对时间，保留前导负号，不在 24 小时回绕。暂不支持 23.976、29.97 等分数帧率和丢帧时间码，请勿取整代入。磁盘文件夹的扫描报告继续以准确帧号为准。

遇到秒数越界、帧号超过帧率、负零、额外空格、超过标准两位的前导小时零或还原结果超出 Int32 时，逆转换返回错误。只有大于等于 100 小时时才扩展小时字段。

## 单独验证 MoonBit 核心

安装 [MoonBit 工具链](https://www.moonbitlang.com/download/)，在仓库根目录运行以下命令。

```sh
moon test --target wasm-gc
moon test --target js
```

下例可直接作为包外测试放进 `coverage_test.mbt`。在另一个包中使用时需在 `moon.pkg` 中导入 `yj9461947-web/reelcheck`。

```mbt
test "seven files, one hole" {
  let c = @reelcheck.audit_frames(1, 7, [2, 3, 7, 4, 3, 1, 6]).unwrap()
  assert_eq(c.present, 6L)
  assert_eq(c.ranges(), "5")
  assert_true(c.repeated == [{ frame: 3, count: 2 }])
  assert_false(c.is_clean())
}
```

## 核心约定

- 两端都包含。首号大于尾号返回错误，允许负帧预卷。
- `expected` 是指定区间的帧数。为避免端点溢出，长度和游标使用 64 位整数。
- `present` 只统计区间内的不同帧号。`repeated` 给出重复帧及其出现总次数。`outside` 保留区间外的每一条输入。
- `missing` 按升序给出互不相邻的闭区间。单帧缺口显示成一个数字。
- 输入数组保持原顺序。按实际收到的 n 个编号复制、排序并扫描。最坏时间 O(n log n)，额外空间 O(n)，不会按预期帧数展开分配数组。

## 两个镜头都齐了，会漏掉哪一帧？

镜头 A 和 B 各有三张，局部都从 1 编号。A 在第 100 帧开拍，B 在第 102 帧接上。在闭区间 100–105 内，第 102 帧被占了两次，105 反而没有镜头。

```mbt
test "cut handoff" {
  let r = @reelcheck.audit_timeline(100, 105, [
    { id: "A", local_first: 1, local_last: 3, edit_in: 100, frames: [2,3,1] },
    { id: "B", local_first: 1, local_last: 3, edit_in: 102, frames: [1,2,3] },
  ]).unwrap()
  assert_true(r.gaps == [{ first: 105, last: 105 }])
  assert_true(r.overlaps == [{ a: "A", b: "B", edit: { first: 102, last: 102 } }])
  assert_true(r.repairs.is_empty())
}
```

| 操作 | 剪辑表 | 需要补渲 |
|---|---|---|
| 两镜起点分别为 100、102 | 第 102 帧重叠，105 无人负责 | 无 |
| 将 B 的起点改为 103 | 连续 | 无 |
| 再拿掉 B 的局部第 2 帧 | 仍连续 | B 的第 2 帧，对应全片第 104 帧 |

`gaps` 是剪辑表中的空档，`overruns` 是超出指定范围的片段。`overlaps` 列出所有相交镜头对，包含指定范围之外的冲突。`repairs` 为每段待补渲区间同时给出源帧号和全片帧号。每个镜头内的重复与越界输入见 `shots[i].coverage`。镜头按剪辑起点、标识符排序。标识符区分大小写，不能为空、重复或两边留空。时间线超出有符号 32 位帧号范围时显式报错。

设有 s 个镜头，第 i 镜有 nᵢ 条输入，共输出 k 对重叠。先排序再维护仍与当前起点相交的镜头，时间 O(s log s + Σ nᵢ log(nᵢ + 1) + k)。长镜头和嵌套镜头不会漏报。若所有镜头互相重叠，输出本身会达到二次规模。全部样例见 [ledger_test.mbt](ledger_test.mbt)。

## 可核对的进度

| 阶段 | 当前范围 |
|---|---|
| 01 · 编号核对 | 已实现。含乱序、多份重复、负帧、端点与 2,187 组小集合穷举对照 |
| 02 · 分镜交接 | 已实现。3,375 份三镜头排布逐帧对照，另测超大跨度和负帧 |
| 03 · 本地工具 | 已实现。清单、目录与帧头检查，含退出码与 JSON 报告。见 [端到端测试](cli_test.mjs) |
| 04 · 离线交接 | 已实现。批量盘点、精确前缀、中文打印页、补渲任务与阻断原因 |
| 05 · 时间定位 | 已实现。支持六种整数帧率和可选原点。[查看往返与边界测试](timecode_test.mbt) |

详细目标、场景和验收方法见 [项目申报书](PROPOSAL.md)。编号齐全只说明清单满足范围约束，无法证明画面内容正确或文件完整。

## English

The library converts signed edit-frame addresses to relative timecodes and back at 24, 25, 30, 48, 50 and 60 fps. Supply the frame displayed as zero. Hours do not wrap. Fractional rates and drop-frame labels are out of scope.

For compact filenames like P0001.png, pass --prefix P before frames or batch. A mismatching PNG is reported as a defect and cannot fill a gap.

Prefix any CLI subcommand with `--html` to produce a printable, offline Chinese report instead of JSON. Exit codes are unchanged. Tables disclose display truncation. Keep filenames private.

Offline render-sequence preflight in MoonBit. Audit per-shot files and editorial continuity independently. Identify overlapping takes, unassigned slots, cut overruns and exact source-to-edit repair ranges, without allocating a dense timeline. Run `moon test --target wasm-gc` to check the examples, signed endpoints and an exhaustive small-domain oracle.

## 来源

原创开源项目，代码、测试与文字使用 AI 辅助开发，示例由程序构造。项目采用 [MIT 许可证](LICENSE)。
