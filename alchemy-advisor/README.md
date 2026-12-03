## AlchemyAdvisor 原型

此原型只在玩家打开拍卖行后执行 `/alchemyadvisor scan`，按顺序查询冬刺草（3819）和修补药水（250946）。它只写入自身账户级 `AlchemyAdvisorDB`；不读取或改写 Auctionator、`Auctionator: Price History & Trends`、`WuxianCommerce` 或板条箱网页工具的数据。

## 当前限制

- 尚未安装到游戏客户端；安装前必须先退出游戏并完成代码审查。
- 只处理现代拍卖行的商品结果事件。
- 不购买、上架、取消、模拟点击、读取内存、后台循环扫描或自动重试。
- 每项查询有一次性 5 秒超时保护；超时只会推进下一项或结束本轮，不会自动重试或循环扫描。

## 真机测试前检查

1. 备份现有 AddOns 与 SavedVariables。
2. 确认 Auctionator、`Auctionator: Price History & Trends` 和板条箱工具正常。
3. 只在用户明确同意后，将整个 `AlchemyAdvisor` 目录复制进无限客户端的 `Interface\\AddOns`。
