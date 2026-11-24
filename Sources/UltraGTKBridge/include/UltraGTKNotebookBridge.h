#ifndef ULTRA_GTK_NOTEBOOK_BRIDGE_H
#define ULTRA_GTK_NOTEBOOK_BRIDGE_H

#include <gtk/gtk.h>

#ifdef __cplusplus
extern "C" {
#endif

GtkNotebook *ultra_gtk_notebook_new(void);

// Emits the native return-valued signal directly for deterministic bridge tests.
GtkNotebook *ultra_gtk_notebook_test_emit_create_window(
    GtkNotebook *notebook,
    GtkWidget *page
);

typedef struct UltraGTKNotebookSignalConnectionState
    UltraGTKNotebookSignalConnectionState;
typedef void (*UltraGTKNotebookSignalContextDestroy)(gpointer context);
typedef void (*UltraGTKNotebookPageSignalCallback)(
    gpointer context,
    GtkWidget *page,
    guint page_num
);
typedef GtkNotebook *(*UltraGTKNotebookCreateWindowCallback)(
    gpointer context,
    GtkWidget *page
);
typedef gboolean (*UltraGTKWindowCloseRequestCallback)(gpointer context);

typedef enum UltraGTKNotebookSignalDisconnectResult {
    ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECT_ACQUIRED = 1,
    ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECT_COALESCED = 2,
    ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECT_NO_WORK = 3,
} UltraGTKNotebookSignalDisconnectResult;

UltraGTKNotebookSignalConnectionState *
ultra_gtk_notebook_signal_connect_page_added(
    GtkNotebook *notebook,
    UltraGTKNotebookPageSignalCallback callback,
    gpointer context,
    UltraGTKNotebookSignalContextDestroy context_destroy
);
UltraGTKNotebookSignalConnectionState *
ultra_gtk_notebook_signal_connect_page_removed(
    GtkNotebook *notebook,
    UltraGTKNotebookPageSignalCallback callback,
    gpointer context,
    UltraGTKNotebookSignalContextDestroy context_destroy
);
UltraGTKNotebookSignalConnectionState *
ultra_gtk_notebook_signal_connect_page_reordered(
    GtkNotebook *notebook,
    UltraGTKNotebookPageSignalCallback callback,
    gpointer context,
    UltraGTKNotebookSignalContextDestroy context_destroy
);
UltraGTKNotebookSignalConnectionState *
ultra_gtk_notebook_signal_connect_switch_page(
    GtkNotebook *notebook,
    UltraGTKNotebookPageSignalCallback callback,
    gpointer context,
    UltraGTKNotebookSignalContextDestroy context_destroy
);
UltraGTKNotebookSignalConnectionState *
ultra_gtk_notebook_signal_connect_create_window(
    GtkNotebook *notebook,
    UltraGTKNotebookCreateWindowCallback callback,
    gpointer context,
    UltraGTKNotebookSignalContextDestroy context_destroy
);
UltraGTKNotebookSignalConnectionState *
ultra_gtk_notebook_signal_connect_close_request(
    GtkWindow *window,
    UltraGTKWindowCloseRequestCallback callback,
    gpointer context,
    UltraGTKNotebookSignalContextDestroy context_destroy
);

void ultra_gtk_notebook_signal_disconnect_now(
    UltraGTKNotebookSignalConnectionState *state
);
UltraGTKNotebookSignalDisconnectResult
ultra_gtk_notebook_signal_begin_async_disconnect(
    UltraGTKNotebookSignalConnectionState *state
);
gboolean ultra_gtk_notebook_signal_rollback_registration(
    UltraGTKNotebookSignalConnectionState *state
);
void ultra_gtk_notebook_signal_execute_pending_disconnect(
    UltraGTKNotebookSignalConnectionState *state
);
void ultra_gtk_notebook_signal_release_pending_lease(
    UltraGTKNotebookSignalConnectionState *state
);
void ultra_gtk_notebook_signal_release_wrapper_owner(
    UltraGTKNotebookSignalConnectionState *state
);

typedef struct UltraGTKNotebookTearOutState UltraGTKNotebookTearOutState;
typedef GtkNotebook *(*UltraGTKNotebookTearOutCreateCallback)(
    gpointer context,
    GtkWidget *page
);
typedef void (*UltraGTKNotebookTearOutFallbackCallback)(
    gpointer context,
    guint64 generation,
    GtkWidget *page
);

UltraGTKNotebookTearOutState *ultra_gtk_notebook_tear_out_connect(
    GtkNotebook *notebook,
    UltraGTKNotebookTearOutCreateCallback create_callback,
    UltraGTKNotebookTearOutFallbackCallback fallback_callback,
    gpointer context,
    UltraGTKNotebookSignalContextDestroy context_destroy
);
void ultra_gtk_notebook_tear_out_disconnect(UltraGTKNotebookTearOutState *state);
gboolean ultra_gtk_notebook_tear_out_claim_fallback(
    UltraGTKNotebookTearOutState *state,
    guint64 generation,
    GtkWidget *page
);
gboolean ultra_gtk_notebook_tear_out_validate_claimed_fallback(
    UltraGTKNotebookTearOutState *state,
    guint64 generation,
    GtkWidget *page
);
void ultra_gtk_notebook_tear_out_release_dispatch(
    UltraGTKNotebookTearOutState *state
);
void ultra_gtk_notebook_tear_out_resolve(
    UltraGTKNotebookTearOutState *state,
    guint64 generation
);
gboolean ultra_gtk_notebook_tear_out_move_page(
    GtkNotebook *source,
    GtkNotebook *destination,
    GtkWidget *page
);

/* Deterministic state-machine seam. It drives the same admission and terminal
 * transitions as the native observer without synthesizing a desktop drag. */
gboolean ultra_gtk_notebook_tear_out_test_begin(
    UltraGTKNotebookTearOutState *state,
    GtkWidget *page
);
void ultra_gtk_notebook_tear_out_test_leave(
    UltraGTKNotebookTearOutState *state
);
void ultra_gtk_notebook_tear_out_test_drop_performed(
    UltraGTKNotebookTearOutState *state
);
void ultra_gtk_notebook_tear_out_test_dnd_finished(
    UltraGTKNotebookTearOutState *state
);
void ultra_gtk_notebook_tear_out_test_cancel(
    UltraGTKNotebookTearOutState *state,
    GdkDragCancelReason reason
);
void ultra_gtk_notebook_tear_out_test_native_handled(
    UltraGTKNotebookTearOutState *state,
    GtkWidget *page
);

typedef struct UltraGTKNativeIdleState UltraGTKNativeIdleState;
typedef void (*UltraGTKNativeIdleCallback)(gpointer context);
typedef void (*UltraGTKNativeIdleContextDestroy)(gpointer context);

UltraGTKNativeIdleState *ultra_gtk_native_idle_schedule(
    UltraGTKNativeIdleCallback callback,
    gpointer context,
    UltraGTKNativeIdleContextDestroy context_destroy
);
void ultra_gtk_native_idle_cancel(UltraGTKNativeIdleState *state);
void ultra_gtk_native_idle_release(UltraGTKNativeIdleState *state);
void ultra_gtk_native_scope_enter(void);
void ultra_gtk_native_scope_leave(void);
void ultra_gtk_native_idle_signal_enter(GObject *emitter);
void ultra_gtk_native_idle_signal_leave(void);

void ultra_gtk_native_idle_test_fail_next_attach(void);
guint ultra_gtk_native_idle_test_scope_depth(void);
void ultra_gtk_native_idle_test_reset_dispatch_veto_count(void);
guint ultra_gtk_native_idle_test_dispatch_veto_count(void);
void ultra_gtk_native_idle_test_reset_source_lifetime_counts(void);
guint ultra_gtk_native_idle_test_callback_data_destroy_count(void);
guint ultra_gtk_native_idle_test_source_finalization_count(void);
void ultra_gtk_native_idle_test_reset_recursion_markers(void);
guint ultra_gtk_native_idle_test_typed_nested_marker_dispatch_count(void);
guint ultra_gtk_native_idle_test_raw_nested_marker_dispatch_count(void);
guint ultra_gtk_native_idle_test_idle_peer_dispatch_count(void);
gint ultra_gtk_native_idle_test_main_depth(void);
void ultra_gtk_native_idle_test_schedule_typed_nested_marker(void);
void ultra_gtk_native_idle_test_schedule_raw_nested_marker(void);
void ultra_gtk_native_idle_test_schedule_idle_peer(void);
guint ultra_gtk_native_idle_test_add_scope_enter_source(void);
guint ultra_gtk_native_idle_test_add_scope_leave_source(void);
typedef void (*UltraGTKNotebookIdleTestObserver)(
    gpointer context,
    gboolean recursed,
    gint depth,
    gboolean has_invocation_hint,
    guint scoped_depth
);
gulong ultra_gtk_notebook_test_connect_late_page_added(
    GtkNotebook *notebook,
    UltraGTKNotebookIdleTestObserver observer,
    gpointer context
);
guint ultra_gtk_notebook_test_schedule_page_added_source(
    GtkNotebook *notebook,
    GtkWidget *page,
    guint page_num
);
void ultra_gtk_notebook_test_emit_page_added(
    GtkNotebook *notebook,
    GtkWidget *page,
    guint page_num
);
void ultra_gtk_notebook_test_emit_page_added_scoped_tail_iteration(
    GtkNotebook *notebook,
    GtkWidget *page,
    guint page_num,
    UltraGTKNotebookIdleTestObserver observer,
    gpointer context
);

/* F03 test-only native signal recursion probes. */
gulong ultra_gtk_notebook_tear_out_test_connect_late_create_window(
    GtkNotebook *notebook,
    UltraGTKNotebookIdleTestObserver observer,
    gpointer context
);
gboolean ultra_gtk_notebook_tear_out_test_cancel_in_signal(
    UltraGTKNotebookTearOutState *state,
    GdkDragCancelReason reason,
    UltraGTKNotebookIdleTestObserver observer,
    gpointer context
);

#ifdef __cplusplus
}
#endif

#endif
