//
//  ShareHandler.m
//  ScreenShare
//

#import <ReplayKit/ReplayKit.h>
#import <mach/mach.h>
#import "../LiveContainer/LCSharedUtils.h"

static double usedMemory(void) {
	task_vm_info_data_t info;
	mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
	if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return 0;
	return info.phys_footprint / 1048576.0;
}

@interface NSUserDefaults(ScreenShare)
+ (NSBundle *)lcMainBundle;
@end

@implementation NSUserDefaults(ScreenShare)

+ (NSBundle *)lcMainBundle {
	static NSBundle *bundle;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		NSURL *url = NSBundle.mainBundle.bundleURL;
		bundle = [NSBundle bundleWithURL:url.URLByDeletingLastPathComponent.URLByDeletingLastPathComponent];
	});
	return bundle;
}

@end

@interface ShareHandler : RPBroadcastSampleHandler
@end

@implementation ShareHandler {
	NSURL *_file;
	NSUInteger _frames;
	NSUInteger _audio;
	size_t _width;
	size_t _height;
	double _peak;
	CFAbsoluteTime _lastSave;
}

- (void)broadcastStartedWithSetupInfo:(NSDictionary<NSString *, NSObject *> *)setupInfo {
	_file = [LCSharedUtils.appGroupPath URLByAppendingPathComponent:@"ScreenShare.plist"];
	if (!_file) {
		NSString *text = @"No app group found. Reinstall and keep app extensions.";
		[self finishBroadcastWithError:[NSError errorWithDomain:@"ScreenShare" code:1 userInfo:@{NSLocalizedDescriptionKey: text}]];
		return;
	}
	[self save:@"Recording"];
}

- (void)broadcastPaused {
	[self save:@"Paused"];
}

- (void)broadcastResumed {
	[self save:@"Recording"];
}

- (void)broadcastFinished {
	[self save:@"Stopped"];
}

- (void)processSampleBuffer:(CMSampleBufferRef)buffer withType:(RPSampleBufferType)type {
	@synchronized (self) {
		if (type == RPSampleBufferTypeVideo) {
			CVImageBufferRef image = CMSampleBufferGetImageBuffer(buffer);
			if (!image) return;
			_frames++;
			_width = CVPixelBufferGetWidth(image);
			_height = CVPixelBufferGetHeight(image);
		} else {
			_audio++;
		}
		if (CFAbsoluteTimeGetCurrent() - _lastSave >= 1) [self save:@"Recording"];
	}
}

- (void)save:(NSString *)state {
	@synchronized (self) {
		if (!_file) return;
		_lastSave = CFAbsoluteTimeGetCurrent();
		_peak = MAX(_peak, usedMemory());
		NSDictionary *info = @{
			@"state": state,
			@"frames": @(_frames),
			@"audio": @(_audio),
			@"width": @(_width),
			@"height": @(_height),
			@"peak": @(_peak),
			@"date": NSDate.date
		};
		[info writeToURL:_file error:nil];
	}
}

@end
