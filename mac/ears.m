// Turns speech into words, on this Mac where the language allows it. A pause ends a sentence.

#import "dive.h"
#import <AVFoundation/AVFoundation.h>
#import <Speech/Speech.h>

static const NSTimeInterval PAUSE = 0.8;

@interface DVEars : NSObject
/// Where the microphone's sound goes now. It is read on the audio thread.
@property (atomic, strong) SFSpeechAudioBufferRecognitionRequest *request;
@end

@implementation DVEars {
    AVAudioEngine *engine;
    SFSpeechRecognizer *recognizer;
    SFSpeechRecognitionTask *task;
    NSTimer *silence;
    NSString *heard, *spoken;
    /// Goes up with every sentence, so that what comes late for an earlier one is known.
    NSUInteger turn;
    NSUInteger failures;
    BOOL is_open, has_tap;
}

+ (instancetype)shared {
    static DVEars *one;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ one = [self new]; });
    return one;
}

- (instancetype)init {
    self = [super init];
    [NSNotificationCenter.defaultCenter addObserverForName:AVAudioEngineConfigurationChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        // Headphones came or went.
        if (self->is_open && note.object == self->engine) {
            [self silenceMicrophone];
            [self start];
        }
    }];
    return self;
}

- (void)open {
    if (is_open) return;
    is_open = YES;
    [SFSpeechRecognizer requestAuthorization:^(SFSpeechRecognizerAuthorizationStatus status) {
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(BOOL is_allowed) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!self->is_open) return;
                if (status == SFSpeechRecognizerAuthorizationStatusAuthorized && is_allowed) return [self start];
                self->is_open = NO;
                dv_panel_show(@"deaf", @"To hear you, BloodDive needs Microphone and Speech Recognition in System Settings, under Privacy & Security. You can type meanwhile.");
            });
        }];
    }];
}

- (BOOL)isOpen { return is_open; }

- (void)close {
    is_open = NO;
    [self silenceMicrophone];
}

- (void)silenceMicrophone {
    turn++;
    [silence invalidate];
    [task cancel];
    task = nil;
    self.request = nil;
    if (has_tap) [engine.inputNode removeTapOnBus:0];
    has_tap = NO;
    [engine stop];
    engine = nil;
}

- (void)start {
    NSString *language = dv_setting(@"language");
    recognizer = language.length ? [[SFSpeechRecognizer alloc] initWithLocale:[NSLocale localeWithLocaleIdentifier:language]] : [SFSpeechRecognizer new];
    recognizer = recognizer ?: [[SFSpeechRecognizer alloc] initWithLocale:[NSLocale localeWithLocaleIdentifier:@"en-US"]];
    if (!recognizer.supportsOnDeviceRecognition && ![dv_setting(@"online_speech") boolValue]) {
        is_open = NO;
        return dv_panel_show(@"deaf", @"This Mac can't recognize your language without sending your voice to Apple. Turn on Dictation for it in System Settings, or see the README. You can type meanwhile.");
    }
    engine = [AVAudioEngine new];
    AVAudioFormat *format = [engine.inputNode outputFormatForBus:0];
    if (format.sampleRate <= 0 || format.channelCount == 0) {
        is_open = NO;
        return dv_panel_show(@"deaf", @"There is no microphone. You can type.");
    }
    __weak DVEars *ears = self;
    [engine.inputNode installTapOnBus:0 bufferSize:1024 format:format block:^(AVAudioPCMBuffer *sound, AVAudioTime *when) { [ears.request appendAudioPCMBuffer:sound]; }];
    has_tap = YES;
    [self listen];
    NSError *error;
    [engine prepare];
    if (![engine startAndReturnError:&error]) {
        [self close];
        dv_panel_show(@"deaf", [NSString stringWithFormat:@"The microphone did not start: %@", error.localizedDescription]);
    }
}

/// Listens for the next sentence.
- (void)listen {
    [silence invalidate];
    [task cancel];
    NSUInteger now = ++turn;
    heard = @"";
    spoken = @"";
    SFSpeechAudioBufferRecognitionRequest *request = [SFSpeechAudioBufferRecognitionRequest new];
    request.shouldReportPartialResults = YES;
    request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition;
    request.addsPunctuation = YES;
    request.taskHint = SFSpeechRecognitionTaskHintDictation;
    self.request = request;
    task = [recognizer recognitionTaskWithRequest:request resultHandler:^(SFSpeechRecognitionResult *result, NSError *error) {
        NSString *words = result.bestTranscription.formattedString;
        BOOL is_final = result.isFinal;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (now != self->turn || !self->is_open) return;
            if (words.length) [self hear:words];
            if (is_final) [self finish];
            else if (error) [self recover:now];
        });
    }];
}

- (void)hear:(NSString *)words {
    failures = 0;
    if ([words isEqual:heard]) return;
    heard = words;
    NSString *own = dv_spoken();
    if (own.length) spoken = own;
    dv_panel_hearing(words);
    dv_post(@{@"kind": @"hearing", @"words": words, @"spoken": spoken});
    [silence invalidate];
    silence = [NSTimer scheduledTimerWithTimeInterval:PAUSE repeats:NO block:^(NSTimer *timer) { [self finish]; }];
}

- (void)finish {
    if (heard.length) dv_post(@{@"kind": @"said", @"words": heard, @"spoken": spoken});
    [self listen];
}

/// Recognition ends by itself when nobody speaks for a while. It begins again, more slowly when that keeps happening.
- (void)recover:(NSUInteger)now {
    if (heard.length) return [self finish];
    double wait = MIN(5, 0.2 * pow(2, MIN(failures++, 8)));
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (now == self->turn && self->is_open) [self listen]; });
}

@end

void dv_ears_open(void) { [DVEars.shared open]; }
void dv_ears_close(void) { [DVEars.shared close]; }
BOOL dv_ears_are_open(void) { return [DVEars.shared isOpen]; }
