# AlchemyAdvisorProbe

仅用于阶段 4 数据源准入测试。当前版本检查 Auctionator 与 AlaTradeSkill 是否已加载，并只读显示 Auctionator 缓存价格。

## 命令

游戏内输入：

```text
/alchemyadvisorprobe sources
/alchemyadvisorprobe prices
```

`prices` 显示的是 Auctionator 最近扫描形成的缓存最低单位价、年龄和精确命中状态，不是本插件新发起的拍卖行查询。它不会交易，不会读取配方或库存，也不会写入第三方插件的数据。
