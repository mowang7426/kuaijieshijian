# 快捷时间 · 节日版

独立 Objective-C 重写：点击状态栏时间弹出并排的公历与农历日期、秒钟、网速、当前天气、最多未来三天天气与中国节日倒计时。默认显示最近一项，点击该行展开可滚动的 80 项节日、纪念日与二十四节气。不是原作者版本，不使用原包代码、图标、打赏链接。不是全球所有节日，倒计时不表示调休放假。

## 构建与安装

- 工作区由 apelin-project.json 的 `external.script` 调用 `Tools/build.sh`。
- 只用 `apelin_project_build` 制作包；不要直接运行脚本制作 .deb，也不要把包复制进项目。
- 由已准备的 clang/SDK、ldid、lipo、dpkg-deb 构建；不需要 Theos/make。
- roothide：arm64e；rootless：arm64 + arm64e，lipo 合并。安装路径由构建的 APELIN_PREFIX 决定，不固化随机 jbroot。
- debug 已验证两种目标可构建。发布要先检查元数据、永久包名、作者与版本，再分别构建 release。
- 用户要求今后每次版本更新必须递增版本号：打包更新前修改 Packaging/identity.conf 的版本，不复用上次更新版本；同一次更新的不同 bootstrap 与 debug/release 使用一致版本。
- 包身份集中于 Packaging/identity.conf。用户已确认永久 Package ID `com.mowang.quicktimefestival`，偏好域同名，设置 bundle ID 为 `com.mowang.quicktimefestival.preferences`；debug/release 保持一致，不再自行变更。
- 原包 `com.zhuifeng.dateinfo` 与重写版都占用时间点击区域，因此明确声明冲突；若原包已安装，请用户自行在包管理器卸载，不自动删除或覆盖。
- 安装使用 `apelin_package_install`，激活使用 `apelin_package_confirm_loaded` 并 `respring:true`、target SpringBoard。只证明加载不证明行为。

## 代码

