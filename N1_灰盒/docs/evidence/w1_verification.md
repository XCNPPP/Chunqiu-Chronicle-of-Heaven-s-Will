# W1 验收证据（2026-12-26）

> 环境：Windows；Godot `4.7.2.stable.official.ed1daf0bf`；工程根 `D:\AI做游戏\春秋战略游戏\N1_灰盒`；分支 `n1-greybox`。

## 1. 自动测试

```powershell
$godot = 'D:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'
& $godot --headless --path 'D:\AI做游戏\春秋战略游戏\N1_灰盒' --script res://tests/run_w1_tests.gd
```

结果：

```text
== W1 合计：223 通过，0 失败 ==
tests_exit=0 boot_exit=0
```

加固覆盖（独立 QA 复审后新增的回归）：

- 事务回滚：阶段失败、处理器返回 `null`、`ok` 非布尔或 `ok=false` 时整日回滚；修复后重跑效果不重复。
- 规则内核：拒绝被篡改的种子/时钟/RNG 派生与状态/域集合/账本回放/未来 tick/伪造失败账本。
- 存档：非法快照不覆盖好档；损坏主档不顶掉旧备份；保留 `.corrupt.json`；拒绝 `CON`/`nul` 等保留槽名。
- schema：bool 不冒充 1/0；`enum`/`const` 严格；未知关键字报错；`minutes.model` 与七字段 tick 必填。
- 第二轮 QA 后：处理器返回空字典 `{}`（含 GDScript 带返回类型时的默认返回值）判违约并回滚；处理器自行推进时钟会被回滚；被拒写入的非法 `value`（String/Array/Dict/NaN/Inf）只写 `requested=null` + 有界 `requested_summary`，坏账本不毒化快照、读档/保存与后续回滚。

## 2. 启动页

```powershell
& $godot --headless --path 'D:\AI做游戏\春秋战略游戏\N1_灰盒' --quit-after 3
```

结果：退出码 0，无报错。非 headless 截图由 `tests/capture_w1_boot.gd` 生成：

![W1 启动自检页](w1_boot.png)

截图 1280×720，显示：14 / 14 份 schema 可读、时钟 -770 年（360 日/年）、写入闸已生效（0 资源/0 标记/0 审计）、独立存档 `user://n1_greybox/`、W1 范围（空年可运行，未做地图/经济/官员/AI 玩法）。

## 3. 空年运行

- 官方配置（注册表为空）× 2 年 = 720 日 × 8 阶段无错误；可在第 3 年到达终局（第 1080 日）。
- 未写任何虚构游戏资源值；W1 启动页不是可玩 Demo。

## 4. 已知边界

- 阶段处理器自身的运行时脚本错误、外部副作用与进程崩溃不在事务回滚范围；带 `-> Dictionary` 返回类型的处理器出错时默认返回 `{}` 会被判违约并回滚，但解释器错误本身仍会打印（详见 `../04_W1_工程与数据契约.md`）。
- 仅完成 W1；W2–W8 未开工，等待用户确认后再继续。
