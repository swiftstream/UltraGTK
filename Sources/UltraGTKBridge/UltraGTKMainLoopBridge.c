#include "UltraGTKMainLoopBridge.h"

#include <errno.h>
#include <fcntl.h>
#include <glib-unix.h>
#include <poll.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/types.h>
#include <unistd.h>

/*
 * This is the one replaceable private-4CF seam.  These declarations are
 * intentionally not present in the public header, Swift source, or any
 * other C translation unit.
 */
extern int _dispatch_get_main_queue_handle_4CF(void);
extern void _dispatch_main_queue_callback_4CF(void *context);

struct UltraGTKMainLoopBridge {
    pthread_mutex_t lock;
    pthread_t process_entry_thread;

    gint main_queue_fd;
    GSource *source;

    guint references;
    guint active_callbacks;
    gboolean external_owner;
    gboolean source_owner;
    gboolean callback_data_owner;
    gboolean source_destroy_started;
    gboolean install_in_progress;
    gboolean final_free_claimed;

    UltraGTKMainLoopBridgeStatus status;

#if defined(ULTRA_GTK_BRIDGE_TESTING)
    gint test_main_queue_fd;
    gboolean test_main_queue_fd_set;
    const UltraGTKMainLoopBridgeTestRead *test_read_entries;
    gsize test_read_count;
    gsize test_read_index;
    UltraGTKMainLoopBridgeTestDrainObserver test_drain_observer;
    gpointer test_drain_user_data;
#endif
};

#if defined(ULTRA_GTK_BRIDGE_TESTING)
static guint test_source_destroy_count;
static guint test_callback_data_destroy_count;
static guint test_final_free_count;
#endif

static gboolean bridge_thread_is_entry(const UltraGTKMainLoopBridge *bridge) {
    return bridge != NULL && pthread_equal(pthread_self(), bridge->process_entry_thread);
}

static gboolean bridge_state_is_terminal(
    const UltraGTKMainLoopBridge *bridge
) {
    return bridge->status == ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_FAILED ||
        bridge->status == ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_TERMINATING;
}

static void bridge_release_reference(UltraGTKMainLoopBridge *bridge);

static void bridge_maybe_claim_final_free(UltraGTKMainLoopBridge *bridge) {
    gboolean should_free = FALSE;

    pthread_mutex_lock(&bridge->lock);
    if (!bridge->final_free_claimed &&
        bridge->references == 0 &&
        bridge->active_callbacks == 0 &&
        !bridge->external_owner &&
        !bridge->source_owner &&
        !bridge->callback_data_owner) {
        bridge->final_free_claimed = TRUE;
        should_free = TRUE;
    }
    pthread_mutex_unlock(&bridge->lock);

    if (!should_free) {
        return;
    }

#if defined(ULTRA_GTK_BRIDGE_TESTING)
    test_final_free_count += 1;
#endif
    pthread_mutex_destroy(&bridge->lock);
    free(bridge);
}

static void bridge_release_reference(UltraGTKMainLoopBridge *bridge) {
    if (bridge == NULL) {
        return;
    }

    pthread_mutex_lock(&bridge->lock);
    if (bridge->references > 0) {
        bridge->references -= 1;
    }
    pthread_mutex_unlock(&bridge->lock);
    bridge_maybe_claim_final_free(bridge);
}

static void bridge_retain_reference(UltraGTKMainLoopBridge *bridge) {
    pthread_mutex_lock(&bridge->lock);
    bridge->references += 1;
    pthread_mutex_unlock(&bridge->lock);
}

static GSource *bridge_take_source_for_destroy(
    UltraGTKMainLoopBridge *bridge
) {
    GSource *source = NULL;

    pthread_mutex_lock(&bridge->lock);
    if (bridge->source != NULL && !bridge->source_destroy_started) {
        bridge->source_destroy_started = TRUE;
        source = bridge->source;
        bridge->source = NULL;
        bridge->source_owner = FALSE;
    }
    pthread_mutex_unlock(&bridge->lock);
    return source;
}

static void bridge_destroy_source_once(UltraGTKMainLoopBridge *bridge) {
    GSource *source = bridge_take_source_for_destroy(bridge);
    if (source == NULL) {
        return;
    }

    g_source_destroy(source);
    g_source_unref(source);
#if defined(ULTRA_GTK_BRIDGE_TESTING)
    test_source_destroy_count += 1;
#endif
    bridge_release_reference(bridge);
}

