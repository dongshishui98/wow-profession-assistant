## AlchemyAdvisor 原型

此原型只在玩家打开拍卖行后执行 `/alchemyadvisor scan`，按顺序查询冬刺草（3819）、修补药水（250946）、火焰花（4625）和铅瓶（3372）。它只写入自身账户级 `AlchemyAdvisorDB`；不读取或改写 Auctionator、`Auctionator: Price History & Trends`、`WuxianCommerce` 或板条箱网页工具的数据。

## 当前限制

- 尚未安装到游戏客户端；安装前必须先退出游戏并完成代码审查。
- 只处理现代拍卖行的商品结果事件。
- 不购买、上架、取消、模拟点击、读取内存、后台循环扫描或自动重试。
- 每项查询有一次性 5 秒超时保护；超时只会推进下一项或结束本轮，不会自动重试或循环扫描。

## 真机测试前检查

1. 备份现有 AddOns 与 SavedVariables。
2. 确认 Auctionator、`Auctionator: Price History & Trends` 和板条箱工具正常。
3. 只在用户明确同意后，将整个 `AlchemyAdvisor` 目录复制进无限客户端的 `Interface\\AddOns`。

## 离线 CSV 导出

阶段二工具只读取明确指定的 `AlchemyAdvisor.lua`，不会读取 Auctionator、`Auctionator: Price History & Trends`、`WuxianCommerce` 或其他 SavedVariables 文件，也不会执行输入中的 Lua 文本。

```powershell
py -3 tools/export_alchemy_snapshots.py --source "D:\\path\\to\\AlchemyAdvisor.lua" --output-dir "C:\\Users\\Administrator\\Documents\\Obsidian Vault\\游戏\\魔兽世界：无限\\07-炼金经营决策助手\\data"
```

成功时生成 `alchemy_advisor_latest.csv`（当前四项快照）和 `alchemy_advisor_history.csv`（去重历史）。默认写入 `client=wow-infinite`、`market=unknown`；可用 `--client` 与 `--market` 显式覆盖。导入失败时不会产生或覆盖 CSV。

## 初版利润计算

在完成四项导入后，使用最新快照计算修补药水的材料成本、默认 5% 拍卖行手续费、税后利润和利润率：

```powershell
py -3 tools/calculate_alchemy_profit.py --input-dir "C:\path\to\data"
```

结果写入 `alchemy_profit_latest.csv`，并保留四项输入单价和费率以供复算。当前初版仍使用拍卖行铅瓶价；商人固定价格来源将作为后续独立功能实现。
