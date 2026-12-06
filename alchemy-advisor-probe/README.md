# AlchemyAdvisorProbe

仅用于阶段 4 数据源准入测试。当前版本检查 Auctionator 与 AlaTradeSkill 是否已加载，并只读显示 Auctionator 缓存价格与 Syndicator 的本账号角色库存缓存。

## 命令

游戏内输入：

```text
/alchemyadvisorprobe sources
/alchemyadvisorprobe prices
/alchemyadvisorprobe syndicatorinventory
/alchemyadvisorprobe inventorylink
/alchemyadvisorprobe inventorypreview
/alchemyadvisorprobe materialgap
```

`prices` 显示的是 Auctionator 最近扫描形成的缓存最低单位价、年龄和精确命中状态，不是本插件新发起的拍卖行查询。它不会交易，不会读取配方或库存，也不会写入第三方插件的数据。

`syndicatorinventory` 只读列出 Syndicator 已缓存的角色背包和个人银行中四项测试物品的数量。它不会写入本插件库存快照、不会将数量并入经营计算，也不会修改 Syndicator 或 Baganator 的数据。

`inventorylink` 把当前角色的 GUID 与 Syndicator 当前角色名显式关联，写入本插件自己的账号级数据；主号和小号各登录后各执行一次。`inventorypreview` 按“本项目快照优先、缺失来源才用已关联 Syndicator 缓存”显示只读合并预览，绝不相加，也不进入利润或采购计算。

`materialgap` 基于已关联角色的合并库存建立账号材料池，以制作 1 瓶修补药水为例显示冬刺草、火焰花和铅瓶的需求、可用数量与采购缺口。它只读本插件快照和 Syndicator 缓存，不扫描背包或银行，不会修改利润、价格或采购数据。