static void bridge_release_unattached_source_owner(
    UltraGTKMainLoopBridge *bridge
) {
    gboolean was_owner = FALSE;
    pthread_mutex_lock(&bridge->lock);
    if (bridge->source_owner && bridge->source == NULL) {
        bridge->source_owner = FALSE;
        was_owner = TRUE;
    }
    pthread_mutex_unlock(&bridge->lock);
    if (was_owner) {
        bridge_release_reference(bridge);
    }
}

static void bridge_mark_terminal(
    UltraGTKMainLoopBridge *bridge,
    UltraGTKMainLoopBridgeStatus terminal_status
) {
    gboolean changed = FALSE;

    pthread_mutex_lock(&bridge->lock);
    if (!bridge_state_is_terminal(bridge)) {
        bridge->status = terminal_status;
        changed = TRUE;
    }
    pthread_mutex_unlock(&bridge->lock);

    if (changed) {
        bridge_destroy_source_once(bridge);
    }
}

static gboolean bridge_callback_enter(UltraGTKMainLoopBridge *bridge) {
    gboolean entered = FALSE;

    pthread_mutex_lock(&bridge->lock);
    if (bridge->status == ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_ACTIVE &&
        !bridge->source_destroy_started) {
        bridge->active_callbacks += 1;
        bridge->references += 1;
        entered = TRUE;
    }
    pthread_mutex_unlock(&bridge->lock);
    return entered;
}

static gboolean bridge_callback_continue(
    UltraGTKMainLoopBridge *bridge
) {
    gboolean should_continue = FALSE;

    pthread_mutex_lock(&bridge->lock);
    should_continue =
        bridge->status == ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_ACTIVE &&
        !bridge->source_destroy_started &&
        bridge->source != NULL;
    pthread_mutex_unlock(&bridge->lock);
    return should_continue;
}

static void bridge_callback_leave(UltraGTKMainLoopBridge *bridge) {
    pthread_mutex_lock(&bridge->lock);
    if (bridge->active_callbacks > 0) {
        bridge->active_callbacks -= 1;
    }
    pthread_mutex_unlock(&bridge->lock);
    bridge_release_reference(bridge);
}

static gboolean bridge_fd_is_pollable_nonblocking(gint fd) {
    struct pollfd descriptor = {
        .fd = fd,
        .events = POLLIN | POLLERR | POLLHUP,
        .revents = 0,
    };
    const int flags = fcntl(fd, F_GETFL);
    if (flags < 0 || (flags & O_NONBLOCK) == 0) {
        return FALSE;
    }

    const int poll_result = poll(&descriptor, 1, 0);
    if (poll_result < 0 && errno != EINTR) {
        return FALSE;
    }
    return descriptor.revents != POLLNVAL;
}

static gint bridge_main_queue_fd(void) {
#if defined(ULTRA_GTK_BRIDGE_TESTING)
    return -1;
#else
    return _dispatch_get_main_queue_handle_4CF();
#endif
}

static ssize_t bridge_read_eventfd(
    UltraGTKMainLoopBridge *bridge,
    guint64 *value
) {
    for (;;) {
#if defined(ULTRA_GTK_BRIDGE_TESTING)
        ssize_t result;
        if (bridge->test_read_index >= bridge->test_read_count) {
            errno = EAGAIN;
            result = -1;
        } else {
            const UltraGTKMainLoopBridgeTestRead entry =
                bridge->test_read_entries[bridge->test_read_index++];
            *value = entry.value;
            if (entry.result < 0) {
                errno = entry.error_number;
            }
            result = entry.result;
        }
#else
        const ssize_t result = read(bridge->main_queue_fd, value, sizeof(*value));
#endif
        if (result < 0 && errno == EINTR) {
            continue;
        }
        return result;
    }
}

static void bridge_drain_main_queue(void *context) {
#if defined(ULTRA_GTK_BRIDGE_TESTING)
    UltraGTKMainLoopBridge *bridge = context;
    if (bridge->test_drain_observer != NULL) {
        bridge->test_drain_observer(bridge->test_drain_user_data);
        return;
    }
#else
    (void)context;
#endif
    _dispatch_main_queue_callback_4CF(NULL);
}

