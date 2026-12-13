//
//  WCDouyinContainer.h
//  抖音（Aweme）容器定位 + 注入插件开关标记。
//
//  说明：抖音的液态玻璃由注入插件（DouyinGlass.dylib）提供，不是数据层实验缓存，
//  所以这里不做任何实验写入，只负责两件事：
//    1. 找到抖音的数据容器、读版本；
//    2. 在容器 Documents 下写入/删除 DouyinGlass.off 标记，插件启动时读它决定是否生效。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 抖音的 Bundle ID。
FOUNDATION_EXPORT NSString *const WCDouyinBundleID;

/// 定位抖音 Data 容器（/private/var/mobile/Containers/Data/Application/<UUID>）。
/// 未安装返回 nil，diagnostic 输出尝试过程。
NSString *_Nullable WCDouyinDataContainer(NSString *_Nullable *_Nullable diagnostic);

/// 抖音是否安装了注入插件（容器里 App 包的 Frameworks/DouyinGlass.dylib 是否存在）。
/// 未安装抖音时返回 NO 并把原因写进 diagnostic。
BOOL WCDouyinHasPlugin(NSString *_Nullable *_Nullable diagnostic);

/// 读取开关标记是否存在（存在 = 已关闭）。找不到抖音时返回 NO。
BOOL WCDouyinGlassDisabled(NSString *_Nullable *_Nullable diagnostic);

/// 写入（disabled = YES）或删除（disabled = NO）开关标记。
BOOL WCDouyinSetGlassDisabled(BOOL disabled, NSString *_Nullable *_Nullable diagnostic);

NS_ASSUME_NONNULL_END
