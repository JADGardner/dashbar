#include "CPrivateBridge.h"
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <libproc.h>
#include <pthread.h>
#include <string.h>

typedef int (*sls_main_connection_id_fn)(void);
typedef void (*sls_set_menu_bar_inset_and_alpha_fn)(int cid, double u1, double u2, float alpha);
typedef void (*sls_set_menu_bar_visibility_override_fn)(int cid, uint32_t did, bool enabled);
typedef AXError (*ax_get_window_fn)(AXUIElementRef element, CGWindowID *wid);
typedef Boolean (*mr_send_command_fn)(uint32_t command, CFDictionaryRef options);
typedef void (*mr_get_info_fn)(dispatch_queue_t queue, void (^completion)(CFDictionaryRef));

static sls_main_connection_id_fn fn_main_cid = NULL;
static sls_set_menu_bar_inset_and_alpha_fn fn_set_alpha = NULL;
static sls_set_menu_bar_visibility_override_fn fn_set_vis = NULL;
static ax_get_window_fn fn_ax_get_window = NULL;
static mr_send_command_fn fn_mr_send = NULL;
static mr_get_info_fn fn_mr_get_info = NULL;

static pthread_once_t g_init_once = PTHREAD_ONCE_INIT;

static void init_symbols(void) {
    void *skylight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
    if (skylight) {
        fn_main_cid = (sls_main_connection_id_fn)dlsym(skylight, "SLSMainConnectionID");
        fn_set_alpha = (sls_set_menu_bar_inset_and_alpha_fn)dlsym(skylight, "SLSSetMenuBarInsetAndAlpha");
        fn_set_vis = (sls_set_menu_bar_visibility_override_fn)dlsym(skylight, "SLSSetMenuBarVisibilityOverrideOnDisplay");
    }
    fn_ax_get_window = (ax_get_window_fn)dlsym(RTLD_DEFAULT, "_AXUIElementGetWindow");

    void *mr = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
    if (mr) {
        fn_mr_send = (mr_send_command_fn)dlsym(mr, "MRMediaRemoteSendCommand");
        fn_mr_get_info = (mr_get_info_fn)dlsym(mr, "MRMediaRemoteGetNowPlayingInfo");
    }
}

bool db_set_menu_bar_alpha(float alpha) {
    pthread_once(&g_init_once, init_symbols);
    if (!fn_main_cid || !fn_set_alpha) return false;
    fn_set_alpha(fn_main_cid(), 0.0, 1.0, alpha);
    return true;
}

bool db_set_menu_bar_visibility_override(uint32_t display_id, bool visible) {
    pthread_once(&g_init_once, init_symbols);
    if (!fn_main_cid || !fn_set_vis) return false;
    fn_set_vis(fn_main_cid(), display_id, visible);
    return true;
}

bool db_ax_get_window_id(AXUIElementRef element, CGWindowID *out_window_id) {
    pthread_once(&g_init_once, init_symbols);
    if (!fn_ax_get_window || !element || !out_window_id) return false;
    return fn_ax_get_window(element, out_window_id) == kAXErrorSuccess;
}

int db_list_all_pids(pid_t *buffer, int max_count) {
    if (!buffer || max_count <= 0) return 0;
    int count = proc_listallpids(buffer, max_count * (int)sizeof(pid_t));
    if (count <= 0) return 0;
    return count > max_count ? max_count : count;
}

void db_process_name(pid_t pid, char *buffer, int buffer_size) {
    if (!buffer || buffer_size <= 0) return;
    buffer[0] = '\0';
    proc_name(pid, buffer, (uint32_t)buffer_size);
}

bool db_media_send_command(uint32_t command) {
    pthread_once(&g_init_once, init_symbols);
    if (!fn_mr_send) return false;
    return fn_mr_send(command, NULL) != 0;
}

void db_media_get_now_playing_info(db_media_info_cb callback, void *context) {
    pthread_once(&g_init_once, init_symbols);
    if (!callback) return;
    if (!fn_mr_get_info) {
        callback(NULL, context);
        return;
    }
    fn_mr_get_info(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^(CFDictionaryRef info) {
        callback(info, context);
    });
}