static gboolean bridge_source_callback(
    gint fd,
    GIOCondition condition,
    gpointer user_data
) {
    UltraGTKMainLoopBridge *bridge = user_data;
    if (!bridge_callback_enter(bridge)) {
        return FALSE;
    }

    gboolean should_continue = FALSE;
    if (!bridge_thread_is_entry(bridge)) {
        bridge_mark_terminal(bridge, ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_FAILED);
    } else if ((condition & (G_IO_NVAL | G_IO_ERR | G_IO_HUP)) != 0) {
        bridge_mark_terminal(bridge, ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_FAILED);
    } else if (fd != bridge->main_queue_fd) {
        bridge_mark_terminal(bridge, ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_FAILED);
    } else {
        guint64 value = 0;
        const ssize_t result = bridge_read_eventfd(bridge, &value);
        if (result == (ssize_t)sizeof(value)) {
            /* The eventfd value is aggregate readiness, so drain once. */
            bridge_drain_main_queue(bridge);
        } else if (result < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
            /* Readiness was not proven; keep the source eligible without spinning. */
        } else {
            bridge_mark_terminal(bridge, ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_FAILED);
        }
        should_continue = bridge_callback_continue(bridge);
    }

    bridge_callback_leave(bridge);
    return should_continue;
}

static void bridge_callback_data_destroy(gpointer user_data) {
    UltraGTKMainLoopBridge *bridge = user_data;
#if defined(ULTRA_GTK_BRIDGE_TESTING)
    test_callback_data_destroy_count += 1;
#endif
    pthread_mutex_lock(&bridge->lock);
    bridge->callback_data_owner = FALSE;
    pthread_mutex_unlock(&bridge->lock);
    bridge_release_reference(bridge);
}

UltraGTKMainLoopBridge *ultra_gtk_main_loop_bridge_create(void) {
    UltraGTKMainLoopBridge *bridge = calloc(1, sizeof(*bridge));
    if (bridge == NULL) {
        return NULL;
    }
    if (pthread_mutex_init(&bridge->lock, NULL) != 0) {
        free(bridge);
        return NULL;
    }

    bridge->process_entry_thread = pthread_self();
    bridge->main_queue_fd = -1;
    bridge->references = 1;
    bridge->external_owner = TRUE;
    bridge->status = ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_CREATED;
    return bridge;
}

void ultra_gtk_main_loop_bridge_retain(
    UltraGTKMainLoopBridge *bridge
) {
    if (bridge != NULL) {
        bridge_retain_reference(bridge);
    }
}

void ultra_gtk_main_loop_bridge_begin_shutdown(
    UltraGTKMainLoopBridge *bridge
) {
    if (bridge == NULL) {
        return;
    }
    bridge_mark_terminal(bridge, ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_TERMINATING);
}

void ultra_gtk_main_loop_bridge_release(
    UltraGTKMainLoopBridge *bridge
) {
    if (bridge == NULL) {
        return;
    }

    gboolean was_owner = FALSE;
    pthread_mutex_lock(&bridge->lock);
    if (bridge->external_owner) {
        bridge->external_owner = FALSE;
        was_owner = TRUE;
    }
    pthread_mutex_unlock(&bridge->lock);

    if (was_owner) {
        bridge_mark_terminal(bridge, ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_TERMINATING);
        bridge_release_reference(bridge);
    }
}

UltraGTKMainLoopBridgeStatus
ultra_gtk_main_loop_bridge_status(
    const UltraGTKMainLoopBridge *bridge
) {
    if (bridge == NULL) {
        return ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_INVALID;
    }

    pthread_mutex_lock((pthread_mutex_t *)&bridge->lock);
    const UltraGTKMainLoopBridgeStatus status = bridge->status;
    pthread_mutex_unlock((pthread_mutex_t *)&bridge->lock);
    return status;
}

gboolean ultra_gtk_main_loop_bridge_is_active(
    const UltraGTKMainLoopBridge *bridge
) {
    return ultra_gtk_main_loop_bridge_status(bridge) ==
        ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_ACTIVE;
}

gboolean ultra_gtk_main_loop_bridge_is_process_entry_thread(
    const UltraGTKMainLoopBridge *bridge
) {
    return bridge_thread_is_entry(bridge);
}

