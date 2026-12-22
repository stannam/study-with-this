#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>
#include <sys/time.h>

#include "pomodoro.h"
#include "settings.h"
#include "graphics.h"
#include "music.h"
#include "media.h"

// Get current time in seconds with sub-second precision
double get_time_now(void) {
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return tv.tv_sec + tv.tv_usec / 1000000.0;
}

// Run a timer until end_time, updating the graphics every 500ms
// duration_seconds is the total length of the session in seconds
int run_timer(double       end_time,
               TimerType    type,
               int          duration_seconds,
               int          current_session,
               const time_t *session_starts,
               const time_t *session_ends,
               int          num_sessions)
{
    bool music_started = false;
    SDL_Event event;

    while (1) {
        // audio control
        if (type == WORK) {
            if (is_alarm_playing()) {
                if (music_started) media_clear();
                stop_lofi();
                music_started = false;
            } else if (!music_started) {
                play_lofi();
                music_started = true;
                if (is_lofi_playing()) media_update(is_muted());
            }
            track_scroll += 10;
        }

        // Handle window events to keep the window responsive
        while (SDL_PollEvent(&event)) {
            if (event.type == SDL_QUIT) {
                media_clear();
                stop_lofi();
                return 1;
            }

            MediaCommand cmd = media_command(&event);
            if (event.type == SDL_KEYDOWN) {
                SDL_Keycode key = event.key.keysym.sym;
                if (key == SDLK_m && !event.key.repeat) cmd = SWT_TOGGLE;
                if (key == SDLK_LEFTBRACKET)  adjust_volume(-8);
                if (key == SDLK_RIGHTBRACKET) adjust_volume(+8);
            }

            if (cmd == SWT_AUDIO_FAILED) {
                media_clear();
                continue;
            }

            if (cmd == SWT_TOGGLE ||
                (cmd == SWT_PLAY  && is_muted()) ||
                (cmd == SWT_PAUSE && !is_muted())) {
                toggle_mute();
                if (type == WORK && is_lofi_playing()) {
                    media_update(is_muted());
                }
            }
        }

        double now = get_time_now();
        double remaining = end_time - now;
        if (remaining <= 0.0) {
            remaining = 0.0;
        }

        // Compute fraction of time left
        double fraction = remaining / (double)duration_seconds;
        if (fraction < 0.0) fraction = 0.0;
        if (fraction > 1.0) fraction = 1.0;

        int seconds_left = (int)remaining;

        // Draw frame
        graphics_begin_frame();
        draw_pie(fraction, type);
        render_countdown(seconds_left, type);
        draw_panel(
            (time_t)time(NULL),      // current time
            current_session,         // from run_pomodoro()
            session_starts,          // array
            session_ends,            // array
            num_sessions
        );
        graphics_end_frame();

        // Break loop when timer expires
        if (remaining <= 0.0) {
            break;
        }

        SDL_Delay(500);
    }
    if (type == WORK) media_clear();
    return 0;
}

// Run full Pomodoro sequence based on settings
int run_pomodoro(const Settings *settings, time_t base) {
    int n = settings->num_sessions;
    time_t session_starts[n];
    time_t session_ends[n];

    // compute all session times in advance
    session_starts[0] = base;
    session_ends  [0] = base + settings->work_time * 60;

    for (int session = 1; session < n; session++) {
        session_starts[session] = session_ends[session-1] + settings->break_time * 60;
        session_ends  [session] = session_starts[session] + settings->work_time * 60;
    }

    // actually running the sessions
    for (int session = 0; session < n; session++) {
        // Work session
        if (run_timer(
          (double)session_ends[session],  // end_time
          WORK,                           // type
          settings->work_time * 60,       // duration
          session,                        // current_session
          session_starts,                 // array of starts
          session_ends,                   // array of ends
          n                               // total sessions
        ) == 1) return 1;  // Quit if run_timer returns 1, which means a premature exit

        // stop the lofi and trigger alarm
        stop_lofi();
        play_alarm();

        // Break (except after the last session)
        if (session < n-1) {
            if(run_timer(
              (double)(session_ends[session] + settings->break_time*60),
              BREAK,
              settings->break_time * 60,
              session,
              session_starts,
              session_ends,
              n
            ) == 1) return 1; // Quit prematurely
            play_alarm();
        }
    }

    // Successfully completed
    return 0;
}
