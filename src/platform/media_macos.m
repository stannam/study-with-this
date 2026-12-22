#import <Foundation/Foundation.h>
#import <MediaPlayer/MediaPlayer.h>
#include <SDL_log.h>
#include "media.h"

static Uint32 event_type;
static id play_token, pause_token, toggle_token;

void media_init(void) {
    event_type = SDL_RegisterEvents(1);
    if (event_type == (Uint32)-1) {
        SDL_Log("Now Playing unavailable: no SDL event ID");
        event_type = 0;
    }
}

// Safe to call from a remote control or audio callback.
static bool send_event(MediaCommand command) {
    if (!event_type) return false;
    SDL_Event event = {0};
    event.type = event_type;
    event.user.code = command;
    return SDL_PushEvent(&event) == 1;
}

void media_failed(void) {
    send_event(SWT_AUDIO_FAILED);
}

MediaCommand media_command(const SDL_Event *event) {
    if (!play_token || event->type != event_type) return SWT_NONE;
    return (MediaCommand)event->user.code;
}

static id swt_register_command(MPRemoteCommand *command, MediaCommand action) {
    command.enabled = YES;
    return [command addTargetWithHandler:
        ^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
            return send_event(action)
                ? MPRemoteCommandHandlerStatusSuccess
                : MPRemoteCommandHandlerStatusCommandFailed;
        }];
}

void media_update(bool muted) {
    // Only an unmuted start can create a new Now Playing entry.
    if (!event_type || (muted && !play_token)) return;

    @autoreleasepool {
        MPNowPlayingInfoCenter *info = [MPNowPlayingInfoCenter defaultCenter];
        if (!play_token) {
            MPRemoteCommandCenter *c = [MPRemoteCommandCenter sharedCommandCenter];
            play_token   = swt_register_command(c.playCommand, SWT_PLAY);
            pause_token  = swt_register_command(c.pauseCommand, SWT_PAUSE);
            toggle_token = swt_register_command(c.togglePlayPauseCommand, SWT_TOGGLE);
            info.nowPlayingInfo = @{ MPMediaItemPropertyTitle: @"Study With This" };
        }
        info.playbackState = muted ? MPNowPlayingPlaybackStatePaused
                                   : MPNowPlayingPlaybackStatePlaying;
    }
}

void media_clear(void) {
    if (!play_token) return;
    @autoreleasepool {
        MPNowPlayingInfoCenter *info = [MPNowPlayingInfoCenter defaultCenter];
        info.playbackState = MPNowPlayingPlaybackStateStopped;
        info.nowPlayingInfo = nil;

        MPRemoteCommandCenter *c = [MPRemoteCommandCenter sharedCommandCenter];
        [c.playCommand removeTarget:play_token];
        [c.pauseCommand removeTarget:pause_token];
        [c.togglePlayPauseCommand removeTarget:toggle_token];
        play_token = pause_token = toggle_token = nil;
        SDL_FlushEvent(event_type);
    }
}