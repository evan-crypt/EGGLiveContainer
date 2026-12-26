#import "LCShare.h"
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <errno.h>
#import <fcntl.h>
#import <mach/mach.h>
#import <objc/runtime.h>
#import <sys/socket.h>
#import <sys/un.h>
#import <time.h>
#import <unistd.h>
#import "../utils.h"
#import "../LCSharedUtils.h"
#import "../../litehook/src/litehook.h"

extern NSDictionary *prepareGuestPlugInConfig(NSBundle *guestBundle, NSError **errorOut);
extern void setGuestPaths(NSURL *appURL, NSURL *containerURL);
extern NSString *groupPrefsPath;

static BOOL isHelper;
static NSURL *guestHome;
static NSArray<NSBundle *> *guestHelpers;
static NSString *helperId;
static Class guestClass;

#pragma mark - Status

NSURL *LCShareFile(NSString *name) {
	return [LCSharedUtils.appGroupPath URLByAppendingPathComponent:name];
}

void LCShareNote(NSString *format, ...) {
	static NSMutableSet *seen;
	int savedErrno = errno;
	va_list args;
	va_start(args, format);
	NSString *text = [[NSString alloc] initWithFormat:format arguments:args];
	va_end(args);
	NSLog(@"[LCShare] %@", text);
	@synchronized (NSFileHandle.class) {
		NSURL *file = LCShareFile(LCShareLogFile);
		if (!seen) seen = [NSMutableSet set];
		if (file && seen.count < 200 && ![seen containsObject:text]) {
			[seen addObject:text];
			time_t now = time(NULL);
			struct tm parts;
			localtime_r(&now, &parts);
			NSString *line = [NSString stringWithFormat:@"%02d:%02d:%02d %@: %@\n", parts.tm_hour, parts.tm_min, parts.tm_sec, isHelper ? @"helper" : @"app", text];
			int fd = open(file.fileSystemRepresentation, O_WRONLY | O_CREAT | O_APPEND, 0644);
			if (fd >= 0) {
				NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
				write(fd, data.bytes, data.length);
				close(fd);
			}
		}
	}
	errno = savedErrno;
}

static double usedMemory(void) {
	task_vm_info_data_t info;
	mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
	if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return 0;
	return info.phys_footprint / 1048576.0;
}

static NSObject *statusLock(void) {
	static NSObject *lock;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ lock = [NSObject new]; });
	return lock;
}

static NSUInteger frames, audio;
static size_t width, height;
static double peak;
static CFAbsoluteTime lastSave;

void LCShareState(NSString *state) {
	@synchronized (statusLock()) {
		NSURL *file = LCShareFile(LCShareStatusFile);
		if (!file) return;
		lastSave = CFAbsoluteTimeGetCurrent();
		peak = MAX(peak, usedMemory());
		NSDictionary *info = @{
			@"app": guestClass ? NSUserDefaults.lcGuestAppId ?: @"" : @"Test",
			@"state": state,
			@"frames": @(frames),
			@"audio": @(audio),
			@"width": @(width),
			@"height": @(height),
			@"peak": @(peak),
			@"date": NSDate.date
		};
		[info writeToURL:file error:nil];
	}
}

void LCShareSample(CMSampleBufferRef buffer, NSInteger type) {
	@synchronized (statusLock()) {
		CVImageBufferRef image = type == 1 ? CMSampleBufferGetImageBuffer(buffer) : NULL;
		if (image) {
			frames++;
			width = CVPixelBufferGetWidth(image);
			height = CVPixelBufferGetHeight(image);
		} else {
			audio++;
		}
		if (CFAbsoluteTimeGetCurrent() - lastSave >= 1) LCShareState(@"Recording");
	}
}

#pragma mark - Hooks

static void replaceMethod(Class cls, SEL sel, id (^make)(IMP old)) {
	Method method = class_getInstanceMethod(cls, sel);
	if (!method) {
		LCShareNote(@"%@ has no %@", cls, NSStringFromSelector(sel));
		return;
	}
	IMP old = method_getImplementation(method);
	class_replaceMethod(cls, sel, imp_implementationWithBlock(make(old)), method_getTypeEncoding(method));
}

@interface NSFileManager(LCShare)
@end

@implementation NSFileManager(LCShare)

