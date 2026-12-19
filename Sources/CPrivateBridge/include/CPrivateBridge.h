#ifndef C_PRIVATE_BRIDGE_H
#define C_PRIVATE_BRIDGE_H

#include <ApplicationServices/ApplicationServices.h>
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Sets the native macOS menu bar alpha (0.0 = fully hidden, 1.0 = visible).
/// Uses dynamic SkyLight lookup; returns false if unavailable on this OS version.
bool db_set_menu_bar_alpha(float alpha);

/// Temporarily overrides auto-hidden menu bar visibility on a display (0 = all).
bool db_set_menu_bar_visibility_override(uint32_t display_id, bool visible);

/// Returns true if the active Space on `display_uuid` is a native macOS Fullscreen Space (type == 4).
bool db_display_is_fullscreen_space(CFStringRef display_uuid);

/// Resolves the CGWindowID backing an AXUIElement window via private HIServices API.
bool db_ax_get_window_id(AXUIElementRef element, CGWindowID *out_window_id);

/// Lists PIDs of all currently running processes (BSD sysctl / libproc).
/// Returns number of PIDs written to buffer (up to max_count).
int db_list_all_pids(pid_t *buffer, int max_count);

/// Returns process executable name for a PID (empty string on failure).
void db_process_name(pid_t pid, char *buffer, int buffer_size);

/// MediaRemote commands: 0 = Play, 1 = Pause, 2 = TogglePlayPause, 4 = NextTrack, 5 = PreviousTrack.
bool db_media_send_command(uint32_t command);

/// Fetches current MediaRemote now-playing dictionary (caller receives retained CFDictionaryRef via callback, or NULL).
typedef void (*db_media_info_cb)(CFDictionaryRef info, void *context);
void db_media_get_now_playing_info(db_media_info_cb callback, void *context);

#ifdef __cplusplus
}
#endif

#endif
