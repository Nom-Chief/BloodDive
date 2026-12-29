// Draws over the whole main screen, for the person to look at. Clicks go through it.

#import "dive.h"
#import <QuartzCore/QuartzCore.h>

@interface DVSheet : NSView
@end

@implementation DVSheet
- (BOOL)isFlipped { return YES; }
@end

static NSPanel *sheet;
static NSUInteger turn;

static double number(NSDictionary *shape, NSString *name) { return [shape[name] doubleValue]; }

static CGPathRef path_of(NSDictionary *shape) CF_RETURNS_RETAINED {
    double x = number(shape, @"x"), y = number(shape, @"y"), width = number(shape, @"width"), height = number(shape, @"height");
    NSString *kind = shape[@"kind"];
    CGRect around = CGRectInset(CGRectMake(x - width / 2, y - height / 2, width, height), -8, -8);
    if ([kind isEqual:@"circle"]) return CGPathCreateWithEllipseInRect(around, NULL);
    if ([kind isEqual:@"box"]) return CGPathCreateWithRoundedRect(around, MIN(8, around.size.width / 2), MIN(8, around.size.height / 2), NULL);
    CGMutablePathRef path = CGPathCreateMutable();
    if ([kind isEqual:@"arrow"]) {
        // It comes from the lower right, or from where there is room.
        double across = x + 90 < sheet.frame.size.width ? 1 : -1, down = y + 90 < sheet.frame.size.height ? 1 : -1;
        CGPathMoveToPoint(path, NULL, x + 80 * across, y + 80 * down);
        CGPathAddLineToPoint(path, NULL, x, y);
        CGPathMoveToPoint(path, NULL, x + 26 * across, y);
        CGPathAddLineToPoint(path, NULL, x, y);
        CGPathAddLineToPoint(path, NULL, x, y + 26 * down);
    }
    return path;
}

static void add(NSDictionary *shape, CALayer *on, CGFloat scale) {
    NSColor *color = dv_color(shape[@"color"]) ?: NSColor.systemRedColor;
    CGPathRef path = path_of(shape);
    CGRect frame = CGPathIsEmpty(path) ? CGRectMake(number(shape, @"x"), number(shape, @"y"), 0, 0) : CGPathGetBoundingBox(path);
    CAShapeLayer *line = [CAShapeLayer layer];
    line.path = path;
    CGPathRelease(path);
    line.fillColor = nil;
    line.strokeColor = color.CGColor;
    line.lineWidth = 4;
    line.lineCap = kCALineCapRound;
    line.lineJoin = kCALineJoinRound;
    line.shadowOpacity = 0.5;
    line.shadowRadius = 3;
    line.shadowOffset = CGSizeZero;
    [on addSublayer:line];
    CABasicAnimation *stroke = [CABasicAnimation animationWithKeyPath:@"strokeEnd"];
    stroke.fromValue = @0;
    stroke.duration = 0.35;
    [line addAnimation:stroke forKey:@"stroke"];

    NSString *words = shape[@"text"];
    if (![words isKindOfClass:NSString.class] || !words.length) return;
    NSFont *font = [NSFont systemFontOfSize:16 weight:NSFontWeightSemibold];
    NSSize size = [words sizeWithAttributes:@{NSFontAttributeName: font}];
    double width = ceil(size.width) + 16, height = ceil(size.height) + 8;
    double left = MAX(4, MIN(CGRectGetMinX(frame), on.bounds.size.width - width - 4));
    double top = CGRectGetMaxY(frame) + 8;
    if (top + height > on.bounds.size.height) top = MAX(4, CGRectGetMinY(frame) - height - 8);
    CALayer *tag = [CALayer layer];
    tag.frame = CGRectMake(left, top, width, height);
    tag.cornerRadius = 8;
    tag.backgroundColor = [NSColor colorWithWhite:0.09 alpha:0.94].CGColor;
    CATextLayer *label = [CATextLayer layer];
    label.font = (__bridge CFTypeRef)font;
    label.fontSize = font.pointSize;
    label.string = words;
    label.foregroundColor = NSColor.whiteColor.CGColor;
    label.contentsScale = scale;
    label.frame = CGRectMake(8, 4, width - 16 + 1, height - 8);
    [tag addSublayer:label];
    [on addSublayer:tag];
}

/// Shows shapes for some seconds in place of those there are. None at all takes them away.
void dv_draw(NSDictionary *drawing) {
    NSArray<NSDictionary *> *shapes = drawing[@"shapes"];
    NSUInteger now = ++turn;
    if (!shapes.count) return [sheet orderOut:nil];
    if (!sheet) {
        sheet = [[NSPanel alloc] initWithContentRect:NSZeroRect styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
        sheet.opaque = NO;
        sheet.backgroundColor = NSColor.clearColor;
        sheet.hasShadow = NO;
        sheet.ignoresMouseEvents = YES;
        sheet.hidesOnDeactivate = NO;
        sheet.releasedWhenClosed = NO;
        sheet.level = NSScreenSaverWindowLevel;
        sheet.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorStationary | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;
    }
    NSScreen *screen = NSScreen.screens.firstObject;
    [sheet setFrame:screen.frame display:NO];
    DVSheet *paper = [[DVSheet alloc] initWithFrame:NSMakeRect(0, 0, screen.frame.size.width, screen.frame.size.height)];
    paper.wantsLayer = YES;
    sheet.contentView = paper;
    [sheet orderFrontRegardless];
    for (NSDictionary *shape in shapes) add(shape, paper.layer, screen.backingScaleFactor);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)([drawing[@"seconds"] doubleValue] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (now == turn) [sheet orderOut:nil]; });
}
