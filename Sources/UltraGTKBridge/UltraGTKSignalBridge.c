#include "UltraGTKSignalBridge.h"

#include <stdatomic.h>
#include <stdlib.h>

typedef enum UltraGTKSignalLogicalState {
    ULTRA_GTK_SIGNAL_CONNECTED = 1,
    ULTRA_GTK_SIGNAL_DISCONNECT_PENDING = 2,
    ULTRA_GTK_SIGNAL_DISCONNECTED = 3,
} UltraGTKSignalLogicalState;

struct UltraGTKSignalDiagnostics {
    atomic_uint ref_count;
    atomic_uint_fast64_t callback_admissions;
    atomic_uint_fast64_t callback_completions;
    atomic_uint_fast64_t native_destroy_notifications;
    atomic_uint_fast64_t pending_lease_acquisitions;
    atomic_uint_fast64_t pending_lease_releases;
    atomic_uint_fast64_t context_releases;
    atomic_uint_fast64_t physical_disconnect_attempts;
    atomic_uint_fast64_t wrapper_releases;
    atomic_uint_fast64_t registration_failures;
    atomic_uint_fast64_t registration_rollbacks;
    atomic_uint_fast64_t final_state_frees;
};

struct UltraGTKSignalConnectionState {
    GMutex lock;
    UltraGTKSignalLogicalState logical_state;
    gpointer emitter;
    gulong handler_id;
    gboolean emitter_valid;
    gboolean native_handler_owned;
    gboolean wrapper_owned;
    gboolean context_owned;
    gboolean context_release_pending;
    gboolean physical_disconnect_claimed;
    gboolean final_free_claimed;
    guint callback_depth;
    guint pending_lease_count;
    guint work_depth;
    UltraGTKSignalSemanticCallback callback;
    UltraGTKSignalContextDestroy context_destroy;
    gpointer context;
    UltraGTKSignalDiagnostics *diagnostics;
};

#define ULTRA_GTK_SIGNAL_DIAG_INC(state, field) \
    do { \
        if ((state)->diagnostics != NULL) { \
            atomic_fetch_add_explicit( \
                &(state)->diagnostics->field, \
                1, \
                memory_order_relaxed \
            ); \
        } \
    } while (0)

static UltraGTKSignalDiagnostics *
ultra_gtk_signal_diagnostics_retain_internal(
    UltraGTKSignalDiagnostics *diagnostics
) {
    if (diagnostics != NULL) {
        atomic_fetch_add_explicit(&diagnostics->ref_count, 1, memory_order_relaxed);
    }
    return diagnostics;
}

static void
ultra_gtk_signal_diagnostics_release_internal(
    UltraGTKSignalDiagnostics *diagnostics
) {
    if (diagnostics != NULL &&
        atomic_fetch_sub_explicit(&diagnostics->ref_count, 1, memory_order_acq_rel) == 1) {
        free(diagnostics);
    }
}

static gboolean
ultra_gtk_signal_should_free_locked(
    UltraGTKSignalConnectionState *state
) {
    if (state->final_free_claimed || state->wrapper_owned ||
        state->native_handler_owned || state->context_owned ||
        state->context_release_pending || state->callback_depth != 0 ||
        state->pending_lease_count != 0 || state->work_depth != 0) {
        return FALSE;
    }
    state->final_free_claimed = TRUE;
    return TRUE;
}

static void
ultra_gtk_signal_free_state(
    UltraGTKSignalConnectionState *state
) {
    UltraGTKSignalDiagnostics *diagnostics = state->diagnostics;
    g_mutex_clear(&state->lock);
    if (diagnostics != NULL) {
        atomic_fetch_add_explicit(
            &diagnostics->final_state_frees,
            1,
            memory_order_relaxed
        );
    }
    ultra_gtk_signal_diagnostics_release_internal(diagnostics);
    free(state);
}

static void
ultra_gtk_signal_finish_work(
    UltraGTKSignalConnectionState *state
) {
    gboolean should_free;

    g_mutex_lock(&state->lock);
    g_assert(state->work_depth > 0);
    state->work_depth -= 1;
    should_free = ultra_gtk_signal_should_free_locked(state);
    g_mutex_unlock(&state->lock);

    if (should_free) {
        ultra_gtk_signal_free_state(state);
    }
}