- Sources/Tweak.m：MSHookMessageEx hook SpringBoard 启动与状态栏前景 layoutSubviews，构造函数写 ApelinLoaded 标记。
- Sources/QTCapsule.m：真实状态栏窗口上的限定时间热区轻触手势；打开时才显示透明非 key overlay，包含天气与可展开节日列表。每次打开按 AutoCloseSeconds 计时，默认30秒，可输入0至86400的整数秒数，0关闭自动关闭；使用单调时钟避免系统时间变化影响计时。只在解锁且时间标签可见时允许显示。锁屏有意不显示。实际触摸与自动关闭仍须设备验收，不能由离屏测试推断。
- Sources/QTSettings.* 与 Resources/Root.plist.in：独立 PreferenceLoader 设置；自动关闭时间范围、输入格式和默认回退由 QTNormalizeAutoCloseSeconds 校验，渐变颜色由 QTNormalizeHexColor 校验，状态栏时钟字号限制16至24pt、默认20pt。
- Tests/AutoCloseTests.m：使用 `clang -arch arm64 -miphoneos-version-min=16.0 -fobjc-arc -fblocks -Wall -Wextra -Werror -I Sources Tests/AutoCloseTests.m Sources/QTSettings.m -framework Foundation -o .local/auto-close-tests` 编译并以 `ldid -STests/Tool.entitlements` 签名后运行；覆盖自动关闭、渐变颜色格式与时钟字号校验。
- 独立状态栏时钟开关 `StatusBarClockEnabled`（默认开）与 `ClockStyle`（system/flap/reel，默认system）；关闭胶囊不关闭此时钟。0.2.4 按用户要求改为小时、分钟、秒钟各一张动态卡片，只有数值变化时翻转。0.2.5 固定底板和中缝，仅透明数字层执行0.24秒的X轴小角度翻转，替代整卡 UIView 快照转场以减少闪烁；flap 带中缝，reel 为圆角卡片。初次显示、离屏更新与布局变化不播放动画；同值刷新不重播。保留旧偏好值以兼容已有选择。卡片不接收触摸；停用或切回系统数字时移除卡片。锁屏与活动时恢复系统显示。时钟离屏测试需额外链接 Sources/QTSettings.m 和 QuartzCore/CoreGraphics。实际视觉仍须设备验收。
- Sources/QTStatusBarClock.*：识别系统时间标签，解锁且插件启用时按本地时区显示 HH:mm:ss（0.2.9起小时固定两位，00至09补零），每秒刷新；时分使用可调的16至24pt固定字号（默认20pt），秒数使用约60%字号，不再按标签宽度缩小；启用时关闭系统标签的自动缩字，停用时恢复原设置；渐变起止色由设置的 `ClockGradientStartHex`/`ClockGradientEndHex` 指定，支持手动 `#RRGGBB` 输入或设置内的系统颜色盘，默认蓝紫；锁屏、禁用或活动状态恢复系统文字。离屏回归：编译 Tests/StatusBarSecondsTests.m 与 Sources/QTStatusBarClock.m，链接 Foundation/UIKit，arm64，ldid 签名后运行；实际状态栏字号、颜色过渡和点击仍须设备验收。
- 0.2.6 修复活动检测把自建蓝紫色卡片 UILabel 误判为通话/导航活动的问题：`QTHasActivity` 跳过 `qt.clock.cards` 子树，仍检查外部活动视图。`Tests/ClockActivityTests.m` 通过 `-DQT_ACTIVITY_TESTING=1` 编译并链接与布局测试相同的源文件；修复前可复现误判，修复后覆盖两种卡片、系统样式、外部活动和恢复。debug `ClockHealth` 每2秒记录创建、移除、数值更新计数，检查运行时是否来回切换。
- 0.2.7 卡片底板透明并隐藏中缝，保持各时间分量独立翻转；宽度改为实际字体双位数字宽度向上取整加4pt，容器宽度同步计算。旧公式在20pt下给分钟29.4pt、实际双位字宽30pt，离屏测试可复现裁切；新增16至24pt双位数字、边界与透明底板回归。实际屏幕显示仍须验收。
- 0.2.8 按用户确认设计恢复72%不透明深灰底板、4pt圆角和0.5pt淡亮边；时分暖白、秒钟淡蓝且底部对齐。flap恢复18%黑色细中缝，reel无中缝；卡片配色固定，系统数字样式仍用设置的渐变色。保留实际字宽与独立数字翻转，视觉效果须实机验收。
- Sources/QTFestival.*：离线的80项节日/纪念日/节气及农历文字，固定 Asia/Shanghai；农历排除闰月，除夕取春节前一天，二十四节气按太阳视黄经计算。
- Sources/QTWeather.*：Open-Meteo 当前天气与明天起最多三天预报、GeoNames 城市查询、CAMS US AQI；严格按 daily.time 对齐，缺失预报不影响当前天气。异步请求、按上海当日校验的内存缓存、错误退避，不读定位、不存文件。
- 0.3.0：`QTDeviceInfo.*` 提供八项默认关闭的只读设备信息，异步串行采样，气泡隐藏即停止；本地接口 IP 仅在用户点击复制按钮时写入剪贴板。`Resources/Tools.plist.in` 提供独立工具开关，构建脚本同时编译新源文件并生成 Tools.plist。网速默认开，关闭后不采样。`BubbleDismissMode` 0 为外侧点击关闭，1 为外侧穿透并保持显示；再次点时间、关闭按钮、标题时间行上滑及自动关闭均可收起。实际触摸、剪贴板、动画与视觉未验收。
- 0.3.1：气泡时间缩为24pt；最近四项节日/节气以两行两列展示，保留展开80项；天气提前到设备信息之前，设备信息采用图标、短标题与右对齐数值，长IP换行并保留复制按钮；网速移至内容底部。离屏134项检查通过；实际视觉与点击待设备解锁后验收。
- 0.3.2：天气改为独立大温度、天气摘要、真实逐小时两小时提示及三日统一尺度温度条；充电与电池详情并排，增加系统已上报的蓝牙设备电量列表，底部保留设备与网速信息。设备九项仍默认关闭；电池侧功率、适配器额定值和容量比估算明确标注，缺失数据不编造。实际视觉、连接配件与设置开关仍需安装后验收。
- 0.3.3：气泡最大宽度由334pt收窄到300pt；蓝牙模块按需注册BatteryCenter观察者，关闭/停用/销毁时取消订阅，兼容整数getter返回类型及缺少可选连接getter的配件。布局145项、设备信息310项签名回归通过。真实配件电量与屏幕视觉仍需实机验收。
- 0.3.4：按用户反馈进一步将气泡最大宽度由300pt收窄至270pt；145项签名布局回归通过，实际视觉仍须实机验收。
- Sources/QTNetworkMeter.*：仅胶囊打开且网速开关开启时读取 Wi-Fi/蜂窝接口计数，不读取流量内容。
- Sources/RootListController.m 与 Resources/Root.plist.in：独立 PreferenceLoader 设置及节日预览。
- Vendor：Apelin 的 MIT hook 声明与设置框架 stubs；不要链接原包二进制。
- Attachments：用户提供的包与项目内只读解包副本，只用于分析，不是重写代码依赖。

