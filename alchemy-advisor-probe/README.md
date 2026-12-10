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
/alchemyadvisorprobe panel
```

`prices` 显示的是 Auctionator 最近扫描形成的缓存最低单位价、年龄和精确命中状态，不是本插件新发起的拍卖行查询。它不会交易，不会读取配方或库存，也不会写入第三方插件的数据。

`syndicatorinventory` 只读列出 Syndicator 已缓存的角色背包和个人银行中四项测试物品的数量。它不会写入本插件库存快照、不会将数量并入经营计算，也不会修改 Syndicator 或 Baganator 的数据。

`inventorylink` 把当前角色的 GUID 与 Syndicator 当前角色名显式关联，写入本插件自己的账号级数据；主号和小号各登录后各执行一次。`inventorypreview` 按“本项目快照优先、缺失来源才用已关联 Syndicator 缓存”显示只读合并预览，绝不相加，也不进入利润或采购计算。

`materialgap` 基于已关联角色的合并库存建立账号材料池，以制作 1 瓶修补药水为例显示冬刺草、火焰花和铅瓶的需求、可用数量与采购缺口。它只读本插件快照和 Syndicator 缓存，不扫描背包或银行，不会修改利润、价格或采购数据。

`panel` 打开炼金经营决策助手。默认显示“仅已学”：只列出本账号任一角色已记录在炼金术配方快照中的配方。点击顶部筛选按钮可切换为“全部配方”，列表由 AlaTradeSkill 当前加载的配方目录读取；因此 AlaTradeSkill 更新后重新登录或 `/reload` 即会使用新的目录。

全部配方中的未学条目以暗红色和“未学”标识，仍可查看材料、账号库存、缺口与价格，但不能创建 Auctionator 临时购物清单。未学条目只显示能明确匹配的配方来源；当前版本没有可靠来源数据时显示“该版本暂无来源数据”，不会猜测掉落、商人或任务来源。已有配方继续使用“搜索拍卖行”创建或替换 `AlchemyAdvisor` 临时清单，不影响用户自己的 Auctionator 清单。

配方行显示游戏客户端提供的产物图标、税后售价、税后利润和利润率。价格数据不完整时对应数值显示 `--`，不会把未知价格当作零；在“全部配方”中，账号尚未学会的配方行以半透明方式显示。

## 资产页价格图表

资产页图表默认显示最近 7 天，右上角按钮可切换为最近 3 个月。绿色实线是本插件自己的扫描历史：只有“专业加工助手”收到 Auctionator **完整扫描成功**事件后才会记录最低一口价。灰色虚线是 Auctionator 已有的本地历史，仅作为只读参考；若 Auctionator 的内部历史接口、数据库键或字段发生变化，参考层会静默隐藏，不影响绿色主图。

绿色主线反映完整扫描最低一口价；灰色参考线为 Auctionator 可用历史价格参考（通常优先最低价，缺失时可使用其可用历史字段），不是成交价。将鼠标悬停在图表绘图区可查看最近有效点的精确时刻、价格和来源；绿色点还会标记原始扫描或周均类型。

图表数据不会写回 Auctionator。灰色参考层不会混入本插件的历史，也不参与资产估值或趋势计算；资产估值仍只使用本次可读取的 Auctionator 缓存最低价及本插件保存的历史价。
