// Where Blood comes in, and what happens in between: the queue of events, the shortcut, Escape and the Dock.

#import "dive.h"
#import <Carbon/Carbon.h>

static NSMutableArray<NSDictionary *> *events;
static BOOL is_once, is_on;

BOOL dv_is_once(void) { return is_once; }
NSString *dv_setting(NSString *name) { return [NSUserDefaults.standardUserDefaults stringForKey:name] ?: @""; }

// MARK: Events

static BOOL is_of(NSDictionary *event, NSArray<NSString *> *kinds) { return [kinds containsObject:event[@"kind"]]; }

static void drop(NSArray<NSString *> *kinds) {
    [events filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *event, id _) { return !is_of(event, kinds); }]];
}

void dv_post(NSDictionary *event) {
    // Words that are still being heard only matter until there are newer ones.
    if (is_of(event, @[@"hearing", @"said"])) drop(@[@"hearing"]);
    [events addObject:event];
    // Wakes up `next`.
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:NO];
}

void dv_forget_answer(void) { drop(@[@"line", @"sent"]); }

void dv_typed(NSString *words) {
    if (![words stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) return;
    dv_begin();
    dv_post(@{@"kind": @"said", @"words": words, @"typed": @YES});
}

void dv_end(void) {
    is_on = NO;
    dv_ears_close();
    dv_hush();
    dv_draw(@{});
    dv_panel_show(@"off", @"");
    dv_post(@{@"kind": @"end"});
}

void dv_begin(void) {
    if (is_on || is_once) return;
    is_on = YES;
    dv_ears_open();
    dv_panel_open();
    dv_panel_show(@"listening", @"");
}

// MARK: The app

@interface DVApp : NSObject <NSApplicationDelegate>
@end

@implementation DVApp
- (BOOL)applicationShouldHandleReopen:(NSApplication *)app hasVisibleWindows:(BOOL)has {
    dv_begin();
    return NO;
}
@end

static OSStatus on_shortcut(EventHandlerCallRef next, EventRef event, void *data) {
    if (is_on) dv_end();
    else dv_begin();
    return noErr;
}

/// Two Escapes within a second end the session. Those that this program presses in apps itself do not count.
static void on_key(NSEvent *event) {
    static NSTimeInterval last;
    CGEventRef raw = event.CGEvent;
    if (raw && CGEventGetIntegerValueField(raw, kCGEventSourceUnixProcessID) == getpid()) return;
    if (event.keyCode != kVK_Escape) {
        last = 0;
        return;
    }
    if (event.isARepeat) return;
    if (event.timestamp - last < 1 && (is_on || is_once)) {
        last = 0;
        dv_end();
    } else {
        last = event.timestamp;
    }
}

static NSMenu *main_menu(void) {
    NSMenu *bar = [NSMenu new], *app = [NSMenu new], *edit = [[NSMenu alloc] initWithTitle:@"Edit"];
    [app addItemWithTitle:@"Quit BloodDive" action:@selector(terminate:) keyEquivalent:@"q"];
    [edit addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
    [edit addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [edit addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    [edit addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    [bar addItemWithTitle:@"" action:nil keyEquivalent:@""].submenu = app;
    [bar addItemWithTitle:@"Edit" action:nil keyEquivalent:@""].submenu = edit;
    return bar;
}

// MARK: What Blood calls, all from the main thread

static NSString *text_of(const uint8_t *words, size_t length) {
    return [[NSString alloc] initWithBytes:words length:length encoding:NSUTF8StringEncoding] ?: @"";
}

static id json_of(const uint8_t *words, size_t length) {
    id value = [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:words length:length] options:0 error:nil];
    return [value isKindOfClass:NSDictionary.class] ? value : @{};
}

static NSData *kept;

static size_t keep(NSData *answer) {
    kept = answer;
    return answer.length;
}

static size_t keep_json(id value) { return keep([NSJSONSerialization dataWithJSONObject:value options:0 error:nil]); }

void dive_take(uint8_t *answer, size_t length) { memcpy(answer, kept.bytes, MIN(length, kept.length)); }

void dive_start(bool has_voice) {
    events = [NSMutableArray array];
    is_once = !has_voice;
    static DVApp *delegate;
    delegate = [DVApp new];
    NSApplication *app = NSApplication.sharedApplication;
    app.delegate = delegate;
    app.activationPolicy = has_voice ? NSApplicationActivationPolicyRegular : NSApplicationActivationPolicyAccessory;
    app.mainMenu = main_menu();
    [app finishLaunching];
    [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^(NSEvent *event) { on_key(event); }];
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
        on_key(event);
        return event;
    }];
    if (is_once) return dv_panel_open();
    EventTypeSpec pressed = {kEventClassKeyboard, kEventHotKeyPressed};
    InstallApplicationEventHandler(on_shortcut, 1, &pressed, NULL, NULL);
    EventHotKeyRef shortcut;
    OSStatus status = RegisterEventHotKey(kVK_Space, controlKey | optionKey, (EventHotKeyID){'dive', 1}, GetApplicationEventTarget(), 0, &shortcut);
    if (status != noErr) NSLog(@"BloodDive: another app has the shortcut Control-Option-Space (%d)", (int)status);
    dv_begin();
}

size_t dive_next(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    do {
        @autoreleasepool {
            NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:events.count ? NSDate.distantPast : end inMode:NSDefaultRunLoopMode dequeue:YES];
            if (event) [NSApp sendEvent:event];
        }
    } while (!events.count && end.timeIntervalSinceNow > 0);
    if (!events.count) return 0;
    NSDictionary *first = events.firstObject;
    [events removeObjectAtIndex:0];
    return keep_json(first);
}

size_t dive_unread(void) {
    NSMutableArray *found = [NSMutableArray array];
    for (NSDictionary *event in events) if (is_of(event, @[@"said", @"end"])) [found addObject:event];
    return found.count ? keep_json(found) : 0;
}

void dive_put_back(const uint8_t *words, size_t length) { [events insertObject:@{@"kind": @"said", @"words": text_of(words, length), @"typed": @YES} atIndex:0]; }
void dive_send(const uint8_t *body, size_t length) { dv_send([NSData dataWithBytes:body length:length]); }
void dive_cancel(void) { dv_cancel(); }
void dive_say(const uint8_t *words, size_t length) { if (!is_once) dv_say(text_of(words, length)); }
void dive_hush(void) { dv_hush(); }
void dive_question(const uint8_t *words, size_t length) { dv_panel_question(text_of(words, length)); }
void dive_draw(const uint8_t *shapes, size_t length) { dv_draw(json_of(shapes, length)); }
void dive_style(const uint8_t *style, size_t length) { dv_panel_style(json_of(style, length)); }
size_t dive_setting(const uint8_t *name, size_t length) { return keep([dv_setting(text_of(name, length)) dataUsingEncoding:NSUTF8StringEncoding]); }

void dive_show(const uint8_t *state, size_t state_length, const uint8_t *words, size_t length) {
    NSString *name = text_of(state, state_length), *said = text_of(words, length);
    if (is_once) {
        // Without the panel to look at, the last thing said is what the shell gets.
        static NSString *last;
        if (said.length && ![name isEqual:@"thinking"]) last = said;
        if ([name isEqual:@"listening"] && last) fprintf(stderr, "%s\n", last.UTF8String);
    }
    // After an end it stays off until the person begins again.
    dv_panel_show(is_on || is_once ? name : @"off", said);
}