static gboolean
ultra_gtk_signal_claim_context_release_locked(
    UltraGTKSignalConnectionState *state,
    gpointer *context,
    UltraGTKSignalContextDestroy *context_destroy
) {
    if (!state->context_owned || !state->context_release_pending ||
        state->callback_depth != 0) {
        return FALSE;
    }

    state->context_owned = FALSE;
    state->context_release_pending = FALSE;
    state->work_depth += 1;
    *context = state->context;
    *context_destroy = state->context_destroy;
    state->context = NULL;
    state->context_destroy = NULL;
    return TRUE;
}

static void
ultra_gtk_signal_release_context_and_finish_work(
    UltraGTKSignalConnectionState *state,
    gpointer context,
    UltraGTKSignalContextDestroy context_destroy
) {
    if (context_destroy != NULL) {
        context_destroy(context);
    }
    ULTRA_GTK_SIGNAL_DIAG_INC(state, context_releases);
    ultra_gtk_signal_finish_work(state);
}

static void
ultra_gtk_signal_destroy_notify(
    gpointer user_data,
    GClosure *closure
) {
    (void)closure;
    UltraGTKSignalConnectionState *state = user_data;
    gpointer context = NULL;
    UltraGTKSignalContextDestroy context_destroy = NULL;
    gboolean release_context;

    g_mutex_lock(&state->lock);
    state->work_depth += 1;
    state->emitter_valid = FALSE;
    state->native_handler_owned = FALSE;
    state->logical_state = ULTRA_GTK_SIGNAL_DISCONNECTED;
    state->context_release_pending = state->context_owned;
    ULTRA_GTK_SIGNAL_DIAG_INC(state, native_destroy_notifications);
    release_context = ultra_gtk_signal_claim_context_release_locked(
        state,
        &context,
        &context_destroy
    );
    g_mutex_unlock(&state->lock);

    if (release_context) {
        ultra_gtk_signal_release_context_and_finish_work(
            state,
            context,
            context_destroy
        );
    }
    ultra_gtk_signal_finish_work(state);
}

static void
ultra_gtk_signal_invoke(
    UltraGTKSignalConnectionState *state
) {
    UltraGTKSignalSemanticCallback callback = NULL;
    gpointer context = NULL;

    g_mutex_lock(&state->lock);
    if (state->logical_state == ULTRA_GTK_SIGNAL_CONNECTED &&
        state->emitter_valid && state->native_handler_owned &&
        state->context_owned && state->callback != NULL) {
        state->callback_depth += 1;
        callback = state->callback;
        context = state->context;
        ULTRA_GTK_SIGNAL_DIAG_INC(state, callback_admissions);
    }
    g_mutex_unlock(&state->lock);

    if (callback == NULL) {
        return;
    }

    callback(context);

    gpointer released_context = NULL;
    UltraGTKSignalContextDestroy released_context_destroy = NULL;
    gboolean release_context;

    g_mutex_lock(&state->lock);
    g_assert(state->callback_depth > 0);
    state->callback_depth -= 1;
    ULTRA_GTK_SIGNAL_DIAG_INC(state, callback_completions);
    release_context = ultra_gtk_signal_claim_context_release_locked(
        state,
        &released_context,
        &released_context_destroy
    );
    g_mutex_unlock(&state->lock);

    if (release_context) {
        ultra_gtk_signal_release_context_and_finish_work(
            state,
            released_context,
            released_context_destroy
        );
    }
}

static void
ultra_gtk_signal_activate_thunk(
    GApplication *application,
    gpointer user_data
) {
    (void)application;
    ultra_gtk_signal_invoke(user_data);
}

static void
ultra_gtk_signal_clicked_thunk(
    GtkButton *button,
    gpointer user_data
) {
    (void)button;
    ultra_gtk_signal_invoke(user_data);
}

static void
ultra_gtk_signal_changed_thunk(
    GtkEditable *editable,
    gpointer user_data
) {
    (void)editable;
    ultra_gtk_signal_invoke(user_data);
}

static void
ultra_gtk_signal_value_changed_thunk(
    GtkAdjustment *adjustment,
    gpointer user_data
) {
    (void)adjustment;
    ultra_gtk_signal_invoke(user_data);
}

static void
ultra_gtk_signal_notify_active_thunk(
    GtkSwitch *toggle,
    GParamSpec *pspec,
    gpointer user_data
) {
    (void)toggle;
    (void)pspec;
    ultra_gtk_signal_invoke(user_data);
}

