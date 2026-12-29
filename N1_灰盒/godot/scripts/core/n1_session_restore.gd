extends RefCounted
## N1 会话恢复入口（M2，lead 建立）：把「从快照重建 N1LiveSession」这一核心恢复动作收在 core 层。
## 背景：readmodel 目录受 W2-05 只读红线守卫扫描（from_snapshot 属 rule_write 词表）；会话装配工厂
## (readmodel/n1_session_factory.gd) 的组合根需要恢复已接线会话，故恢复入口放 core，工厂只调用本入口。
## 只做内存重建与校验，不读写文件、不提交治理意图；UI 与 readmodel 投影不得直接调用。
const N1LiveSession = preload("res://godot/scripts/core/n1_live_session.gd")


## 从 N1 快照字典重建会话（等价于 N1LiveSession.from_snapshot）；返回 {ok, session, ...}。
static func restore_session(snapshot: Dictionary, config: Dictionary) -> Dictionary:
	return N1LiveSession.from_snapshot(snapshot, config)
