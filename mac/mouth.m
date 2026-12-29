// Says things aloud, and remembers what, so that the ears can tell it from the person.

#import "dive.h"
#import <AVFoundation/AVFoundation.h>

/// How long after its end the microphone may still be hearing it.
static const NSTimeInterval LINGER = 1.0;

@interface DVMouth : NSObject <AVSpeechSynthesizerDelegate>
@end

@implementation DVMouth {
    AVSpeechSynthesizer *voice;
    NSMutableString *spoken;
    NSUInteger waiting;
    NSTimeInterval ended;
}

+ (instancetype)shared {
    static DVMouth *one;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ one = [self new]; });
    return one;
}

- (instancetype)init {
    self = [super init];
    voice = [AVSpeechSynthesizer new];
    voice.delegate = self;
    spoken = [NSMutableString string];
    return self;
}

- (void)say:(NSString *)words {
    if ([dv_setting(@"silent") boolValue]) return;
    if (!self.spoken.length) [spoken setString:@""];
    [spoken appendFormat:@" %@", words];
    waiting++;
    AVSpeechUtterance *utterance = [AVSpeechUtterance speechUtteranceWithString:words];
    utterance.prefersAssistiveTechnologySettings = NO;
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.1f;
    [voice speakUtterance:utterance];
}

- (void)hush { [voice stopSpeakingAtBoundary:AVSpeechBoundaryImmediate]; }

- (void)over {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->waiting) self->waiting--;
        self->ended = NSProcessInfo.processInfo.systemUptime;
    });
}

- (void)speechSynthesizer:(AVSpeechSynthesizer *)synthesizer didFinishSpeechUtterance:(AVSpeechUtterance *)utterance { [self over]; }
- (void)speechSynthesizer:(AVSpeechSynthesizer *)synthesizer didCancelSpeechUtterance:(AVSpeechUtterance *)utterance { [self over]; }

- (NSString *)spoken { return waiting || NSProcessInfo.processInfo.systemUptime - ended < LINGER ? [spoken copy] : @""; }

@end

void dv_say(NSString *words) { [DVMouth.shared say:words]; }
void dv_hush(void) { [DVMouth.shared hush]; }
NSString *dv_spoken(void) { return [DVMouth.shared spoken]; }