static UltraGTKSignalConnectionState *
ultra_gtk_signal_connect_common(
    gpointer emitter,
    const gchar *signal_name,
    GCallback native_callback,
    UltraGTKSignalSemanticCallback callback,
    gpointer context,
    UltraGTKSignalContextDestroy context_destroy,
    UltraGTKSignalDiagnostics *diagnostics
) {
    UltraGTKSignalConnectionState *state =
        calloc(1, sizeof(UltraGTKSignalConnectionState));
    if (state == NULL) {
        if (context_destroy != NULL) {
            context_destroy(context);
        }
        return NULL;
    }

    g_mutex_init(&state->lock);
    state->logical_state = ULTRA_GTK_SIGNAL_DISCONNECTED;
    state->emitter = emitter;
    state->emitter_valid = TRUE;
    state->wrapper_owned = TRUE;
    state->context_owned = TRUE;
    state->callback = callback;
    state->context_destroy = context_destroy;
    state->context = context;
    state->diagnostics = ultra_gtk_signal_diagnostics_retain_internal(diagnostics);

    gulong handler_id = g_signal_connect_data(
        emitter,
        signal_name,
        native_callback,
        state,
        ultra_gtk_signal_destroy_notify,
        0
    );

    if (handler_id == 0) {
        gpointer released_context = NULL;
        UltraGTKSignalContextDestroy released_context_destroy = NULL;
        gboolean release_context;
        g_mutex_lock(&state->lock);
        state->work_depth += 1;
        state->emitter_valid = FALSE;
        state->wrapper_owned = FALSE;
        state->context_release_pending = TRUE;
        ULTRA_GTK_SIGNAL_DIAG_INC(state, registration_failures);
        release_context = ultra_gtk_signal_claim_context_release_locked(
            state,
            &released_context,
            &released_context_destroy
        );
        g_mutex_unlock(&state->lock);
        if (release_context) {
            ultra_gtk_signal_release_context_and_finish_work(
                state,
                released_context,
                released_context_destroy
            );
        }
        ultra_gtk_signal_finish_work(state);
        return NULL;
    }

    g_mutex_lock(&state->lock);
    state->logical_state = ULTRA_GTK_SIGNAL_CONNECTED;
    state->handler_id = handler_id;
    state->native_handler_owned = TRUE;
    g_mutex_unlock(&state->lock);
    return state;
}

UltraGTKSignalDiagnostics *
ultra_gtk_signal_diagnostics_create(void) {
    UltraGTKSignalDiagnostics *diagnostics =
        calloc(1, sizeof(UltraGTKSignalDiagnostics));
    if (diagnostics != NULL) {
        atomic_init(&diagnostics->ref_count, 1);
    }
    return diagnostics;
}

void
ultra_gtk_signal_diagnostics_retain(
    UltraGTKSignalDiagnostics *diagnostics
) {
    (void)ultra_gtk_signal_diagnostics_retain_internal(diagnostics);
}

void
ultra_gtk_signal_diagnostics_release(
    UltraGTKSignalDiagnostics *diagnostics
) {
    ultra_gtk_signal_diagnostics_release_internal(diagnostics);
}

void
ultra_gtk_signal_diagnostics_snapshot(
    const UltraGTKSignalDiagnostics *diagnostics,
    UltraGTKSignalDiagnosticsSnapshot *snapshot
) {
    if (diagnostics == NULL || snapshot == NULL) {
        return;
    }
    snapshot->callback_admissions = atomic_load_explicit(
        &diagnostics->callback_admissions,
        memory_order_relaxed
    );
    snapshot->callback_completions = atomic_load_explicit(
        &diagnostics->callback_completions,
        memory_order_relaxed
    );
    snapshot->native_destroy_notifications = atomic_load_explicit(
        &diagnostics->native_destroy_notifications,
        memory_order_relaxed
    );
    snapshot->pending_lease_acquisitions = atomic_load_explicit(
        &diagnostics->pending_lease_acquisitions,
        memory_order_relaxed
    );
    snapshot->pending_lease_releases = atomic_load_explicit(
        &diagnostics->pending_lease_releases,
        memory_order_relaxed
    );
    snapshot->context_releases = atomic_load_explicit(
        &diagnostics->context_releases,
        memory_order_relaxed
    );
    snapshot->physical_disconnect_attempts = atomic_load_explicit(
        &diagnostics->physical_disconnect_attempts,
        memory_order_relaxed
    );
    snapshot->wrapper_releases = atomic_load_explicit(
        &diagnostics->wrapper_releases,
        memory_order_relaxed
    );
    snapshot->registration_failures = atomic_load_explicit(
        &diagnostics->registration_failures,
        memory_order_relaxed
    );
    snapshot->registration_rollbacks = atomic_load_explicit(
        &diagnostics->registration_rollbacks,
        memory_order_relaxed
    );
    snapshot->final_state_frees = atomic_load_explicit(
        &diagnostics->final_state_frees,
        memory_order_relaxed
    );
}

