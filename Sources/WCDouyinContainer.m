//
//  WCDouyinContainer.m
//  抖音容器定位与注入插件开关标记。
//

#import "WCDouyinContainer.h"
#import "WCSandbox.h"
#import <dlfcn.h>
#import <objc/message.h>
#import <xpc/xpc.h>

NSString *const WCDouyinBundleID = @"com.ss.iphone.ugc.Aweme";

#pragma mark - 容器查询用的 C 函数指针

typedef void *(*q_create_fn)(void);
typedef void (*q_set_class_fn)(void *, uint64_t);
typedef void (*q_set_identifiers_fn)(void *, xpc_object_t);
typedef void (*q_set_flags_fn)(void *, uint64_t);
typedef void *(*q_get_one_fn)(void *);
typedef const char *(*q_obj_path_fn)(void *);
typedef void (*q_free_fn)(void *);

#pragma mark - LSApplicationProxy

static id WCDouyinAppProxy(NSMutableString *log) {
    dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_LAZY | RTLD_LOCAL);
    Class proxyClass = NSClassFromString(@"LSApplicationProxy");
    SEL sel = NSSelectorFromString(@"applicationProxyForIdentifier:");
    if (!proxyClass || ![proxyClass respondsToSelector:sel]) {
        [log appendString:@"LSApplicationProxy 不可用\n"];
        return nil;
    }
    id proxy = ((id (*)(id, SEL, NSString *))objc_msgSend)(proxyClass, sel, WCDouyinBundleID);
    if (!proxy) {
        [log appendFormat:@"%@ 未安装（proxy 为 nil）\n", WCDouyinBundleID];
        return nil;
    }
    return proxy;
}

static NSString *_Nullable WCDouyinProxyPath(id proxy, NSString *key, NSMutableString *log) {
    SEL getter = NSSelectorFromString(key);
    if (![proxy respondsToSelector:getter]) {
        [log appendFormat:@"LSApplicationProxy 无 %@\n", key];
        return nil;
    }
    id value = ((id (*)(id, SEL))objc_msgSend)(proxy, getter);
    NSString *path = [value isKindOfClass:NSURL.class] ? ((NSURL *)value).path : nil;
    [log appendFormat:@"%@ = %@\n", key, path ?: @"(nil)"];
    return path.length ? path : nil;
}

#pragma mark - 容器定位

static NSString *_Nullable WCDouyinContainerViaQuery(NSMutableString *log) {
    void *mgr = dlopen("/usr/lib/system/libsystem_containermanager.dylib", RTLD_NOW | RTLD_LOCAL);
    if (!mgr) {
        [log appendString:@"dlopen libsystem_containermanager 失败\n"];
        return nil;
    }
    q_create_fn create = (q_create_fn)dlsym(mgr, "container_query_create");
    q_set_class_fn setClass = (q_set_class_fn)dlsym(mgr, "container_query_set_class");
    q_set_identifiers_fn setIDs = (q_set_identifiers_fn)dlsym(mgr, "container_query_set_identifiers");
    q_set_flags_fn setFlags = (q_set_flags_fn)dlsym(mgr, "container_query_operation_set_flags");
    q_get_one_fn getOne = (q_get_one_fn)dlsym(mgr, "container_query_get_single_result");
    q_obj_path_fn getPath = (q_obj_path_fn)dlsym(mgr, "container_object_get_path");
    q_free_fn freeQuery = (q_free_fn)dlsym(mgr, "container_query_free");
    if (!create || !setClass || !setIDs || !setFlags || !getOne || !getPath || !freeQuery) {
        dlclose(mgr);
        [log appendString:@"container_query 符号缺失\n"];
        return nil;
    }

    NSString *found = nil;
    for (uint64_t cls = 0; cls <= 32 && !found; ++cls) {
        void *q = create();
        if (!q) continue;
        setClass(q, cls);
        setIDs(q, xpc_string_create(WCDouyinBundleID.UTF8String));
        setFlags(q, 0x100000000ULL); // metadata only，不创建
        void *obj = getOne(q);
        const char *raw = obj ? getPath(obj) : NULL;
        NSString *path = raw ? [NSString stringWithUTF8String:raw] : nil;
        freeQuery(q);
        if (!path.length) continue;
        if ([path hasPrefix:@"/var/"]) path = [@"/private" stringByAppendingString:path];
        [log appendFormat:@"container_query class %llu → %@\n", cls, path];
        if ([path hasPrefix:@"/private/var/mobile/Containers/Data/Application/"] ||
            [path hasPrefix:@"/private/var/containers/Data/Application/"]) {
            found = path;
        }
    }
    dlclose(mgr);
    return found;
}

