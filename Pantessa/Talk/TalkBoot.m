// Squad ios-seamless, lane talk. Debug builds only. A Release build compiles nothing here
// (it is optimised and has assertions off, which is what the test below reads: the project
// defines DEBUG for Swift only), and if it ever did, the Swift class it looks for is inside
// `#if DEBUG` and would not be there.
//
// The one hook that shows the Talk harness (`-talk "<question>"`) without a line in the
// app's root view, which belongs to another lane. When the app becomes active it asks the
// Swift side (`TalkBoot.start`, in TalkDemo.swift) to put the harness up; that does
// nothing unless the launch argument is there. Delete this file and `TalkBoot` once the
// root view shows the harness itself, or once nobody needs the harness.

#if !defined(NS_BLOCK_ASSERTIONS) && !defined(__OPTIMIZE__)
#import <UIKit/UIKit.h>

@interface TalkBootLoader : NSObject
@end

@implementation TalkBootLoader

+ (void)load {
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        Class boot = NSClassFromString(@"TalkBoot");
        SEL start = NSSelectorFromString(@"start");
        if ([boot respondsToSelector:start]) {
            #pragma clang diagnostic push
            #pragma clang diagnostic ignored "-Warc-performSelector-leaks"
            [boot performSelector:start];
            #pragma clang diagnostic pop
        }
    }];
}

@end
#endif
