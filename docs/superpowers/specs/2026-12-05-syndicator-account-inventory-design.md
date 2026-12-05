# Syndicator 账号库存补充源设计

## 目标

让炼金经营助手在任意角色登录时，可只读取得本账号其他角色由 Syndicator 缓存的背包与个人银行物品 ID、数量；它只补充离线角色库存，不替代已验证的本项目快照。

## 数据边界

- 只读取游戏内已加载的 `Syndicator.API`；不读写 Baganator 或 Syndicator 的 SavedVariables，也不修改第三方插件。
- 入口为 `GetAllCharacters()` 与 `GetByCharacterFullName()`；缓存槽位中的 `itemID`、`itemCount` 被归并为物品 ID 到数量的映射。
- 仅接受角色条目中的 `bags`、`bank`、`bankTabs` 容器。邮件、装备、虚空仓库、公会银行、拍卖行与账号银行不在本轮范围内。
- 这是一项本地账号功能：Syndicator 的账户级 SavedVariables 已限定角色集合；插件不会传输或同步数据。

## 合并与归属

- 本项目的 GUID 快照为权威来源。Syndicator 结果只用于尚无本项目快照的角色/来源，绝不与权威快照逐项相加。
- Syndicator 用“角色全名”作键，不能可靠映射至 GUID。因此它保存为 `syndicator_cache` 补充记录，并显示角色全名、来源及采集时间；不伪造 GUID。
- 角色存在本项目同名快照时，界面应优先显示本项目快照，并标记 Syndicator 数据为被抑制的备用来源。

## 失败处理与验收

- 未安装、未加载、API 缺失、数据为空或结构不符时返回明确状态，不改动既有库存快照。
- 第一轮命令仅报告角色数、容器可用性、四项测试物品的缓存数量；不把缓存写入经营计算。
- 与 Baganator 的跨角色界面人工核对一名离线角色的背包与个人银行后，才讨论将诊断结果持久化为补充快照。
