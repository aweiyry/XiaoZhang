<div align="center">

<img src="docs/icon.png" width="120" alt="小账">

# 小账 · XiaoZhang

**一个跑在自己 iPhone 上的记账 App：快、净、数据不出本机。**

SwiftUI + SwiftData · iOS 18+ · 零后端 · 零账号

![platform](https://img.shields.io/badge/iOS-18.0%2B-000?logo=apple&logoColor=white)
![swift](https://img.shields.io/badge/Swift-5.0-F05138?logo=swift&logoColor=white)
![ui](https://img.shields.io/badge/SwiftUI-declarative-1E7BE0)
![storage](https://img.shields.io/badge/SwiftData-local-2F6B4F)
![license](https://img.shields.io/badge/license-MIT-3F5C86)

</div>

---

## 界面预览

<div align="center">
  <img src="docs/screen-home.png" width="180" alt="首页">
  <img src="docs/screen-calendar.png" width="180" alt="明细月历">
  <img src="docs/screen-accounts.png" width="180" alt="账户">
  <img src="docs/screen-stats.png" width="180" alt="统计">
</div>
<p align="center"><sub>首页 · 明细月历 · 账户 · 统计（截图数据为示例，已脱敏）</sub></p>

---

## 这是什么

小账是一个**本地优先**的 iOS 记账 App。全部流水、账户、分类都写进本机 SwiftData 库，不联网、不注册、不上传，连同备份文件也只是落在 App 自己的「文稿」目录里。

交互与视觉参考了国产记账 App 的成熟做法（尤其小星记账），在此之上补了几处自己每天都会用到的功能：

- **双击手机背面 → 自动截屏 → OCR 认金额 → 弹确认面板 → 一键记账**，微信/支付宝付款完不用手输
- **周期记账**能按「全部余额」转出——凌晨把支付宝余额自动归集到银行卡这种，也能记准
- **导入别人的账单**：小星记账官方模板、咔皮记账、台皮记账的导出文件都能直接吃进来，落库前先让你核对账户与分类对照

> 仅作个人自用与学习交流，与小星记账官方无关，也不含任何小星记账的代码或资源。

---

## 功能

### 记账

| | |
|---|---|
| 四类流水 | 支出 / 收入 / 转账 / 退款（退款挂在原支出下，余额加、支出抵减） |
| 自定义键盘 | 两位小数、九位整数，长按删除，手感跟系统键盘一致 |
| 分类 | 一二级分类，25 个一级 + 100+ 二级，左侧选一级、右侧选二级 |
| 标签 | 分组管理，单选 / 多选，随手新建 |
| 账户 | 现金 / 储蓄卡 / 信用 / 网络 / 投资 / 储值 / 虚拟 / 借贷 八类，各有初始余额与配色 |
| 不计入余额 | 单笔流水可以「只在列表里出现，不参与任何账户余额」，补录历史账单时特别有用 |

### 看账

- **明细（月视图）**：月历每格带当日收支小字，左右滑动或点标题切月；本月支出 / 收入 / 结余、记账天数、日均支出、当天结余
- **统计**：六种口径（小类 / 大类 / 标签 / 类型 / 商家 / 账户）环形占比 + 近 6 个月走势 + 环比，点进去看二级三级明细
- **账户**：净资产合计、各账户余额（含转账进出）、账户流水详情
- **搜索**：备注 / 分类 / 标签 / 金额一起搜，结果可直接多选批处理
- **多选批处理**：批量改分类、改账户、移入回收站

### 数据

- **回收站**：软删除，30 天内可还原
- **导出 CSV**：Excel / Numbers / WPS 都能打开
- **导入账单**：小星记账、咔皮记账、台皮记账、通用 CSV（.csv / .xlsx / .xls）
- **备份与恢复**：整库导成一份 JSON 存到「文件」App 里，自动保留最近 6 份

### 自动化

- **双击背面自动记账**（见下）
- **周期记账**：每天 / 每周 / 每月，固定金额或「全部余额」；只在冷启动和回到前台时补记，不占后台、不耗电
- **报销归集**：一笔支出标「待报销 / 已报销」，单独一页看待报销总额
- **借贷**：借入 / 借出、应收应付一览

---

## 双击背面自动记账

```
双击 iPhone 背面
      ↓  系统「快捷指令」
截屏（当前页面）
      ↓  快捷指令动作「小账 · 识别支付截图」
Vision 中文 OCR（本地，不联网）
      ↓
正则 + 版面规则提取：金额 / 收款方 / 支付方式 / 时间
      ↓  App Intents 把文本直接传进 App
底部升起确认面板（预填好，可改）
      ↓  点「保存」
落库
```

几个真实踩过的坑，写在 `Parser/` 里：

1. 快捷指令的「截屏」只有在**快捷指令自己不显示界面**时才截得到当前 App 的画面
2. 银行类 App 有防截屏，截出来是全黑——这种情况只能手动记
3. **不要用 App Group 传数据**，免费签名证书不支持该 capability；用 `AppIntents`（iOS 16+）把 OCR 文本作为参数直接传给 App
4. 同一个支付页会同时出现「实付」「优惠」「余额」多个数字，`AmountLocator` 用位置与语义一起判断该取哪个
5. OCR 只做预填，不做定论——所以确认面板允许改一切

配置步骤见 App 内 **设置 → 自动记账 → 识别设置与自测**。

---

## 自己装一个

### 用现成的包

[Releases](https://github.com/aweiyry/XiaoZhang/releases) 里有打好但**未签名**的 `.ipa`。

iOS 不允许装未签名包，需要自己签：

1. 电脑装 [Sideloadly](https://sideloadly.io/) 或 [AltStore](https://altstore.io/)
2. 数据线连 iPhone，把 `.ipa` 拖进去，填自己的 Apple ID
3. 手机上「设置 → 通用 → VPN 与设备管理」里信任证书

免费 Apple ID 签名的 App **7 天过期**，到期重签即可，**数据不会丢**。

### 自己编译

```bash
git clone https://github.com/aweiyry/XiaoZhang.git
cd XiaoZhang/XiaoZhang
open XiaoZhang.xcodeproj
```

1. 选 `XiaoZhang` target → **Signing & Capabilities** → Team 选自己的 Apple ID
2. Bundle Identifier 改成自己的，比如 `com.你的名字.xiaozhang`
3. 选模拟器或真机，`⌘R`

> 工程用的是 Xcode 16 的同步式分组，往 `Views/`、`Services/` 里丢新 `.swift` 不用手动加引用。

如果工程文件打不开（手写 `project.pbxproj` 的兼容性风险）：新建一个 iOS App 工程叫 `XiaoZhang`，把 `Models`、`Design`、`Views`、`Services`、`Parser`、`Intents` 六个目录和 `XiaoZhangApp.swift` 拖进去，删掉模板自带的 `ContentView.swift`，一样能跑。

---

## 导入账单

支持三种渠道的导出文件，也支持按小星官方模板手工整理的 CSV。

- **小星记账**：直接给它导出的 `.xlsx`。表头按名字找列，前 60 行里扫表头、长度 ≤12 字的单元格才算数据行，所以模板里那堆说明文字不会误判
- **咔皮 / 台皮**：`.xlsx` 直接导入，`tools/convert_kapi.py` 里有一份现成的大类/小类对照表可以改
- **通用 CSV**：列名对得上就行

落库前一定会有一步**对照确认**：源文件里的账户名、分类名映射到 App 里的哪个，可以逐个改、也可以「没有就新建」。确认后才真正写库。

两个细节：

- 小星的「支出」表里带退款金额和退款账户，导入时会顺手补一条退款流水，净额才对得上
- 导入时可以把整批标成**不计入余额**——旧账单补进来是为了看趋势，不该把今天的余额搅乱

---

## 项目结构

```
XiaoZhang/
├── XiaoZhang.xcodeproj/          # 工程文件
├── XiaoZhang/
│   ├── XiaoZhangApp.swift        # 入口，挂 SwiftData 容器
│   ├── Models/
│   │   ├── Models.swift          # Account / Category / Txn / Tag / TagGroup
│   │   ├── Extras.swift          # 报销 / 周期规则 / 借贷
│   │   └── SeedData.swift        # 首次启动写入默认账户与分类
│   ├── Design/
│   │   ├── Theme.swift           # 配色、金额与日期格式化、卡片样式
│   │   ├── Components.swift      # PageTopBar / FormCard / NavRow / Footnote
│   │   └── Visuals.swift         # 封面渐变、环形图、平滑面积走势
│   ├── Views/                    # 30 个页面（首页 / 明细 / 记账 / 统计 / 账户 / 设置…）
│   ├── Services/
│   │   ├── BillImporter.swift    # 导入：表头识别、对照、落库
│   │   ├── SpreadsheetReader.swift # CSV 解析（含 CRLF）
│   │   ├── XLSReader.swift       # 纯 Swift 的 .xls BIFF 读取
│   │   ├── ImportTemplate.swift  # 小星官方模板常量
│   │   ├── OCRService.swift      # Vision 中文识别
│   │   ├── RecurringRunner.swift # 周期记账补记
│   │   └── BackupService.swift   # 整库 JSON 备份 / 恢复 / 轮换
│   ├── Parser/                   # OCR 文本 → 单据（金额定位、去重）
│   └── Intents/                  # App Intents，快捷指令入口
└── tools/
    ├── build_ipa.sh              # 在无 CoreSimulator 的 macOS 虚拟机上打未签名 ipa
    ├── convert_kapi.py           # 咔皮导出 → 小星模板 CSV
    └── make_icon.py              # 4× 超采样生成全套 App 图标
```

---

## 一些实现上的取舍

**外键用 UUID，不用 SwiftData 关系。** `Txn` 里存 `accountID` / `categoryID` / `targetAccountID`，关系由内存字典维护。原因是 `@Relationship` 的 inverse 配置在模型频繁变动时迁移很容易出事，而改名、归档都不该断开引用。

**每个页面只遍历一次库。** 月历 42 格、统计六种口径、账户余额表这些页面，早期实现是每格 / 每口径各查一次全库，425ms 起步。现在改成进页面时一次遍历出快照（`ledgerData` / `statsData` / `balanceMap`…），同一份数据喂给所有子视图，4.9ms。

**金额格式化不新建 formatter。** 静态复用 `NumberFormatter`，千元以下直接拼字符串，顺带修掉了 `12.999 → 12.00` 的进位 bug。

**新字段一律带默认值。** SwiftData 的轻量迁移只认这个，加可选类型或默认值就不会逼用户重建库。

**周期记账不预生成未来流水。** 只存规则，到点再算。改规则、暂停、删除都不用回头清理一堆空账。补记上限 240 笔/规则，防止把开始日填成去年时刷爆库。

---

## 已知限制

- 只适配**竖屏 iPhone**，没做 iPad 与横屏布局
- 免费签名 7 天过期；免费证书不支持推送、App Group、iCloud
- 银行类 App 防截屏，自动记账对它们无效
- **多币种不做换算**：净资产只累计人民币账户，外币账户在列表里标币种、并在封面下方注明未计入
- 多账本、应用锁（Face ID）、记账提醒、主题色切换还没做——设置页里点得到的地方会提示「在后续版本补上」

---

## 更新日志

见 [CHANGELOG.md](CHANGELOG.md)。

## License

[MIT](LICENSE)
