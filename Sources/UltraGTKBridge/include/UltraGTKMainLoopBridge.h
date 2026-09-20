#ifndef ULTRA_GTK_MAIN_LOOP_BRIDGE_H
#define ULTRA_GTK_MAIN_LOOP_BRIDGE_H

#include <gio/gio.h>
#include <glib.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct UltraGTKMainLoopBridge UltraGTKMainLoopBridge;

typedef enum UltraGTKMainLoopBridgeStatus {
    ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_INVALID = 0,
    ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_CREATED = 1,
    ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_ACTIVE = 2,
    ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_FAILED = 3,
    ULTRA_GTK_MAIN_LOOP_BRIDGE_STATUS_TERMINATING = 4,
} UltraGTKMainLoopBridgeStatus;

UltraGTKMainLoopBridge *ultra_gtk_main_loop_bridge_create(void);
void ultra_gtk_main_loop_bridge_retain(UltraGTKMainLoopBridge *bridge);
void ultra_gtk_main_loop_bridge_begin_shutdown(UltraGTKMainLoopBridge *bridge);
void ultra_gtk_main_loop_bridge_release(UltraGTKMainLoopBridge *bridge);

UltraGTKMainLoopBridgeStatus
ultra_gtk_main_loop_bridge_status(const UltraGTKMainLoopBridge *bridge);

gboolean ultra_gtk_main_loop_bridge_is_active(
    const UltraGTKMainLoopBridge *bridge
);

gboolean ultra_gtk_main_loop_bridge_is_process_entry_thread(
    const UltraGTKMainLoopBridge *bridge
);

gboolean ultra_gtk_main_loop_bridge_install(
    UltraGTKMainLoopBridge *bridge
);

#if defined(ULTRA_GTK_BRIDGE_TESTING)

typedef struct UltraGTKMainLoopBridgeTestRead {
    gssize result;
    gint error_number;
    guint64 value;
} UltraGTKMainLoopBridgeTestRead;

typedef void (*UltraGTKMainLoopBridgeTestDrainObserver)(gpointer user_data);

void ultra_gtk_main_loop_bridge_test_set_main_queue_fd(
    UltraGTKMainLoopBridge *bridge,
    gint fd
);

void ultra_gtk_main_loop_bridge_test_set_read_script(
    UltraGTKMainLoopBridge *bridge,
    const UltraGTKMainLoopBridgeTestRead *entries,
    gsize count
);

void ultra_gtk_main_loop_bridge_test_set_drain_observer(
    UltraGTKMainLoopBridge *bridge,
    UltraGTKMainLoopBridgeTestDrainObserver observer,
    gpointer user_data
);

gboolean ultra_gtk_main_loop_bridge_test_dispatch(
    UltraGTKMainLoopBridge *bridge,
    GIOCondition condition
);

guint ultra_gtk_main_loop_bridge_test_source_destroy_count(void);
guint ultra_gtk_main_loop_bridge_test_callback_data_destroy_count(void);
guint ultra_gtk_main_loop_bridge_test_final_free_count(void);
void ultra_gtk_main_loop_bridge_test_reset_counters(void);

#endif

#ifdef __cplusplus
}
#endif

#endif
