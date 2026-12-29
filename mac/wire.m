// Sends requests to Claude, and passes on the lines of the answer as they come. The API key never leaves this file.

#import "dive.h"
#import <Security/Security.h>

static NSString *const ADDRESS = @"https://api.anthropic.com/v1/messages";
static const NSUInteger TRIES = 3;

// MARK: The key

static NSString *key;

static NSMutableDictionary *key_query(void) {
    return [@{(id)kSecClass: (id)kSecClassGenericPassword, (id)kSecAttrService: @"BloodDive", (id)kSecAttrAccount: @"anthropic"} mutableCopy];
}

static NSString *kept_key(void) {
    NSMutableDictionary *query = key_query();
    query[(id)kSecReturnData] = @YES;
    CFTypeRef found = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &found) != errSecSuccess) return nil;
    return [[NSString alloc] initWithData:CFBridgingRelease(found) encoding:NSUTF8StringEncoding];
}

static NSString *asked_key(void) {
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"BloodDive needs a Claude API key";
    alert.informativeText = @"Make one at platform.claude.com. It is kept in your Keychain, and only ever sent to Anthropic.";
    NSSecureTextField *field = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(0, 0, 300, 24)];
    alert.accessoryView = field;
    [alert addButtonWithTitle:@"Save"];
    [alert addButtonWithTitle:@"Cancel"];
    alert.window.initialFirstResponder = field;
    [NSApp activate];
    if ([alert runModal] != NSAlertFirstButtonReturn) return nil;
    NSString *given = [field.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!given.length) return nil;
    NSMutableDictionary *item = key_query();
    SecItemDelete((__bridge CFDictionaryRef)item);
    item[(id)kSecValueData] = [given dataUsingEncoding:NSUTF8StringEncoding];
    OSStatus status = SecItemAdd((__bridge CFDictionaryRef)item, NULL);
    if (status != errSecSuccess) NSLog(@"BloodDive: the key could not be kept in the Keychain (%d)", (int)status);
    return given;
}

/// `is_refused` after the last one was not accepted, so that the person is asked for another.
static NSString *current_key(BOOL is_refused) {
    if (is_refused) return key = dv_is_once() ? nil : asked_key();
    if (!key.length) key = NSProcessInfo.processInfo.environment[@"ANTHROPIC_API_KEY"];
    if (!key.length) key = kept_key();
    if (!key.length && !dv_is_once()) key = asked_key();
    return key;
}

/// A stand-in for the model on this very Mac, for tests. Nothing else can be named, so the key cannot be led astray.
static NSURL *stand_in(void) {
    NSURL *url = [NSURL URLWithString:NSProcessInfo.processInfo.environment[@"BLOODDIVE_STAND_IN"] ?: @""];
    return [url.scheme isEqual:@"http"] && [url.host isEqual:@"127.0.0.1"] ? url : nil;
}

// MARK: Requests

static void sent(NSInteger status, NSString *words) { dv_post(@{@"kind": @"sent", @"status": @(status), @"words": words ?: @""}); }

@interface DVWire : NSObject <NSURLSessionDataDelegate>
@end

@implementation DVWire {
    NSURLSession *session;
    NSURLSessionDataTask *task;
    NSURLRequest *request;
    NSMutableData *rest;
    NSUInteger turn, tries;
    BOOL has_answer, is_refused;
}

+ (instancetype)shared {
    static DVWire *one;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ one = [self new]; });
    return one;
}

- (instancetype)init {
    self = [super init];
    NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    configuration.timeoutIntervalForRequest = 120;
    session = [NSURLSession sessionWithConfiguration:configuration delegate:self delegateQueue:NSOperationQueue.mainQueue];
    return self;
}

- (void)cancel {
    turn++;
    [task cancel];
    task = nil;
    dv_forget_answer();
}

- (void)send:(NSData *)body {
    [self cancel];
    NSURL *local = stand_in();
    NSString *secret = local ? @"none" : current_key(is_refused);
    is_refused = NO;
    if (!secret.length) return sent(0, @"There is no API key yet.");
    NSMutableURLRequest *next = [NSMutableURLRequest requestWithURL:local ?: [NSURL URLWithString:ADDRESS]];
    next.HTTPMethod = @"POST";
    next.HTTPBody = body;
    [next setValue:@"application/json" forHTTPHeaderField:@"content-type"];
    [next setValue:secret forHTTPHeaderField:@"x-api-key"];
    [next setValue:@"2026-10-21" forHTTPHeaderField:@"anthropic-version"];
    [next setValue:@"server-side-fallback-2026-07-01,thinking-display-updates-2026-08-18" forHTTPHeaderField:@"anthropic-beta"];
    request = next;
    tries = 0;
    [self try];
}

- (void)try {
    tries++;
    rest = [NSMutableData data];
    has_answer = NO;
    task = [session dataTaskWithRequest:request];
    [task resume];
}

/// Tries again a little later, unless that was tried enough or something else was sent.
- (BOOL)retryAfter:(double)seconds {
    if (tries >= TRIES) return NO;
    NSUInteger now = turn;
    double wait = seconds > 0 ? MIN(seconds, 20) : pow(2, tries - 1);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (now == self->turn) [self try]; });
    return YES;
}

- (void)URLSession:(NSURLSession *)from task:(NSURLSessionTask *)one willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)next completionHandler:(void (^)(NSURLRequest *))handler {
    // The key goes nowhere else.
    handler(nil);
}

- (void)URLSession:(NSURLSession *)from dataTask:(NSURLSessionDataTask *)one didReceiveData:(NSData *)data {
    if (one != task) return;
    [rest appendData:data];
    if (((NSHTTPURLResponse *)one.response).statusCode != 200) return;
    has_answer = YES;
    const char *bytes = rest.bytes;
    NSUInteger start = 0;
    for (NSUInteger n = 0; n < rest.length; n++) {
        if (bytes[n] != '\n') continue;
        NSString *line = [[NSString alloc] initWithBytes:bytes + start length:n - start encoding:NSUTF8StringEncoding];
        if ([line hasPrefix:@"data:"]) dv_post(@{@"kind": @"line", @"words": line});
        start = n + 1;
    }
    [rest replaceBytesInRange:NSMakeRange(0, start) withBytes:NULL length:0];
}

- (void)URLSession:(NSURLSession *)from task:(NSURLSessionTask *)one didCompleteWithError:(NSError *)error {
    if (one != task) return;
    task = nil;
    NSHTTPURLResponse *response = (NSHTTPURLResponse *)one.response;
    if (error) {
        if (has_answer || ![self retryAfter:0]) sent(0, error.localizedDescription);
        return;
    }
    NSInteger status = response.statusCode;
    if (status == 200) return sent(200, @"");
    if ((status == 429 || status >= 500) && [self retryAfter:[[response valueForHTTPHeaderField:@"retry-after"] doubleValue]]) return;
    is_refused = status == 401;
    id answer = [NSJSONSerialization JSONObjectWithData:rest options:0 error:nil];
    id problem = [answer isKindOfClass:NSDictionary.class] ? answer[@"error"] : nil;
    id message = [problem isKindOfClass:NSDictionary.class] ? problem[@"message"] : nil;
    sent(status, [message isKindOfClass:NSString.class] ? message : @"");
}

@end

void dv_send(NSData *body) { [DVWire.shared send:body]; }
void dv_cancel(void) { [DVWire.shared cancel]; }