NSString *_Nullable WCDouyinDataContainer(NSString *_Nullable *_Nullable diagnostic) {
    NSMutableString *log = [NSMutableString string];
    NSString *container = nil;

    id proxy = WCDouyinAppProxy(log);
    if (proxy) {
        for (NSString *key in @[@"dataContainerURL", @"containerURL"]) {
            NSString *path = WCDouyinProxyPath(proxy, key, log);
            if (path.length && ([path hasPrefix:@"/private/var/mobile/Containers/Data/Application/"] ||
                                [path hasPrefix:@"/private/var/containers/Data/Application/"])) {
                container = path;
                break;
            }
        }
    }

    if (!container) {
        [log appendString:@"改用 container_query 兜底\n"];
        container = WCDouyinContainerViaQuery(log);
    }

    if (diagnostic) *diagnostic = log;
    return container;
}

#pragma mark - 插件与开关

static NSString *_Nullable WCDouyinPluginPath(NSMutableString *log) {
    id proxy = WCDouyinAppProxy(log);
    if (!proxy) return nil;
    NSString *bundle = WCDouyinProxyPath(proxy, @"bundleURL", log);
    if (!bundle.length) {
        [log appendString:@"拿不到抖音 App 包路径\n"];
        return nil;
    }
    return [bundle stringByAppendingPathComponent:@"Frameworks/DouyinGlass.dylib"];
}

BOOL WCDouyinHasPlugin(NSString *_Nullable *_Nullable diagnostic) {
    NSMutableString *log = [NSMutableString string];
    NSString *plugin = WCDouyinPluginPath(log);
    BOOL ok = NO;
    if (plugin) {
        ok = [[NSFileManager defaultManager] fileExistsAtPath:plugin];
        [log appendFormat:@"插件路径 %@ → %@\n", plugin, ok ? @"存在" : @"不存在"];
    }
    if (diagnostic) *diagnostic = log;
    return ok;
}

static NSString *_Nullable WCDouyinMarkerPath(NSMutableString *log) {
    NSString *container = WCDouyinDataContainer(log);
    if (!container) {
        [log appendString:@"没有找到抖音数据容器\n"];
        return nil;
    }
    return [container stringByAppendingPathComponent:@"Documents/DouyinGlass.off"];
}

BOOL WCDouyinGlassDisabled(NSString *_Nullable *_Nullable diagnostic) {
    NSMutableString *log = [NSMutableString string];
    NSString *marker = WCDouyinMarkerPath(log);
    BOOL off = NO;
    if (marker) {
        NSString *method = nil;
        int64_t handle = WCGrantAccess([marker stringByDeletingLastPathComponent], &method);
        [log appendFormat:@"申请访问 Documents：%@\n", method ?: @"(无说明)"];
        if (handle >= 0) {
            off = [[NSFileManager defaultManager] fileExistsAtPath:marker];
            WCReleaseAccess(handle);
        }
        [log appendFormat:@"标记 %@ → %@\n", marker, off ? @"存在（已关闭）" : @"不存在（已开启）"];
    }
    if (diagnostic) *diagnostic = log;
    return off;
}

BOOL WCDouyinSetGlassDisabled(BOOL disabled, NSString *_Nullable *_Nullable diagnostic) {
    NSMutableString *log = [NSMutableString string];
    NSString *marker = WCDouyinMarkerPath(log);
    if (!marker) {
        if (diagnostic) *diagnostic = log;
        return NO;
    }
    NSString *method = nil;
    int64_t handle = WCGrantAccess([marker stringByDeletingLastPathComponent], &method);
    [log appendFormat:@"申请访问 Documents：%@\n", method ?: @"(无说明)"];
    if (handle < 0) {
        [log appendString:@"拿不到沙盒扩展，写入被拒绝\n"];
        if (diagnostic) *diagnostic = log;
        return NO;
    }

    BOOL ok = NO;
    NSFileManager *fm = [NSFileManager defaultManager];
    if (disabled) {
        NSString *body = @"off\n";
        ok = [body writeToFile:marker atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [log appendFormat:@"写入标记 %@ → %@\n", marker, ok ? @"成功" : @"失败"];
    } else {
        if ([fm fileExistsAtPath:marker]) {
            ok = [fm removeItemAtPath:marker error:nil];
            [log appendFormat:@"删除标记 %@ → %@\n", marker, ok ? @"成功" : @"失败"];
        } else {
            ok = YES;
            [log appendString:@"标记本来就不存在，无需删除\n"];
        }
    }
    WCReleaseAccess(handle);
    if (diagnostic) *diagnostic = log;
    return ok;
}
