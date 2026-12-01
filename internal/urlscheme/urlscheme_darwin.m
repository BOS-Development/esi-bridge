// Apple Event handler for kAEGetURL: this is how macOS delivers a
// eveauth-proxy:// URL to ESI Bridge when it's already running, instead of
// spawning a new process (which is what Windows/Linux do). It's registered
// independently of fyne.io/systray's own NSApplication delegate (see
// systray_darwin.m), so it doesn't conflict with it — NSAppleEventManager
// handlers aren't tied to the app delegate.
#import <Cocoa/Cocoa.h>
#import <CoreServices/CoreServices.h>
#include "_cgo_export.h"

@interface ESIProxyURLEventHandler : NSObject
- (void)handleGetURLEvent:(NSAppleEventDescriptor *)event withReplyEvent:(NSAppleEventDescriptor *)replyEvent;
@end

@implementation ESIProxyURLEventHandler
- (void)handleGetURLEvent:(NSAppleEventDescriptor *)event withReplyEvent:(NSAppleEventDescriptor *)replyEvent {
  NSString *urlString = [[event paramDescriptorForKeyword:keyDirectObject] stringValue];
  goHandleAuthCallbackURL((char *)[urlString UTF8String]);
}
@end

static ESIProxyURLEventHandler *esiProxyURLEventHandler;

// esiproxy_setDefaultURLSchemeHandler makes the running .app bundle the
// current user's default handler for the given URL scheme. Registering the
// bundle (lsregister -f) only adds it as *a* candidate: when older builds
// under a different bundle id still claim the same scheme — which the
// esi-proxy → esi-bridge rename left behind in the Launch Services database
// (stale "ESI Proxy.app" copies in the Trash, mounted disk images, etc.) —
// Launch Services can keep routing eveauth-proxy:// callbacks to one of those
// instead. Setting the default pins the scheme to this binary.
void esiproxy_setDefaultURLSchemeHandler(const char *scheme) {
  if (scheme == NULL) {
    return;
  }
  NSString *bundleID = [[NSBundle mainBundle] bundleIdentifier];
  if (bundleID == nil) {
    return;
  }
  NSString *s = [NSString stringWithUTF8String:scheme];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
  // Deprecated since macOS 12 but still the only API to set this, and still
  // honored. The modern replacement is app-facing UI (NSWorkspace prompts),
  // which isn't usable for a headless background re-registration.
  LSSetDefaultHandlerForURLScheme((__bridge CFStringRef)s, (__bridge CFStringRef)bundleID);
#pragma clang diagnostic pop
}

void esiproxy_installURLEventHandler(void) {
  // Dispatched onto the main queue for two reasons: it's the safe way to
  // touch Cocoa-adjacent APIs regardless of which thread calls this, and —
  // more importantly — it must run *after* NSApplication has finished its
  // own startup (which installs a default kAEGetURL handler of its own),
  // so ours registers last and wins instead of getting silently overwritten.
  dispatch_async(dispatch_get_main_queue(), ^{
    esiProxyURLEventHandler = [[ESIProxyURLEventHandler alloc] init];
    [[NSAppleEventManager sharedAppleEventManager]
        setEventHandler:esiProxyURLEventHandler
            andSelector:@selector(handleGetURLEvent:withReplyEvent:)
          forEventClass:kInternetEventClass
             andEventID:kAEGetURL];
  });
}
