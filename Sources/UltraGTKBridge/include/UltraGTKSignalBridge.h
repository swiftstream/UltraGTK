#ifndef ULTRA_GTK_SIGNAL_BRIDGE_H
#define ULTRA_GTK_SIGNAL_BRIDGE_H

#include <gtk/gtk.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct UltraGTKSignalConnectionState
    UltraGTKSignalConnectionState;
typedef struct UltraGTKSignalDiagnostics UltraGTKSignalDiagnostics;

typedef void (*UltraGTKSignalSemanticCallback)(gpointer context);
typedef void (*UltraGTKSignalContextDestroy)(gpointer context);

typedef enum UltraGTKSignalAsyncDisconnectResult {
    ULTRA_GTK_SIGNAL_ASYNC_DISCONNECT_ACQUIRED = 1,
    ULTRA_GTK_SIGNAL_ASYNC_DISCONNECT_COALESCED = 2,
    ULTRA_GTK_SIGNAL_ASYNC_DISCONNECT_NO_WORK = 3,
} UltraGTKSignalAsyncDisconnectResult;

typedef struct UltraGTKSignalDiagnosticsSnapshot {
    guint64 callback_admissions;
    guint64 callback_completions;
    guint64 native_destroy_notifications;
    guint64 pending_lease_acquisitions;
    guint64 pending_lease_releases;
    guint64 context_releases;
    guint64 physical_disconnect_attempts;
    guint64 wrapper_releases;
    guint64 registration_failures;
    guint64 registration_rollbacks;
    guint64 final_state_frees;
} UltraGTKSignalDiagnosticsSnapshot;

UltraGTKSignalDiagnostics *ultra_gtk_signal_diagnostics_create(void);
void ultra_gtk_signal_diagnostics_retain(
    UltraGTKSignalDiagnostics *diagnostics
);
void ultra_gtk_signal_diagnostics_release(
    UltraGTKSignalDiagnostics *diagnostics
);
void ultra_gtk_signal_diagnostics_snapshot(
    const UltraGTKSignalDiagnostics *diagnostics,
    UltraGTKSignalDiagnosticsSnapshot *snapshot
);

UltraGTKSignalConnectionState *
ultra_gtk_signal_connect_activate(
    GApplication *application,
    UltraGTKSignalSemanticCallback callback,
    gpointer context,
    UltraGTKSignalContextDestroy context_destroy,
    UltraGTKSignalDiagnostics *diagnostics
);

UltraGTKSignalConnectionState *
ultra_gtk_signal_connect_clicked(
    GtkButton *button,
    UltraGTKSignalSemanticCallback callback,
    gpointer context,
    UltraGTKSignalContextDestroy context_destroy,
    UltraGTKSignalDiagnostics *diagnostics
);

UltraGTKSignalConnectionState *
ultra_gtk_signal_connect_changed(
    GtkEditable *editable,
    UltraGTKSignalSemanticCallback callback,
    gpointer context,
    UltraGTKSignalContextDestroy context_destroy,
    UltraGTKSignalDiagnostics *diagnostics
);

UltraGTKSignalConnectionState *
ultra_gtk_signal_connect_value_changed(
    GtkAdjustment *adjustment,
    UltraGTKSignalSemanticCallback callback,
    gpointer context,
    UltraGTKSignalContextDestroy context_destroy,
    UltraGTKSignalDiagnostics *diagnostics
);

UltraGTKSignalConnectionState *
ultra_gtk_signal_connect_notify_active(
    GtkSwitch *toggle,
    UltraGTKSignalSemanticCallback callback,
    gpointer context,
    UltraGTKSignalContextDestroy context_destroy,
    UltraGTKSignalDiagnostics *diagnostics
);

void ultra_gtk_signal_disconnect_now(
    UltraGTKSignalConnectionState *state
);

UltraGTKSignalAsyncDisconnectResult
ultra_gtk_signal_begin_async_disconnect(
    UltraGTKSignalConnectionState *state
);

gboolean ultra_gtk_signal_rollback_registration(
    UltraGTKSignalConnectionState *state
);

void ultra_gtk_signal_execute_pending_disconnect(
    UltraGTKSignalConnectionState *state
);

void ultra_gtk_signal_release_pending_lease(
    UltraGTKSignalConnectionState *state
);

void ultra_gtk_signal_release_wrapper_owner(
    UltraGTKSignalConnectionState *state
);

#ifdef __cplusplus
}
#endif

#endif
