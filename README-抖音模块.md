# 抖音模块说明（本仓库的改动）

本仓库基于上游 PIE-xu/WCDuoGlass（GPL-3.0），新增了一个「抖音」Tab。

## 改了什么

| 文件 | 改动 |
|---|---|
| `Sources/WCDouyinContainer.h/.m` | 新增。定位抖音（`com.ss.iphone.ugc.Aweme`）数据容器、检测注入插件、读写 `DouyinGlass.off` 标记 |
| `Sources/DouyinView.swift` | 新增。抖音页：状态检测 + 玻璃开关 + 日志 |
| `Sources/ContentView.swift` | 在 TabView 里加第四个 Tab「抖音」 |
| `Sources/Bridge.h` | 加一行 `#import "WCDouyinContainer.h"` |
| `.github/workflows/build.yml` | 新增。macOS runner 云端编译未签名 IPA |

## 为什么抖音页不写实验缓存

微信那条路线成立的前提是：开关值落在本地实验缓存（`mmexpt/*.cache`）里，改文件即可生效。
抖音不是这样——它 41.x 包内没有任何本地文件含 `liquid_glass` 键，玻璃开关是运行时从服务端配置读的，
所以没有文件可写。抖音要出玻璃，只有在 IPA 里注入 dylib（`DouyinGlass.dylib`）。

因此这个抖音页只做两件有实际作用的事：

1. 告诉你抖音装没装、注入插件在不在；
2. 在抖音容器的 `Documents/DouyinGlass.off` 增删标记，插件每次启动先检查这个文件，
   存在就完全不接管界面。这就是一个能真正关掉/打开插件的开关。

## 插件从哪来

同一套改动对应的插件源码在 `dyglass/DouyinGlass.m`，编译产物 68 KB arm64 dylib，
注入到抖音 IPA 的 `Frameworks/` 并加一条 `LC_LOAD_DYLIB`（`@executable_path/Frameworks/DouyinGlass.dylib`）。

## 自己编译

- 本机有 Xcode：`xcodegen generate && open WCDuoGlass.xcodeproj`，选真机 Debug 运行即可。
- 没有 Mac：把仓库推到 GitHub，Actions 里的 `Build unsigned IPA` 会产出 `WCDuoGlass-unsigned.ipa`，
  下载后用 SideStore / Esign / TrollStore 重签，**记得保留 App Groups 权限**，否则沙盒扩展拿不到，
  抖音容器也定位不到。

## 已知限制

- 工程依赖 `worse_query` 逃沙盒，只在 iOS 26+ / 已重签保留 App Groups 的条件下验证过。
- 抖音的容器定位走 `LSApplicationProxy`，若系统收紧该私有接口，会退回到 `container_query` 逐个 class 探测。
- 本改动没有在真机上跑过，Swift 代码未在本机编译验证，首次编译若有报错请把日志发回。
