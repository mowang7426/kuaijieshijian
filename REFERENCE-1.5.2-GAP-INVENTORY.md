# 快捷时间胶囊 1.5.2 静态功能缺口

> 对照：参考包 1.5.2（`com.zhuifeng.dateinfo`）与独立重写版 **0.2.9 基线**，不是后续实现进度表。只做静态比对，未安装或执行参考二进制。

证据分级：**[P]** 设置 plist 明文及其声明的默认值/交互；**[S]** 二进制常量、字符串或符号；**[R]** 重写版源码。字符串存在不等于接口可用、数据准确或执行路径已验证；[P] 的说明文字也不是运行时测试。优先级是本次实现建议，不是原包默认顺序。日志、打赏与授权不纳入复刻目标。

## 优先级总表

| 优先级 | 功能 | 参考包键/入口及证据 | 0.2.9 基线缺口 |
| --- | --- | --- | --- |
| P0 | 九项设备信息模块 | [S] `ChargingInfoEnabled`、`BatteryInfoEnabled`、`BluetoothBatteryEnabled`、`CPUInfoEnabled`、`MemoryInfoEnabled`、`StorageInfoEnabled`、`ThermalInfoEnabled`、`NetworkIPInfoEnabled`、`UptimeInfoEnabled` | [R] 未实现这些模块的采集、展示与独立开关 |
| P1 | 网速独立开关 | [S] `NetworkSpeedEnabled` | [R] 已有网速采集与显示，没有独立偏好开关 |
| P1 | 两种气泡收起模式 | [P] `BubbleDismissMode`，默认 `0`；`0` 点击外部收起，`1` 上滑气泡收起且外部点击穿透 | [R] 有外侧/关闭按钮、再次点击时间和自动关闭；缺少模式选择、外部穿透模式与上滑收起 |
| P1 | 顶部日期样式 | [P] `HeaderStyleLink`；[S] `HeaderStyle`、“突出时间”/“突出日期” | [R] 顶部布局固定，无样式选择；参考值域、默认值与准确布局未确认 |
| P1 | 更多工具配置页 | [P] `MoreToolsLink`；[S] `DIMoreToolsViewController` | [R] 没有集中选择设备信息模块的页面，可与 P0 一起实现 |
| P2 | 天气数据源选择 | [S] `WeatherSource`、`CaiyunToken`，系统天气/彩云选项、连接测试入口 | [R] 使用 Open-Meteo，无来源选择、彩云 Token 或连接测试 |
| P2 | 城市候选与历史 | [S] `WeatherCity`、`WeatherCityCoord`、`WeatherCityCoordForName`、`WeatherRecentCities`；`DICitySearchViewController`、`DIRecentCitiesCell` | [R] 已有 GeoNames 解析和坐标输入，缺少候选选择页与最近城市历史 |
| P2 | 法定假期倒计时 | [P] `HolidayCountdownEnabled` 默认 `true`，说明最近四个法定假期；[S] 同步接口/缓存常量 | [R] `FestivalEnabled` 是离线节日/纪念日/节气，不提供放假调休安排；应作为独立语义处理 |

## 证据与实现边界

### 设备信息与更多工具（P0/P1）

- [P] `Root.xml:85–116` 的“显示模块”说明列出天气、实时网速、充电、电池、CPU 频率、运行内存、存储空间和设备运行时间，并有 `MoreToolsLink` 入口；**plist 没有逐项声明九项设备模块的默认值**。
- [S] `prefs-constants.txt:10–21` 与 `tweak-constants.txt:55–66` 同时出现天气、网速和九项设备模块键；前者有“已开启 %ld/11”文案，不代表默认开启数量。
- [S] `tweak-constants.txt:8–16、84–114` 有充电功率/方式/实测/电压、电量/健康/温度/循环/电流/容量、蓝牙、CPU、内存、存储、温控、运行、`IP(点按复制)`、“已复制”及 `--` 占位文案。**这些只证明界面字段/配置键的静态存在，不证明设备能返回相应数据。**
- [R] `QTSettings.m` 和 `Root.plist.in` 无上述模块配置；`QTCapsule.m` 只展示既有日期、时间、网速、天气和节日内容。网速实现已有，不应重复开发采集器。