static gboolean bridge_install_source(
    UltraGTKMainLoopBridge *bridge,
    gint fd
) {
    if (!bridge_fd_is_pollable_nonblocking(fd)) {
        return FALSE;
    }

    GSource *source = g_unix_fd_source_new(
        fd,
        G_IO_IN | G_IO_ERR | G_IO_HUP | G_IO_NVAL
    );
    if (source == NULL) {
        return FALSE;
    }

    g_source_set_can_recurse(source, FALSE);
    bridge_retain_reference(bridge);
    pthread_mutex_lock(&bridge->lock);
    bridge->source_owner = TRUE;
    pthread_mutex_unlock(&bridge->lock);

    bridge_retain_reference(bridge);
    pthread_mutex_lock(&bridge->lock);
    bridge->callback_data_owner = TRUE;
    pthread_mutex_unlock(&bridge->lock);

    g_source_set_callback(
        source,
        G_SOURCE_FUNC(bridge_source_callback),
        bridge,
        bridge_callback_data_destroy
    );

    const guint source_id = g_source_attach(source, g_main_context_default());
    if (source_id == 0) {
        g_source_destroy(source);
        g_source_unref(source);
        bridge_release_unattached_source_owner(bridge);
        return FALSE;
    }

    gboolean accepted = FALSE;
    pthread_mutex_lock(&bridge->lock);
    if (bridge->status == ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_CREATED &&
        bridge->install_in_progress) {
        bridge->source = source;
        bridge->main_queue_fd = fd;
        bridge->status = ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_ACTIVE;
        accepted = TRUE;
    }
    pthread_mutex_unlock(&bridge->lock);

    if (!accepted) {
        g_source_destroy(source);
        g_source_unref(source);
        bridge_release_unattached_source_owner(bridge);
        return FALSE;
    }
    return TRUE;
}

gboolean ultra_gtk_main_loop_bridge_install(
    UltraGTKMainLoopBridge *bridge
) {
    if (bridge == NULL || !bridge_thread_is_entry(bridge)) {
        if (bridge != NULL) {
            bridge_mark_terminal(bridge, ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_FAILED);
        }
        return FALSE;
    }

    pthread_mutex_lock(&bridge->lock);
    const gboolean can_install =
        bridge->status == ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_CREATED &&
        !bridge->install_in_progress;
    if (can_install) {
        bridge->install_in_progress = TRUE;
    }
    pthread_mutex_unlock(&bridge->lock);

    if (!can_install) {
        return FALSE;
    }

#if defined(ULTRA_GTK_BRIDGE_TESTING)
    gint fd = bridge->test_main_queue_fd_set
        ? bridge->test_main_queue_fd
        : bridge_main_queue_fd();
#else
    const gint fd = bridge_main_queue_fd();
#endif
    if (fd < 0 || !bridge_install_source(bridge, fd)) {
        pthread_mutex_lock(&bridge->lock);
        bridge->install_in_progress = FALSE;
        if (bridge->status == ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_CREATED) {
            bridge->status = ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_FAILED;
        }
        pthread_mutex_unlock(&bridge->lock);
        return FALSE;
    }

    pthread_mutex_lock(&bridge->lock);
    bridge->install_in_progress = FALSE;
    pthread_mutex_unlock(&bridge->lock);
    return TRUE;
}

#if defined(ULTRA_GTK_BRIDGE_TESTING)

void ultra_gtk_main_loop_bridge_test_set_main_queue_fd(
    UltraGTKMainLoopBridge *bridge,
    gint fd
) {
    pthread_mutex_lock(&bridge->lock);
    bridge->test_main_queue_fd = fd;
    bridge->test_main_queue_fd_set = TRUE;
    pthread_mutex_unlock(&bridge->lock);
}

void ultra_gtk_main_loop_bridge_test_set_read_script(
    UltraGTKMainLoopBridge *bridge,
    const UltraGTKMainLoopBridgeTestRead *entries,
    gsize count
) {
    pthread_mutex_lock(&bridge->lock);
    bridge->test_read_entries = entries;
    bridge->test_read_count = count;
    bridge->test_read_index = 0;
    pthread_mutex_unlock(&bridge->lock);
}

void ultra_gtk_main_loop_bridge_test_set_drain_observer(
    UltraGTKMainLoopBridge *bridge,
    UltraGTKMainLoopBridgeTestDrainObserver observer,
    gpointer user_data
) {
    pthread_mutex_lock(&bridge->lock);
    bridge->test_drain_observer = observer;
    bridge->test_drain_user_data = user_data;
    pthread_mutex_unlock(&bridge->lock);
}

gboolean ultra_gtk_main_loop_bridge_test_dispatch(
    UltraGTKMainLoopBridge *bridge,
    GIOCondition condition
) {
    return bridge_source_callback(bridge->main_queue_fd, condition, bridge);
}

guint ultra_gtk_main_loop_bridge_test_source_destroy_count(void) {
    return test_source_destroy_count;
}

guint ultra_gtk_main_loop_bridge_test_callback_data_destroy_count(void) {
    return test_callback_data_destroy_count;
}

guint ultra_gtk_main_loop_bridge_test_final_free_count(void) {
    return test_final_free_count;
}

void ultra_gtk_main_loop_bridge_test_reset_counters(void) {
    test_source_destroy_count = 0;
    test_callback_data_destroy_count = 0;
    test_final_free_count = 0;
}

#endif
