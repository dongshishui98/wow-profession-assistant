## 炼金经营决策助手：两物品手动采集原型设计

## 目标

提供一个与现有 Auctionator、`Auctionator: Price History & Trends`、`WuxianCommerce` 和网页板条箱工具完全独立的 WoW AddOn 原型。玩家在拍卖行主动发出一次命令后，插件只采集冬刺草和修补药水的当前市场快照，并将结果保存在自己的账户级 SavedVariables 中。

## 非目标

- 不读取或修改 Auctionator、趋势扩展、`WuxianCommerce` 或任一第三方插件的变量和源码。
- 不购买、上架、取消拍卖、模拟点击、读取内存、注入客户端或后台循环扫描。
- 不解析 SavedVariables、导出文件、连接网页工具、计算配方成本或显示利润。
- 不进行全服、分页或模糊搜索；每次命令最多查询这两个预定义物品。

## 用户流程

1. 玩家正常打开拍卖行。
2. 玩家输入 `/alchemyadvisor scan`。
3. 插件确认拍卖行已打开且现代拍卖 API 可用；否则向聊天框说明未开始的原因。
4. 插件依次查询冬刺草和修补药水，等待对应结果事件。
5. 每种物品成功、无结果或超时后，插件将一条快照写入 `AlchemyAdvisorDB`，并继续下一项。
6. 两项均结束后，插件输出汇总。玩家退出游戏或执行 `/reload` 后，客户端会将账户级数据正常落盘。

## 数据模型

插件 `.toc` 只声明一个账户级变量：`AlchemyAdvisorDB`。首次使用时建立以下稳定结构：

```lua
AlchemyAdvisorDB = {
  schema_version = 1,
  snapshots = {
    [item_id] = {
      item_id = 0,
      item_name = "",
      collected_at = 0,
      source = "C_AuctionHouse",
      status = "ok", -- ok | empty | unavailable | timeout | api_error
      unit_price_copper = nil,
      available_quantity = nil,
      error_message = nil,
    },
  },
}
```

`snapshots` 只保留每个目标物品的最新一次采集结果。该选择使原型可预测、体积小，并为下一阶段改为追加历史记录保留 schema 迁移入口。

## 物品配置

目标清单是不可由命令修改的常量，包含物品名称与物品 ID。实现前必须在无限正式客户端的物品链接或 `/dump` 中确认两个精确 ID；不得根据名称在拍卖行做模糊检索。ID 未确认时，命令应报告配置错误并拒绝发起查询。

## 采集与状态机

- 命令开始时建立固定长度为 2 的队列，并拒绝并发的第二次 `/alchemyadvisor scan`。
- 对每个目标物品先构造 `C_AuctionHouse.MakeItemKey(itemID)`；成功后只调用一次 `SendSearchQuery`。
- 插件只接受与当前等待物品匹配的 `ITEM_SEARCH_RESULTS_UPDATED` 或 `COMMODITY_SEARCH_RESULTS_UPDATED` 事件。
- 收到结果后，读取返回行，计算最低有效单位铜价和可用数量；若无行，写入 `empty`。
- 单项等待超过保守超时时间即写入 `timeout`，继续下一项；不会自动重试。
- `AUCTION_HOUSE_CLOSED` 或 API 缺失时停止未完成队列，为未完成项写入可解释状态，不再调用 API。

## 兼容与安全边界

无限正式客户端上已观察到 `C_AuctionHouse` 被现有插件使用，但其确切限流与物品分类需真机验证。原型只支持该现代 API；不实现旧 `QueryAuctionItems` 回退，因为回退会扩大 API 差异和误查询风险。所有查询仅在拍卖行窗口显示时触发，并且没有计时器调度下一轮采集。

## 可观察性

聊天框消息必须包含：开始、每项成功/空结果/失败、拒绝原因、总完成状态。消息不输出账户路径、角色名、账号标识或完整内部错误堆栈。

## 测试与验收

纯 Lua 单元测试覆盖以下行为：

1. 初始数据库建立为 schema v1，且不覆盖已有快照。
2. 给定商品结果时，写入最低单位价和总可用数量。
3. 无结果时写入 `empty`，不复用旧价格。
4. API 缺失、拍卖行关闭、请求异常和超时分别写入可解释状态，并且不发出后续查询。
5. 同一时间第二次 scan 命令被拒绝，第一轮完成后可再次开始。

真机验收由玩家执行：打开拍卖行、运行命令、确认仅有两次查询和两条结果；退出或 `/reload` 后检查 `AlchemyAdvisor.lua` 位于账户级 SavedVariables 目录；换角色后再次加载，确认 `AlchemyAdvisorDB` 可见。

## 文件边界

新文件只放在当前工作区的独立目录 `alchemy-advisor/`：插件 `.toc`、Lua 源码、测试和简短安装说明。除本目录和本规格/计划文档外，不修改任何文件。安装到游戏客户端目录是后续由用户明确同意后才执行的独立动作。
