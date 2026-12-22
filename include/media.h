#ifndef SWT_MEDIA_H
#define SWT_MEDIA_H

#include <stdbool.h>
#include <SDL_events.h>

typedef enum {
    SWT_NONE, SWT_PLAY, SWT_PAUSE, SWT_TOGGLE, SWT_AUDIO_FAILED
} MediaCommand;

#ifdef __APPLE__
void media_init(void);
void media_update(bool muted);
void media_clear(void);
void media_failed(void);
MediaCommand media_command(const SDL_Event *event);
#else
static inline void media_init(void) {}
static inline void media_update(bool muted) { (void)muted; }
static inline void media_clear(void) {}
static inline void media_failed(void) {}
static inline MediaCommand media_command(const SDL_Event *event) {
    (void)event;
    return SWT_NONE;
}
#endif

#endif