// socket paths max 104
- (NSURL *)share_containerURL:(NSString *)group {
	NSURL *url = [self share_containerURL:group];
	if (!url || [group isEqualToString:LCSharedUtils.appGroupID]) return url;

	uint32_t hash = 2166136261u;
	for (const char *c = url.fileSystemRepresentation; *c; c++) hash = (hash ^ (uint8_t)*c) * 16777619u;
	NSURL *link = LCShareFile([NSString stringWithFormat:@"%04x", hash & 0xffff]);
	NSString *target = [self destinationOfSymbolicLinkAtPath:link.path error:nil];
	if (![target isEqualToString:url.path]) {
		unlink(link.fileSystemRepresentation);
		if (symlink(url.fileSystemRepresentation, link.fileSystemRepresentation) != 0) {
			LCShareNote(@"short path failed: %s", strerror(errno));
			return url;
		}
	}
	LCShareNote(@"uses group %@", group);
	return link;
}

@end

static NSString *portName(CFStringRef name) {
	NSString *text = (__bridge NSString *)name;
	NSString *group = LCSharedUtils.appGroupID;
	if (![text hasPrefix:@"group."] || [text hasPrefix:group]) return text;
	return [NSString stringWithFormat:@"%@.%@", group, text];
}

static CFMessagePortRef hook_createLocal(CFAllocatorRef allocator, CFStringRef name, CFMessagePortCallBack callout, CFMessagePortContext *context, Boolean *shouldFree) {
	NSString *mapped = portName(name);
	CFMessagePortRef port = CFMessagePortCreateLocal(allocator, (__bridge CFStringRef)mapped, callout, context, shouldFree);
	if (name) LCShareNote(@"open port %@: %@", name, port ? @"ok" : @"failed");
	return port;
}

static CFMessagePortRef hook_createRemote(CFAllocatorRef allocator, CFStringRef name) {
	NSString *mapped = portName(name);
	CFMessagePortRef port = CFMessagePortCreateRemote(allocator, (__bridge CFStringRef)mapped);
	if (name) LCShareNote(@"find port %@: %@", name, port ? @"ok" : @"failed");
	return port;
}

static void noteSocket(const char *action, const struct sockaddr *address, int result) {
	if (!address || address->sa_family != AF_UNIX) return;
	const char *path = ((const struct sockaddr_un *)address)->sun_path;
	if (!strstr(path, "/AppGroup/")) return;
	int savedErrno = errno;
	LCShareNote(@"%s socket %s: %s", action, strrchr(path, '/') + 1, result == 0 ? "ok" : strerror(savedErrno));
	errno = savedErrno;
}

static int hook_bind(int fd, const struct sockaddr *address, socklen_t length) {
	int result = bind(fd, address, length);
	noteSocket("open", address, result);
	return result;
}

static int hook_connect(int fd, const struct sockaddr *address, socklen_t length) {
	int result = connect(fd, address, length);
	noteSocket("join", address, result);
	return result;
}

static void initHooks(void) {
	swizzle(NSFileManager.class, @selector(containerURLForSecurityApplicationGroupIdentifier:), @selector(share_containerURL:));
	litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, CFMessagePortCreateLocal, hook_createLocal, nil);
	litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, CFMessagePortCreateRemote, hook_createRemote, nil);
	litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, bind, hook_bind, nil);
	litehook_rebind_symbol(LITEHOOK_REBIND_GLOBAL, connect, hook_connect, nil);
}

#pragma mark - Guest app

static NSString *findHelperId(void) {
	NSURL *root = NSUserDefaults.lcMainBundle.bundleURL;
	if (NSUserDefaults.isLiveProcess) root = root.URLByDeletingLastPathComponent.URLByDeletingLastPathComponent;
	NSBundle *bundle = [NSBundle bundleWithURL:[root URLByAppendingPathComponent:@"PlugIns/ScreenShare.appex"]];
	return bundle.bundleIdentifier ?: [NSString stringWithFormat:@"com.geometrydash.subzero.%@.ScreenShare", LCSharedUtils.teamIdentifier];
}

static void saveRequest(NSString *wanted) {
	NSBundle *bundle = guestHelpers.firstObject;
	for (NSBundle *item in guestHelpers) {
		if ([item.bundleIdentifier isEqualToString:wanted]) bundle = item;
	}
	NSURL *file = LCShareFile(LCShareRequestFile);
	NSError *error;
	NSMutableDictionary *request = [prepareGuestPlugInConfig(bundle, &error) mutableCopy];
	NSData *home = [guestHome bookmarkDataWithOptions:(1 << 11) includingResourceValuesForKeys:nil relativeToURL:nil error:&error];
	if (request && home) {
		request[@"screenShare"] = @YES;
		request[@"bookmarks"] = [request[@"bookmarks"] arrayByAddingObject:home];
		if ([request writeToURL:file error:&error]) {
			LCShareNote(@"ready to share with %@", bundle.bundleIdentifier);
			return;
		}
	}
	[NSFileManager.defaultManager removeItemAtURL:file error:nil];
	LCShareNote(@"could not prepare sharing: %@", error.localizedDescription);
}