### 气泡交互（P1）

- [P] `Root.xml:51–84` 声明 `BubbleDismissMode=0/1`，默认 `0`。说明文字明确两种模式都可通过上滑气泡或再次点击时间收起；模式 `1` 点击外部不收起且允许正常操作页面。
- [R] `QTCapsule.m` 已有时间轻触、外侧按钮、关闭按钮和 `AutoCloseSeconds`；未见收起模式设置及上滑手势分支。自动关闭是重写版已有功能，不应因增加收起模式而丢失。

### 顶部样式（P1）

- [P] `Root.xml:93–104` 为 `HeaderStyleLink` / `openHeaderStyle:`。
- [S] `prefs-constants.txt:4–9` 有 `HeaderStyle`、“突出时间”、“突出日期”；`prefs-nm.txt:169–170` 有 `DIHeaderStyleViewController`。可确认样式选择的静态入口，但不能猜测其数值映射、默认选择或精确视觉。

### 天气来源与城市选择（P2）

- [S] `prefs-constants.txt:64–104` 有城市/坐标/历史键及“当前城市”“常用城市”“搜索结果”“最近选择”；`:103–151` 有 `WeatherSource`、`CaiyunToken`、`weather_apple`、`weather_caiyun`、彩云 v2.6 请求格式与连接测试结果字段。来源默认值未确认。
- [R] `QTWeather.m` 已有 Open-Meteo、GeoNames、CAMS US AQI、坐标输入、城市缓存、错误退避和跨日预报失效；设置已有定时/打开刷新、间隔与未来 0–3 天。缺口是来源选择和城市选择体验，而非“没有天气/城市功能”。
- 系统天气/彩云的数据可用性没有运行时验证；US AQI 与中国 AQI 不应混称。字符串证据不要求重写版照搬原接口或私有实现。

### 节日与法定假期（P2）

- [P] `Root.xml:117–138` 声明最近四个法定假期、分两行、内置基线、后台同步、每月最多检查一次及离线缓存，`HolidayCountdownEnabled` 默认 `true`。
- [S] `tweak-constants.txt` 含 Apple 中国节日 ICS、`api.jiejiariapi.com` 年度接口、`timor.tech` 年度接口，以及 ETag/304、年度数据和缓存相关常量。未验证服务可用性或实际更新频率。
- [R] `QTFestival.m` 提供 80 项离线节日/纪念日/节气，`Root.plist.in` 明确“不代表调休放假安排”。两者不能直接互相替代；新增法定假期功能不应覆盖已有节日列表或把节日当天误当作假期开始。

## 基线已覆盖

[R] 公历/农历、最近节日及展开列表、当前天气、明天起最多三天预报、城市/坐标输入、网速、活动避让、锁屏隐藏、天气刷新方式/间隔、自动关闭，以及独立状态栏时钟 `system`/`flap`/`reel`。本次不把这些重复列为缺失，也不声称已完成设备交互验收。

## 证据文件

参考包解包及文本保存在忽略目录 `.local/reference-152-audit/`：`Root.xml`、`prefs-constants.txt`、`prefs-nm.txt`、`prefs-strings.txt`、`tweak-constants.txt`。这些是可再生成的本地审计材料，不作为产品依赖。

重写版基线：`Packaging/identity.conf`、`Resources/Root.plist.in`、`Sources/QTSettings.m`、`Sources/QTCapsule.m`、`Sources/QTWeather.m`、`Sources/QTNetworkMeter.m`、`Sources/QTFestival.m`。本次只新增本文，不修改产品实现。
