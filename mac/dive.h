// The macOS half of BloodDive. It hears, speaks, shows and sends; what any of it means is decided in Blood.

#pragma once

#import <AppKit/AppKit.h>

// dive.m

/// Puts something that happened where Blood finds it. From the main thread.
void dv_post(NSDictionary *event);
/// Forgets what came of a request that is over.
void dv_forget_answer(void);
/// Ends the session: the hands stop, the microphone goes off and the drawings go away.
void dv_end(void);
/// Starts listening again after an end.
void dv_begin(void);
/// The person typed or clicked something that counts as their words.
void dv_typed(NSString *words);
/// Whether the program does one thing and ends, with no microphone.
BOOL dv_is_once(void);
NSString *dv_setting(NSString *name);

// ears.m

void dv_ears_open(void);
void dv_ears_close(void);
BOOL dv_ears_are_open(void);

// mouth.m

void dv_say(NSString *words);
void dv_hush(void);
/// What is being said aloud, or was until a moment ago.
NSString *dv_spoken(void);

// panel.m

void dv_panel_open(void);
void dv_panel_show(NSString *state, NSString *words);
void dv_panel_hearing(NSString *words);
void dv_panel_question(NSString *words);
void dv_panel_style(NSDictionary *style);
/// A colour written as #RRGGBB, or nil.
NSColor *dv_color(NSString *name);

// drawing.m

void dv_draw(NSDictionary *drawing);

// wire.m

void dv_send(NSData *body);
void dv_cancel(void);
