# W3-02 地力夹取与亩数取整

来源：[`w3_02_fertility_clamp_and_rounding.json`](w3_02_fertility_clamp_and_rounding.json)。所有收获均真实走 Session `harvest` 事务；夹具仅把初始地块地力设为合法边界值，不改表。

| 用例 | 初地力 | 播种亩/地块亩 | 耗地 | 连作扣 | 养地加 | raw_after | after | clamp | 实收后地块地力 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| millet_full_at_fertility_0 | 0 | 160/160 | 5 | 0 | 0 | -5 | 0 | +5 | 0 |
| millet_full_at_fertility_1 | 1 | 160/160 | 5 | 0 | 0 | -4 | 0 | +4 | 0 |
| soybean_full_at_fertility_99 | 99 | 160/160 | 1 | 0 | 4 | 102 | 100 | -2 | 100 |
| soybean_full_at_fertility_100 | 100 | 160/160 | 1 | 0 | 4 | 103 | 100 | -3 | 100 |
| millet_partial_80_of_160 | 84 | 80/160 | 3 | 0 | 0 | 81 | 81 | +0 | 81 |

- 0/1 边界：整块粟耗地5、无连作，raw 为 -5/-4，夹到 0，并分别记录 clamp +5/+4。
- 99/100 边界：整块菽耗地1、养地4，raw 102/103，夹到 100，记录 clamp -2/-3。
- 部分亩 80/160：耗地 ceil(5×80/160)=3，连作0，raw 84→81；产量用 `potential_output_per_mu × 80`，不是 ×160。
- 肥力不变量：始终 0..100；夹取调整与 raw_after 闭合（raw+clamp=after）。
