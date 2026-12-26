//
//  ShareHandler.m
//  ScreenShare
//

#import <ReplayKit/ReplayKit.h>
#import <dlfcn.h>
#import "../LiveContainer/LCSharedUtils.h"
#import "../LiveContainer/LivePlugInSupport/LCShare.h"

@interface ShareHandler : RPBroadcastSampleHandler
@end

@implementation ShareHandler

+ (instancetype)allocWithZone:(struct _NSZone *)zone {
	Class guest = LCShareGuestClass();
	if (guest) return [guest allocWithZone:zone];
	return [super allocWithZone:zone];
}

- (void)broadcastStartedWithSetupInfo:(NSDictionary<NSString *, NSObject *> *)setupInfo {
	if (!LCSharedUtils.appGroupPath) {
		NSString *text = @"No app group found. Reinstall and keep app extensions.";
		[self finishBroadcastWithError:[NSError errorWithDomain:@"ScreenShare" code:1 userInfo:@{NSLocalizedDescriptionKey: text}]];
		return;
	}
	LCShareState(@"Recording");
}

- (void)broadcastPaused {
	LCShareState(@"Paused");
}

- (void)broadcastResumed {
	LCShareState(@"Recording");
}

- (void)broadcastFinished {
	LCShareState(@"Stopped");
}

- (void)processSampleBuffer:(CMSampleBufferRef)buffer withType:(RPSampleBufferType)type {
	LCShareSample(buffer, type);
}

@end

extern NSString *LCRunGuestExtension(NSDictionary *request, int argc, char *argv[], char *envp[], char *apple[]);

int NSExtensionMain(int argc, char *argv[], char *envp[], char *apple[]) {
	@autoreleasepool {
		NSURL *file = LCShareFile(LCShareRequestFile);
		NSDictionary *request = file ? [NSDictionary dictionaryWithContentsOfURL:file error:nil] : nil;
		if (request) {
			NSString *error = LCRunGuestExtension(request, argc, argv, envp, apple);
			LCShareNote(@"could not run: %@", error ?: @"returned early");
			LCShareState(@"Could not load");
			return 1;
		}
	}
	int (*original)(int, char **) = dlsym(RTLD_NEXT, "NSExtensionMain");
	return original(argc, argv);
}
