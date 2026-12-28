# W3-02 种子 strict vs 自动缩播

来源：[`w3_02_seed_strict_vs_shrink.json`](w3_02_seed_strict_vs_shrink.json)；由真实 Session `sow` 事务采集。

- 低库存夹具：岐西仅剩粟种 **800 合**（合法前期用种后的状态，12000 合初态仅被夹具降为 800 以示真实消耗，不改表/不借种）。请求整块 160 亩，每畦用种 6 合。
- `strict=true`：整笔拒绝，`INSUFFICIENT_SEED`；规范化快照逐字不变，账本/游标/幂等键不变。
- 默认 `strict=false`：自动缩到 **133 亩**（floor(800/6)），短播 **27 亩 = 162 合**，实用种 **798 合**，余额 **2 合**。
- 不足一亩（5 合<6 合）：默认缩到 0 亩被拒 `NO_AFFORDABLE_AREA`，`strict=true` 被拒 `INSUFFICIENT_SEED`，二者均无状态变化。
- 其它种子、渭北种子库和常规粮仓不被触碰；后续 W3-04 接管正式仓粮/种子预留。