- 0.3.5：按参考图改为蓝紫色磨砂玻璃、柔光渐变与白色分级文字，天气与设备详情加不参与排版及触摸的玻璃底。保持270pt最大宽度、原内容顺序和间距。145项离屏布局回归通过，roothide debug构建安装并确认加载；实际颜色、玻璃质感和装饰边缘仍待截图验收。

- 0.3.6：重新设计为低饱和石墨深色卡片，冰蓝分组标题、弱背景、无描边，时间30pt左对齐；天气高低温及AQI独立整行，天气和设备详情各加内边距。充电、电池、蓝牙改为全宽纵向分组，普通设备标题与数值分行，避免270pt下双列碎行。156项签名离屏布局检查通过，roothide debug安装并确认加载；实机配色、文字换行、滚动和触摸待验收。

- 0.3.7：按用户要求主卡片一屏展示，恢复充电/电池并排、普通设备单行并压缩间距，保留所有数据；根据可用高度等比适配整个内容栈，收起状态禁止滚动，只有展开更多节日时滚动。150项签名布局检查通过，覆盖全模块组合及667/844/932pt屏高；roothide debug安装确认加载。实际字号可读性、一屏视觉及节日展开触摸待实机截图验收。

- 0.3.8：修复蓝牙设备名被固定45pt列宽挤成多行，名称改为占剩余宽度、单行尾部截断，电量保持右对齐且不可压缩；分组行距5pt、主时间26pt。保持270pt及主卡片一屏适配。186项签名离屏布局检查通过，覆盖四个真实长度设备名与不同屏宽/屏高；roothide debug安装确认加载。屏幕树连续两次未稳定，真实名称显示、行距与字号仍待实机视觉验收。

- 0.3.9：按用户要求删除CPU频率sysctl检测及频率显示行，仅保留使用率。311项签名设备采样回归通过；roothide debug构建安装并确认加载。安装后屏幕树未稳定，卡片实际显示仍待点击时间检查。

- 0.3.10：CPU改为与内存、存储等一致的图标/标题/数值行，移除单独分组底板；容量显示省略重复的“总计”，CPU/内存/存储/温控/运行数值保持单行，允许缩至75%字号，避免小数跨行。截图同类数值及多尺寸204项签名布局检查通过；roothide debug安装并确认加载。屏幕树未稳定，实际字体、对齐与可读性待实机验收。

- 0.3.11：试用布局将充电和电池合并为全宽底板、纵向分组并加分隔线；电池侧/额定/估算/满充设计等说明移至左侧字段名，右侧数值单行。天气高低温与AQI独立两行；顶部公历改为月日和星期以减少换行（不显示年份）。保持270pt和一屏适配。204项签名布局检查通过，roothide debug安装确认加载；屏幕树未稳定，实际字号、一屏可读性及分组视觉待用户验收。上一布局提交5fcd17d可供恢复，恢复时仍递增版本号。

- 0.3.12：CPU、内存、存储、温控、运行与本地IP等普通设备行统一放入同一圆角底板；电池/普通设备/蓝牙卡片之间加入与上方相同的横向分隔线。204项签名离屏布局检查通过，roothide debug安装确认加载；屏幕AX查询失败，圆角底板、横线及新增内边距后的可读性仍待实机验收。

## 时钟诊断

- 0.3.22：原机0.3.21报告显示部分采样仍在SBMainSwitcherWindow的透明UIStatusBar_Modern祖先下挂卡片，其他采样未找到宿主。新增统一QTStatusBarHostVisible检查整条祖先链的hidden和累计alpha；时钟/前景查找、直接更新与气泡可见性均使用此检查，宿主不可见时恢复系统文字并移除卡片。签名时钟回归覆盖透明/隐藏祖先、累计透明度、三种样式恢复及重新选取；活动检测与204项布局检查通过，roothide/rootless debug构建通过。按用户要求未安装、未重启桌面；尚不能确认桌面宿主缺失的全部原因，iOS16原机桌面/App切换、锁屏恢复及视觉仍需复测。