UltraGTKSignalConnectionState *
ultra_gtk_signal_connect_activate(
    GApplication *application,
    UltraGTKSignalSemanticCallback callback,
    gpointer context,
    UltraGTKSignalContextDestroy context_destroy,
    UltraGTKSignalDiagnostics *diagnostics
) {
    return ultra_gtk_signal_connect_common(
        application,
        "activate",
        G_CALLBACK(ultra_gtk_signal_activate_thunk),
        callback,
        context,
        context_destroy,
        diagnostics
    );
}

UltraGTKSignalConnectionState *
ultra_gtk_signal_connect_clicked(
    GtkButton *button,
    UltraGTKSignalSemanticCallback callback,
    gpointer context,
    UltraGTKSignalContextDestroy context_destroy,
    UltraGTKSignalDiagnostics *diagnostics
) {
    return ultra_gtk_signal_connect_common(
        button,
        "clicked",
        G_CALLBACK(ultra_gtk_signal_clicked_thunk),
        callback,
        context,
        context_destroy,
        diagnostics
    );
}

UltraGTKSignalConnectionState *
ultra_gtk_signal_connect_changed(
    GtkEditable *editable,
    UltraGTKSignalSemanticCallback callback,
    gpointer context,
    UltraGTKSignalContextDestroy context_destroy,
    UltraGTKSignalDiagnostics *diagnostics
) {
    return ultra_gtk_signal_connect_common(
        editable,
        "changed",
        G_CALLBACK(ultra_gtk_signal_changed_thunk),
        callback,
        context,
        context_destroy,
        diagnostics
    );
}

UltraGTKSignalConnectionState *
ultra_gtk_signal_connect_value_changed(
    GtkAdjustment *adjustment,
    UltraGTKSignalSemanticCallback callback,
    gpointer context,
    UltraGTKSignalContextDestroy context_destroy,
    UltraGTKSignalDiagnostics *diagnostics
) {
    return ultra_gtk_signal_connect_common(
        adjustment,
        "value-changed",
        G_CALLBACK(ultra_gtk_signal_value_changed_thunk),
        callback,
        context,
        context_destroy,
        diagnostics
    );
}

UltraGTKSignalConnectionState *
ultra_gtk_signal_connect_notify_active(
    GtkSwitch *toggle,
    UltraGTKSignalSemanticCallback callback,
    gpointer context,
    UltraGTKSignalContextDestroy context_destroy,
    UltraGTKSignalDiagnostics *diagnostics
) {
    return ultra_gtk_signal_connect_common(
        toggle,
        "notify::active",
        G_CALLBACK(ultra_gtk_signal_notify_active_thunk),
        callback,
        context,
        context_destroy,
        diagnostics
    );
}

void
ultra_gtk_signal_disconnect_now(
    UltraGTKSignalConnectionState *state
) {
    gpointer emitter = NULL;
    gulong handler_id = 0;
    gboolean disconnect = FALSE;

    g_mutex_lock(&state->lock);
    state->work_depth += 1;
    if (state->logical_state != ULTRA_GTK_SIGNAL_DISCONNECTED) {
        state->logical_state = ULTRA_GTK_SIGNAL_DISCONNECTED;
    }
    if (state->emitter_valid && state->native_handler_owned &&
        state->handler_id != 0 && !state->physical_disconnect_claimed) {
        state->physical_disconnect_claimed = TRUE;
        emitter = state->emitter;
        handler_id = state->handler_id;
        disconnect = TRUE;
        ULTRA_GTK_SIGNAL_DIAG_INC(state, physical_disconnect_attempts);
    }
    g_mutex_unlock(&state->lock);

    if (disconnect) {
        g_signal_handler_disconnect(emitter, handler_id);
    }
    ultra_gtk_signal_finish_work(state);
}