static void hookPicker(void) {
	dlopen("/System/Library/Frameworks/ReplayKit.framework/ReplayKit", RTLD_LAZY | RTLD_GLOBAL);
	Class cls = NSClassFromString(@"RPSystemBroadcastPickerView");
	SEL setter = NSSelectorFromString(@"setPreferredExtension:");
	replaceMethod(cls, setter, ^id(IMP old) {
		return ^(UIView *view, NSString *wanted) {
			LCShareNote(@"asked for %@", wanted);
			saveRequest(wanted);
			((void (*)(id, SEL, id))old)(view, setter, helperId);
		};
	});
	SEL moved = @selector(didMoveToWindow);
	replaceMethod(cls, moved, ^id(IMP old) {
		return ^(UIView *view) {
			((void (*)(id, SEL))old)(view, moved);
			if (view.window && ![[view valueForKey:@"preferredExtension"] isEqual:helperId]) {
				[view setValue:nil forKey:@"preferredExtension"];
			}
		};
	});
}

void LCShareAppInit(NSURL *appURL, NSURL *homeURL) {
	if (!LCSharedUtils.appGroupPath) return;
	NSMutableArray *found = [NSMutableArray array];
	NSURL *folder = [appURL URLByAppendingPathComponent:@"PlugIns" isDirectory:YES];
	for (NSURL *url in [NSFileManager.defaultManager contentsOfDirectoryAtURL:folder includingPropertiesForKeys:nil options:0 error:nil]) {
		if (![url.pathExtension isEqualToString:@"appex"]) continue;
		NSBundle *bundle = [NSBundle bundleWithURL:url];
		NSString *point = bundle.infoDictionary[@"NSExtension"][@"NSExtensionPointIdentifier"];
		if ([point isEqualToString:@"com.apple.broadcast-services-upload"]) [found addObject:bundle];
	}
	if (found.count == 0) return;

	guestHelpers = found;
	guestHome = homeURL;
	helperId = findHelperId();
	setGuestPaths(appURL, homeURL);
	unlink(LCShareFile(LCShareLogFile).fileSystemRepresentation);
	LCShareNote(@"opened %@", NSUserDefaults.lcGuestAppId);
	initHooks();
	hookPicker();
}

#pragma mark - Helper

Class LCShareGuestClass(void) {
	return guestClass;
}

void LCShareHelperInit(NSDictionary *request) {
	isHelper = YES;
	groupPrefsPath = request[@"parentContainerPath"];
	initHooks();
}

BOOL LCShareHelperLoaded(NSBundle *bundle) {
	NSString *name = bundle.infoDictionary[@"NSExtension"][@"NSExtensionPrincipalClass"];
	Class cls = NSClassFromString(name);
	LCShareNote(@"loaded %@, class %@ %@, %.1f MB", bundle.bundleIdentifier, name, cls ? @"found" : @"missing", usedMemory());
	if (!cls) return NO;
	guestClass = cls;

	SEL start = NSSelectorFromString(@"broadcastStartedWithSetupInfo:");
	replaceMethod(cls, start, ^id(IMP old) {
		return ^(id handler, NSDictionary *info) {
			LCShareNote(@"started");
			LCShareState(@"Recording");
			((void (*)(id, SEL, id))old)(handler, start, info);
		};
	});
	SEL finish = NSSelectorFromString(@"broadcastFinished");
	replaceMethod(cls, finish, ^id(IMP old) {
		return ^(id handler) {
			LCShareNote(@"stopped, %.1f MB", usedMemory());
			LCShareState(@"Stopped");
			((void (*)(id, SEL))old)(handler, finish);
		};
	});
	SEL fail = NSSelectorFromString(@"finishBroadcastWithError:");
	replaceMethod(cls, fail, ^id(IMP old) {
		return ^(id handler, NSError *error) {
			LCShareNote(@"ended by the app: %@ (%@ %ld)", error.localizedDescription, error.domain, (long)error.code);
			LCShareState(@"Ended by the app");
			((void (*)(id, SEL, id))old)(handler, fail, error);
		};
	});
	SEL sample = NSSelectorFromString(@"processSampleBuffer:withType:");
	replaceMethod(cls, sample, ^id(IMP old) {
		return ^(id handler, CMSampleBufferRef buffer, NSInteger type) {
			LCShareSample(buffer, type);
			((void (*)(id, SEL, CMSampleBufferRef, NSInteger))old)(handler, sample, buffer, type);
		};
	});
	LCShareState(@"Loaded");
	return YES;
}