- 0.3.21：针对用户报告的13 Pro Max/iOS16桌面保留系统时间而App内正常，补充 UIApplication.windows 的旧式无场景窗口扫描，合并 connectedScenes 窗口，每秒重新选取可见左上角状态栏（优先较高窗口层级），避免继续绑定存活的旧App宿主。新增 `_UIStatusBar` 根布局兜底钩子，诊断增加窗口类、是否关联场景和层级。窗口缺失是代码中发现的兼容性缺口，尚未由原机报告确认根因。离屏测试覆盖无场景窗口、桌面/App切换、隐藏/排除窗口及非顶部标签；时钟回归与204项布局检查通过，roothide/rootless debug构建通过。按用户要求未安装、未重启桌面；原机桌面/App切换、锁屏恢复、视觉及新增诊断字段仍需安装后验收。

- 0.3.20：针对iOS16.1.1报告中频繁丢失/切换宿主，卡片样式保留系统原始时分文字与字体度量，仅首次及系统分钟变化后隐藏原字；秒钟只更新独立卡片，不再每秒向系统标签写入HH:mm:ss，减少状态栏重排干扰。诊断计数改为独立时间串计数。报告的84pt卡片/73pt标签超宽未伴随裁切风险，不能据此认定裁切或证明根因。签名时钟回归覆盖73×24pt、无逐秒setter写入、分钟更新与恢复；活动检测及204项布局回归通过。roothide debug安装确认加载，本机iOS17运行日志显示卡片创建/移除计数不变而秒更新递增。iOS16原机异常、切换场景与卡片视觉仍需原机复测。

- 0.3.19：设置新增“故障排查 → 时钟诊断”，由 `Sources/QTDiagnostics.*` 通过 Darwin 通知请求 SpringBoard 在本机采集约15秒；报告保存在独立 CFPreferences 域 `com.mowang.quicktimefestival.diagnostics`，按 UUID 匹配本次请求。报告含版本/build、机型/iOS、屏幕、时钟设置、几何/裁切风险和渲染更新计数，不含标签文字、通知、序列号或网络地址，不自动上传。
- 页面必须继承 `PSViewController`；0.3.18 使用普通控制器曾导致 Preferences 导航崩溃，0.3.19 已修正。roothide debug 已构建、安装并确认加载；本机实测页面打开、开始采集、返回桌面、回页显示完成以及复制完整 JSON，通过剪贴板核验版本/build 与约15秒采集时长。采样可跨不同状态栏实例，`renderChanges` 是每个实例的累计计数，切换实例后可能归零，不能直接判定时钟停更。
- `widthOverflow` 仅表示内容宽于标签，不等同实际裁切；`clippingRisk` 结合父视图 clipsToBounds 判断。无风险不代表视觉正常。尚未实测异常机型、超时/采集中重启提示、连续重复开始和页面视觉。采集中 listener 忽略新的请求，需等待结束后重试；不应声称已修复其他手机的显示异常。

## 测试

- 0.3.13/0.3.14：排查App内外侧关闭，0.3.13仅覆盖`+_isSystemWindow`实测不足；0.3.14增加`SBSAccessibilityWindowHostingController`上下文托管，显示注册、隐藏注销并在场景刷新时同步。204项签名离屏回归通过，roothide debug安装并确认加载。App内外侧关闭与穿透模式尚未取得可靠实测结果，不可声称问题已解决；后续须确认CapsuleWindowHosted及外侧触摸日志，并验证App不误触、卡片可交互和关闭后触摸恢复。

- 0.3.15至0.3.17：继续修复App内外侧关闭，使用独立系统窗口初始化避免继承状态栏场景的局部事件区域，并按关闭模式对透明外侧层设置`setHitTestsAsOpaque:`；仍在显示时托管窗口上下文、隐藏时注销。0.3.17 roothide debug已安装并确认加载；在设置App中实测右侧外部点击收到touch并从showing=1变为0，点击底层“主屏幕与App资源库”按钮所在区域只关闭气泡、不跳转，关闭后再次点击正常跳转。204项当前源码签名布局回归通过。穿透模式、节日展开/滚动、内部关闭按钮及标题手势仍未可靠验收，视觉未截图验收。`CapsuleHealth`每2秒记录显示、托管、场景与累计触摸数，辅助区分打开失败与外侧事件失败；不能把scene非空独自当作事件区域结论。

