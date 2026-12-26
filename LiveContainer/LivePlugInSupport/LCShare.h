#pragma once

#import <Foundation/Foundation.h>
#import <CoreMedia/CoreMedia.h>

NSURL *LCShareFile(NSString *name);
void LCShareNote(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
void LCShareState(NSString *state);
void LCShareSample(CMSampleBufferRef buffer, NSInteger type);

void LCShareAppInit(NSURL *appURL, NSURL *homeURL);
void LCShareHelperInit(NSDictionary *request);
BOOL LCShareHelperLoaded(NSBundle *bundle);
Class LCShareGuestClass(void);

static NSString *const LCShareRequestFile = @"ScreenShareApp.plist";
static NSString *const LCShareStatusFile = @"ScreenShare.plist";
static NSString *const LCShareLogFile = @"ScreenShare.log";
