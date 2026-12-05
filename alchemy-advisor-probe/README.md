# AlchemyAdvisorProbe

仅用于阶段 4 数据源准入测试。当前版本检查 Auctionator 与 AlaTradeSkill 是否已加载，并只读显示 Auctionator 缓存价格与 Syndicator 的本账号角色库存缓存。

## 命令

游戏内输入：

```text
/alchemyadvisorprobe sources
/alchemyadvisorprobe prices
/alchemyadvisorprobe syndicatorinventory
```

`prices` 显示的是 Auctionator 最近扫描形成的缓存最低单位价、年龄和精确命中状态，不是本插件新发起的拍卖行查询。它不会交易，不会读取配方或库存，也不会写入第三方插件的数据。

`syndicatorinventory` 只读列出 Syndicator 已缓存的角色背包和个人银行中四项测试物品的数量。它不会写入本插件库存快照、不会将数量并入经营计算，也不会修改 Syndicator 或 Baganator 的数据。