可用 shell_run 在项目内编译测试（不是包），然后必须先签名再运行。命令示例：

```
mkdir -p .local
clang -arch arm64 -miphoneos-version-min=16.0 -fobjc-arc -fblocks -Wall -Wextra -Werror -I Sources Tests/AutoCloseTests.m Sources/QTSettings.m -framework Foundation -o .local/auto-close-tests
ldid -STests/Tool.entitlements .local/auto-close-tests
.local/auto-close-tests
clang -arch arm64 -miphoneos-version-min=16.0 -fobjc-arc -fblocks -Wall -Wextra -Werror -I Sources Tests/FestivalTests.m Sources/QTFestival.m -framework Foundation -o .local/festival-tests
ldid -STests/Tool.entitlements .local/festival-tests
.local/festival-tests
clang -arch arm64 -miphoneos-version-min=16.0 -fobjc-arc -fblocks -Wall -Wextra -Werror -DQTWEATHER_TESTING=1 -I Sources Tests/WeatherTests.m Sources/QTWeather.m -framework Foundation -o .local/weather-tests
ldid -STests/Tool.entitlements .local/weather-tests
.local/weather-tests
# 可选：实际查询固定测试城市，最长等待 30 秒；默认测试不联网。
.local/weather-tests --live
```

离屏布局回归（不创建可见窗口、不操作屏幕）：

```
clang -arch arm64 -miphoneos-version-min=16.0 -fobjc-arc -fblocks -Wall -Wextra -Werror -Wno-unused-parameter -DQT_CAPSULE_TESTING=1 -I Sources Tests/CapsuleLayoutTests.m Sources/QTCapsule.m Sources/QTSettings.m Sources/QTDeviceInfo.m Sources/QTNetworkMeter.m Sources/QTFestival.m Sources/QTWeather.m Sources/QTStatusBarClock.m -framework Foundation -framework UIKit -framework QuartzCore -framework CoreGraphics -o .local/capsule-layout-tests
ldid -STests/Tool.entitlements .local/capsule-layout-tests
.local/capsule-layout-tests
```

设备采样与设置回归（设置测试替换 CFPreferences，仅使用内存数据，不读写真实偏好）：

```
clang -arch arm64 -miphoneos-version-min=16.0 -fobjc-arc -fblocks -Wall -Wextra -Werror -DQTDEVICEINFO_TESTING=1 -I Sources Tests/DeviceInfoTests.m Sources/QTDeviceInfo.m -framework Foundation -framework UIKit -o .local/device-info-tests
ldid -STests/Tool.entitlements .local/device-info-tests
.local/device-info-tests
clang -arch arm64 -miphoneos-version-min=16.0 -fobjc-arc -fblocks -Wall -Wextra -Werror -DCFPreferencesAppSynchronize=QTToolsTestPreferencesAppSynchronize -DCFPreferencesCopyAppValue=QTToolsTestPreferencesCopyAppValue -I Sources Tests/ToolsSettingsTests.m Sources/QTSettings.m -framework Foundation -o .local/tools-settings-tests
ldid -STests/Tool.entitlements .local/tools-settings-tests
.local/tools-settings-tests
```

本机 UIKit 辅助工具使用 arm64；部分 arm64e UIKit CLI 曾被系统终止，具体原因未确定。纯 Foundation 的 arm64e 日期测试可通过，不能把某一辅助工具的结果外推为 tweak 动态库的加载结论。

UI 必须安装后实际验证：点击左上角时间；检查公历旁的农历、秒钟更新、网速；点击节日行展开80项，滑动后再收起与关闭；检查明天起三天的天气状况和高低温、0/1/2/3天设置；设置中的启用、节日、天气开关与城市/刷新选项；锁屏隐藏；通话/导航活动点击应保留原跳转。按 Apelin 当前的屏幕权限规则操作。动画、颜色和视觉间距需单次获得截图许可，不能仅凭构建或 UI 树声称正常。

辅助工具 Tools/Inspect.m 只读取 plist/字符串或 UIKit 类元数据，不加载附件 dylib；Tools/MakeIcon.m 生成独立图标，运行前同样需要 ldid 签名。
