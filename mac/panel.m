// The panel at the bottom of the screen: what is going on, what was heard, what is said, and a place to type.

#import "dive.h"

static const CGFloat WIDTH = 560;

@interface DVPanel : NSPanel
@end

@implementation DVPanel
// It takes keys for its text field without making this the active app.
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface DVFace : NSObject <NSTextFieldDelegate>
@end

@implementation DVFace {
    DVPanel *panel;
    NSView *back;
    NSStackView *rows, *choices;
    NSTextField *status, *caption, *entry;
}

+ (instancetype)shared {
    static DVFace *one;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ one = [self new]; });
    return one;
}

- (instancetype)init {
    self = [super init];
    status = [NSTextField labelWithString:@""];
    status.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    status.lineBreakMode = NSLineBreakByTruncatingHead;
    [status setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [status setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSButton *stop = [NSButton buttonWithTitle:@"Stop" target:self action:@selector(stop)];
    stop.controlSize = NSControlSizeSmall;
    stop.toolTip = @"Or press Escape twice";
    NSStackView *top = [NSStackView stackViewWithViews:@[status, stop]];

    caption = [NSTextField wrappingLabelWithString:@""];
    caption.selectable = NO;
    caption.maximumNumberOfLines = 10;
    caption.preferredMaxLayoutWidth = WIDTH - 32;

    NSButton *allow = [NSButton buttonWithTitle:@"Allow" target:self action:@selector(allow)];
    NSButton *refuse = [NSButton buttonWithTitle:@"No" target:self action:@selector(refuse)];
    choices = [NSStackView stackViewWithViews:@[allow, refuse]];

    entry = [NSTextField textFieldWithString:@""];
    entry.placeholderString = @"Say it, or type it here";
    entry.target = self;
    entry.action = @selector(enter);
    // Only Return sends it, and not a click elsewhere.
    entry.cell.sendsActionOnEndEditing = NO;

    rows = [NSStackView stackViewWithViews:@[top, caption, choices, entry]];
    rows.orientation = NSUserInterfaceLayoutOrientationVertical;
    rows.alignment = NSLayoutAttributeLeading;
    rows.edgeInsets = NSEdgeInsetsMake(12, 16, 12, 16);
    rows.translatesAutoresizingMaskIntoConstraints = NO;
    back = [NSView new];
    back.wantsLayer = YES;
    back.layer.cornerRadius = 16;
    [back addSubview:rows];
    [NSLayoutConstraint activateConstraints:@[
        [rows.topAnchor constraintEqualToAnchor:back.topAnchor], [rows.bottomAnchor constraintEqualToAnchor:back.bottomAnchor],
        [rows.leadingAnchor constraintEqualToAnchor:back.leadingAnchor], [rows.trailingAnchor constraintEqualToAnchor:back.trailingAnchor],
        [rows.widthAnchor constraintEqualToConstant:WIDTH],
        [top.widthAnchor constraintEqualToConstant:WIDTH - 32], [entry.widthAnchor constraintEqualToConstant:WIDTH - 32],
    ]];

    panel = [[DVPanel alloc] initWithContentRect:NSMakeRect(0, 0, WIDTH, 80) styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
    panel.title = @"BloodDive";
    panel.level = NSStatusWindowLevel;
    panel.opaque = NO;
    panel.backgroundColor = NSColor.clearColor;
    panel.hasShadow = YES;
    panel.hidesOnDeactivate = NO;
    panel.releasedWhenClosed = NO;
    panel.becomesKeyOnlyIfNeeded = YES;
    panel.movableByWindowBackground = YES;
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;
    panel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    panel.contentView = back;
    choices.hidden = YES;
    caption.hidden = YES;
    [self dress];
    return self;
}

- (void)dress {
    NSColor *text = dv_color(dv_setting(@"text_color")) ?: NSColor.whiteColor;
    caption.textColor = text;
    status.textColor = [text colorWithAlphaComponent:0.7];
    back.layer.backgroundColor = [(dv_color(dv_setting(@"background")) ?: [NSColor colorWithWhite:0.09 alpha:1]) colorWithAlphaComponent:0.94].CGColor;
    double size = [dv_setting(@"size") doubleValue];
    caption.font = [NSFont systemFontOfSize:size >= 11 && size <= 40 ? size : 17];
}

- (void)open {
    [self fit];
    NSRect screen = NSScreen.mainScreen.visibleFrame;
    [panel setFrameOrigin:NSMakePoint(NSMidX(screen) - WIDTH / 2, NSMinY(screen) + 24)];
    [panel orderFrontRegardless];
}

/// It grows upwards, from where the person put it.
- (void)fit {
    [back layoutSubtreeIfNeeded];
    NSRect frame = panel.frame;
    frame.size = NSMakeSize(WIDTH, rows.fittingSize.height);
    [panel setFrame:frame display:YES];
    [panel invalidateShadow];
}

- (void)show:(NSString *)name words:(NSString *)words {
    // Nobody should think they are heard when they are not.
    if ([name isEqual:@"listening"] && !dv_is_once() && !dv_ears_are_open()) name = @"deaf";
    NSDictionary *titles = @{
        @"listening": dv_is_once() ? @"○ Done" : @"● Listening", @"thinking": @"◐ Thinking…", @"working": @"▶ Working — talk to change course",
        @"speaking": @"● Speaking", @"off": @"○ Off — ⌃⌥Space to start", @"deaf": @"○ Can’t hear you — type to me",
    };
    status.stringValue = titles[name] ?: name;
    choices.hidden = YES;
    // What was said last stays until there is something new.
    if (words.length) caption.stringValue = words;
    caption.hidden = caption.stringValue.length == 0;
    [self fit];
}

- (void)hearing:(NSString *)words { status.stringValue = [@"● " stringByAppendingString:words]; }

- (void)question:(NSString *)words {
    status.stringValue = @"⚠ Say “allow” or “no”";
    caption.stringValue = words;
    caption.hidden = choices.hidden = NO;
    [self fit];
}

- (void)stop { dv_end(); }
- (void)allow { dv_typed(@"allow"); }
- (void)refuse { dv_typed(@"no"); }

- (void)enter {
    NSString *words = entry.stringValue;
    entry.stringValue = @"";
    dv_typed(words);
}

@end

NSColor *dv_color(NSString *name) {
    if (![name isKindOfClass:NSString.class] || name.length != 7 || ![name hasPrefix:@"#"]) return nil;
    unsigned value = 0;
    NSScanner *scanner = [NSScanner scannerWithString:[name substringFromIndex:1]];
    if (![scanner scanHexInt:&value] || !scanner.isAtEnd) return nil;
    return [NSColor colorWithSRGBRed:(value >> 16 & 255) / 255.0 green:(value >> 8 & 255) / 255.0 blue:(value & 255) / 255.0 alpha:1];
}

void dv_panel_open(void) { [DVFace.shared open]; }
void dv_panel_show(NSString *state, NSString *words) { [DVFace.shared show:state words:words]; }
void dv_panel_hearing(NSString *words) { [DVFace.shared hearing:words]; }
void dv_panel_question(NSString *words) { [DVFace.shared question:words]; }

void dv_panel_style(NSDictionary *style) {
    NSUserDefaults *settings = NSUserDefaults.standardUserDefaults;
    for (NSString *name in @[@"text_color", @"background"]) if (dv_color(style[name])) [settings setObject:style[name] forKey:name];
    if ([style[@"size"] isKindOfClass:NSNumber.class]) [settings setObject:style[@"size"] forKey:@"size"];
    if ([style[@"aloud"] isKindOfClass:NSNumber.class]) [settings setObject:[style[@"aloud"] boolValue] ? @"0" : @"1" forKey:@"silent"];
    [DVFace.shared dress];
    [DVFace.shared fit];
}
