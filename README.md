# ReelCheck · 逐帧交付检查

**收到七张渲染图，就能拼出七帧动画吗？**  如果编号是 `2, 3, 7, 4, 3, 1, 6`，第 3 帧有两份，第 5 帧却没到。核对文件总数会漏掉这两个问题。

ReelCheck 是用 MoonBit 编写的离线序列检查工具。它能核对单镜文件，也能区分跨镜头的剪辑空档、重叠和需补渲的源帧。输入和结果都可以留在本机。当前仓库没有客户内容、用户路径、访问凭据或外部数据依赖。

## 快速验证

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
| 03 · 本地工具 | 计划支持清单模式和本地 PNG 帧头检查，提供自动退出码与结构化报告 |

详细目标、场景和验收方法见 [项目申报书](PROPOSAL.md)。编号齐全只说明清单满足范围约束，无法证明画面内容正确或文件完整。

## English

Offline render-sequence preflight in MoonBit. Audit per-shot files and editorial continuity independently. Identify overlapping takes, unassigned slots, cut overruns and exact source-to-edit repair ranges, without allocating a dense timeline. Run `moon test --target wasm-gc` to check the examples, signed endpoints and an exhaustive small-domain oracle.

## 来源

原创开源项目，代码、测试与文字使用 AI 辅助开发，示例由程序构造。项目采用 [MIT 许可证](LICENSE)。
