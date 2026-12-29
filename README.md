# ReelCheck · 逐帧交付检查

**收到七张渲染图，就能拼出七帧动画吗？**  如果编号是 `2, 3, 7, 4, 3, 1, 6`，第 3 帧有两份，第 5 帧却没到。核对文件总数会漏掉这两个问题。

ReelCheck 是用 MoonBit 编写的离线序列检查工具。第一版核心可以核对乱序清单、合并连续缺口、计数重复项，并保留区间外的记录。输入和结果都可以留在本机。当前仓库没有客户内容、用户路径、访问凭据或外部数据依赖。

## 快速验证

安装 [MoonBit 工具链](https://www.moonbitlang.com/download/)，在仓库根目录运行以下命令。

```sh
moon test --target wasm-gc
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

## 可核对的进度

| 阶段 | 当前范围 |
|---|---|
| 01 · 编号核对 | 已实现。含乱序、多份重复、负帧、端点与 2,187 组小集合穷举对照 |
| 02 · 分镜交接 | 计划支持多个镜头、全局拼接检查和可复制的补帧清单 |
| 03 · 本地工具 | 计划支持清单模式和本地 PNG 帧头检查，提供自动退出码与结构化报告 |

详细目标、场景和验收方法见 [项目申报书](PROPOSAL.md)。编号齐全只说明清单满足范围约束，无法证明画面内容正确或文件完整。

## English

Offline render-sequence preflight in MoonBit. The first milestone compresses missing frame ranges, counts duplicates and retains stray frame IDs without expanding the expected timeline. Run `moon test --target wasm-gc` to check the examples, signed endpoints and an exhaustive small-domain oracle.

## 来源

原创开源项目，代码、测试与文字使用 AI 辅助开发，示例由程序构造。项目采用 [MIT 许可证](LICENSE)。
