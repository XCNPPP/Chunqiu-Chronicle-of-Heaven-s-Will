# assets · 正式版素材目录（大战略方向）

> **修订提示（2026-12-26）**：正式版美术已改为 **2D 可缩放活地图 / 2D 美术**（见 [`../正式版规划/06_定案修订_AI时代放置大战略.md`](../正式版规划/06_定案修订_AI时代放置大战略.md)）；下列 3D 地形/模型条目不再执行，只作废稿。UI、立绘、奇观/异象插画与 2D 动效方向仍可参考。
>
本目录是《天意纪：春秋》升级为 **AI 代理型大战略模拟经营游戏** 的素材骨架。当前 v0.2 年度原型仍可运行；正式版是 **3D/2.5D 活地图 + 2D 青铜时代美术界面 + 深度 AI 治理模拟**，不是文字向小游戏。完整规范见 [`../正式版规划/02_素材目录规范.md`](../正式版规划/02_素材目录规范.md)。

## 目录约定（新版）

### 世界与地图

- `world/map/{base,layers,routes}/`：高度图/地表遮罩、国势/资源/控制力图层、道路/水路/关隘数据。地图数据 ID 必须与 `data/maps/` 一致。
- `world/settlements/`：城邑轮廓、田区、城墙、码头等布局数据。
- `models/terrain/`：地形 kit、树/草、岩石、河岸、作物、牧草。
- `models/buildings/{agriculture,civic,infrastructure,military,mining,pasture,workshop}/`：按系统分类的建筑与工程 3D 资产（含等级与施工阶段）。
- `models/props/`：车辆、农具、粮堆、木料、矿车、旌旗、祭器、家具等。
- `models/units/` 与 `sprites/units/`：兵卒/车兵/舟师模型与军队图标/兵牌。
- `models/characters/`：朝堂场景用 3D 角色（可选）。
- `sprites/buildings/`、`sprites/people/`：2D 建筑图标与群众小像。

### 美术与界面

- `art/ui/`：完整信息型 UI（地图图层开关、国势仪表盘、执政台、奏报、表格、图表、百科、朝堂）；`common/` `icons/` `logo/` `overlays/` `charts/` `council/` `encyclopedia/`。
- `art/portraits/` 与 `art/characters/`：国君/重臣/使节/将帅立绘、表情差分与设定稿。
- `art/illustrations/`：纪事插画、大事件、结局、加载图。
- `art/council/`：朝堂/听政/托梦场景背景与合成元件。
- `art/backgrounds/{title,divination,court,report,endings}/`：旧版通用背景（继续可用作占位/保留）。
- `art/fx/{wulong,divination,transitions}/`：乌龙黑龙、龟卜与转场 2D 特效。
- `art/map/`：舆图装饰、图章、边框与手绘地图元素。

### 声音与特效

- `audio/bgm/`、`audio/ambience/`：乐曲与四季/地貌/场景环境声。
- `audio/sfx/`、`audio/ui/`、`audio/voice/`：世界音效、界面音效与可选配音。
- `fx/world/`、`fx/weather/`、`fx/battle/`：引擎内世界/天气/战场特效素材。
- `shaders/`：地表、季节、积雪、水、雾、地图重建等着色器。

### 数据与规范

- `data/goods/`：粮食品种、畜种、矿产、器具与军工物品。
- `data/buildings/`：建筑/设施/工程的规则定义。
- `data/policies/`：税役、土地、人口、官制、军事、外交等政策工具。
- `data/production/`：配方、工序、工期与投入产出。
- `data/technologies/`、`data/officials/`、`data/characters/`：技艺知识、官僚体系、国君与人物。
- `data/demography/`、`data/military/`、`data/diplomacy/`：人口、军制、外交。
- `data/maps/`、`data/scenarios/`、`data/events/`、`data/localization/`、`data/tutorial/`：地图、剧本、事件、本地化与引导。
- `fonts/`：允许商用嵌入/开源字体及许可证副本。
- `reference/{moodboard,history,art}/`：情绪板、历史/考古/地理考订资料（不进发布包）。
- `licenses/` 与 `asset_manifest.csv`：来源、作者、许可、生成/制作记录；上线资产必须有登记。

## 重要规则

1. 运行期文件名统一**小写 ASCII snake_case**；不用中文、空格、括号；显示名放数据表/本地化。
2. 大模型 GGUF 不放这里：模型由 LM Studio/Ollama 放在用户目录管理；项目通过 OpenAI 兼容/本地 API 接入。
3. 不把未授权的影视/动漫/游戏图、字体、音乐、真人肖像或直接照搬的现有游戏角色放进发布素材；文物/历史参考需标注来源与许可。
4. 每件上线资产都应在 `asset_manifest.csv` 登记来源、许可、作者与状态；缺失记录的资产不得进发布包。
5. 先做风格样张/情绪板经确认，再批量生产；v0.2 旧占位素材保留但不得当最终美术标准。
6. 本目录只放资产；规则、系统、数据字段说明以 `../正式版规划/` 下新版文档为准。旧版文字向规划已归档，不再作为素材依据。