UltraGTKSignalAsyncDisconnectResult
ultra_gtk_signal_begin_async_disconnect(
    UltraGTKSignalConnectionState *state
) {
    UltraGTKSignalAsyncDisconnectResult result;

    g_mutex_lock(&state->lock);
    if (state->logical_state == ULTRA_GTK_SIGNAL_CONNECTED) {
        state->logical_state = ULTRA_GTK_SIGNAL_DISCONNECT_PENDING;
        state->pending_lease_count += 1;
        ULTRA_GTK_SIGNAL_DIAG_INC(state, pending_lease_acquisitions);
        result = ULTRA_GTK_SIGNAL_ASYNC_DISCONNECT_ACQUIRED;
    } else if (state->logical_state == ULTRA_GTK_SIGNAL_DISCONNECT_PENDING) {
        result = ULTRA_GTK_SIGNAL_ASYNC_DISCONNECT_COALESCED;
    } else {
        result = ULTRA_GTK_SIGNAL_ASYNC_DISCONNECT_NO_WORK;
    }
    g_mutex_unlock(&state->lock);
    return result;
}

gboolean
ultra_gtk_signal_rollback_registration(
    UltraGTKSignalConnectionState *state
) {
    gboolean restored = FALSE;

    g_mutex_lock(&state->lock);
    if (state->logical_state == ULTRA_GTK_SIGNAL_DISCONNECT_PENDING &&
        state->wrapper_owned && state->emitter_valid &&
        state->native_handler_owned && !state->physical_disconnect_claimed) {
        state->logical_state = ULTRA_GTK_SIGNAL_CONNECTED;
        restored = TRUE;
        ULTRA_GTK_SIGNAL_DIAG_INC(state, registration_rollbacks);
    } else if (state->logical_state == ULTRA_GTK_SIGNAL_DISCONNECT_PENDING) {
        state->logical_state = ULTRA_GTK_SIGNAL_DISCONNECTED;
    }
    g_mutex_unlock(&state->lock);
    return restored;
}

void
ultra_gtk_signal_execute_pending_disconnect(
    UltraGTKSignalConnectionState *state
) {
    gpointer emitter = NULL;
    gulong handler_id = 0;
    gboolean disconnect = FALSE;

    g_mutex_lock(&state->lock);
    state->work_depth += 1;
    if (state->logical_state == ULTRA_GTK_SIGNAL_DISCONNECT_PENDING) {
        state->logical_state = ULTRA_GTK_SIGNAL_DISCONNECTED;
    }
    if (state->emitter_valid && state->native_handler_owned &&
        state->handler_id != 0 && !state->physical_disconnect_claimed) {
        state->physical_disconnect_claimed = TRUE;
        emitter = state->emitter;
        handler_id = state->handler_id;
        disconnect = TRUE;
        ULTRA_GTK_SIGNAL_DIAG_INC(state, physical_disconnect_attempts);
    }
    g_mutex_unlock(&state->lock);

    if (disconnect) {
        g_signal_handler_disconnect(emitter, handler_id);
    }
    ultra_gtk_signal_finish_work(state);
}

void
ultra_gtk_signal_release_pending_lease(
    UltraGTKSignalConnectionState *state
) {
    gboolean should_free;

    g_mutex_lock(&state->lock);
    if (state->pending_lease_count != 0) {
        state->pending_lease_count -= 1;
        ULTRA_GTK_SIGNAL_DIAG_INC(state, pending_lease_releases);
    }
    should_free = ultra_gtk_signal_should_free_locked(state);
    g_mutex_unlock(&state->lock);

    if (should_free) {
        ultra_gtk_signal_free_state(state);
    }
}

void
ultra_gtk_signal_release_wrapper_owner(
    UltraGTKSignalConnectionState *state
) {
    gboolean should_free;

    g_mutex_lock(&state->lock);
    if (state->wrapper_owned) {
        state->wrapper_owned = FALSE;
        ULTRA_GTK_SIGNAL_DIAG_INC(state, wrapper_releases);
    }
    should_free = ultra_gtk_signal_should_free_locked(state);
    g_mutex_unlock(&state->lock);

    if (should_free) {
        ultra_gtk_signal_free_state(state);
    }
}
